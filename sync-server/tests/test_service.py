import asyncio
import base64
import hashlib
import json
import os
import plistlib
import socket
import ssl
from io import BytesIO

import pytest
from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.x509.oid import ExtendedKeyUsageOID
from PIL import Image

from server.config import Config
from server.events import Events
from server.tls_manager import IP


@pytest.mark.parametrize("route", ["notes","todos","devices","pomodoro","push/vapid-public-key"])
def test_auth_route(clients, runtime, route):
    c = clients[0]
    path = "/api/v1/" + route
    assert c.get(path).status_code == c.get(path, params={"token":runtime.config.token}).status_code == 401
    assert c.get(path, headers={"Authorization":"Bearer " + runtime.config.token}).status_code == 200


@pytest.mark.parametrize("route", ["auth/verify","auth/session"])
def test_cookie(clients, runtime, route):
    c = clients[0]
    assert c.post("/api/v1/"+route).status_code == 401
    reply = c.post("/api/v1/"+route, headers={"Authorization":"Bearer "+runtime.config.token})
    assert reply.status_code == 200
    cookie = reply.headers["set-cookie"].lower()
    assert all(flag in cookie for flag in ("secure","httponly","samesite=lax"))
    assert runtime.config.token not in cookie
    assert c.get("/api/v1/todos").status_code == 200
    data = dict(device_id="mac",device_name="Mac",platform="Mac",app="notes")
    assert c.post("/api/v1/devices/heartbeat",json=data,headers={"Origin":"https://another.example"}).status_code == 403
    assert c.post("/api/v1/devices/heartbeat",json=data).status_code == 200
    assert c.get("/api/v1/devices").json()["devices"][0]["device_id"] == "mac"


def test_certificates_pwa_and_config(clients, runtime, tmp_path):
    cfg = runtime.config
    etc = tmp_path / "etc"
    assert (etc/"config.json").stat().st_mode & 0o777 == 0o600
    assert len(base64.urlsafe_b64decode(cfg.token + "=")) == 32
    assert Config.load().token == cfg.token
    seen = []
    for name, c in zip(["notes","todos"],clients):
        health = c.get("/api/v1/health").json()
        assert health["app"] == name and health["status"] == "ok" and health["version"] == "1.0.0"
        leaf, ca = x509.load_pem_x509_certificates(cfg.tls.cert.read_bytes())
        leaf.verify_directly_issued_by(ca)
        assert str(leaf.extensions.get_extension_for_class(x509.SubjectAlternativeName).value[0].value) == IP
        assert ExtendedKeyUsageOID.SERVER_AUTH in leaf.extensions.get_extension_for_class(x509.ExtendedKeyUsage).value
        assert (leaf.not_valid_after_utc-leaf.not_valid_before_utc).days == 365
        assert ca.extensions.get_extension_for_class(x509.BasicConstraints).value.ca
        usage=ca.extensions.get_extension_for_class(x509.KeyUsage).value
        assert usage.key_cert_sign and usage.crl_sign
        assert health["tls_cert_sha256"] == leaf.fingerprint(hashes.SHA256()).hex()
        assert health["ca_cert_sha256"] == ca.fingerprint(hashes.SHA256()).hex()
        profile = c.get("/cert/tinycast-ca.mobileconfig")
        payload = plistlib.loads(profile.content)
        assert profile.headers["content-type"] == "application/x-apple-aspen-config"
        assert payload["PayloadType"] == "Configuration"
        assert payload["PayloadContent"][0]["PayloadContent"] == ca.public_bytes(serialization.Encoding.DER)
        assert c.get("/cert/ca.crt").headers["content-type"] == "application/x-x509-ca-cert"
        manifest = c.get("/manifest.webmanifest").json()
        assert manifest["name"] == "Tinycast " + ("笔记" if name == "notes" else "待办")
        assert manifest["display"] == "standalone" and manifest["start_url"] == manifest["scope"] == "/"
        assert b"worker.js" in c.get("/sw.js").content
        worker = c.get("/shared/worker.js").text
        assert all(event in worker for event in ("notificationclick","push","fetch"))
        assert "viewport-fit=cover" in c.get("/").text
        for size, asset in [(192,"icon-192.png"),(512,"icon-512.png"),(180,"apple-touch-icon.png")]:
            data = c.get("/"+asset).content
            assert Image.open(BytesIO(data)).size == (size,size)
        seen.append(data)
    assert seen[0] != seen[1]


def test_tls_overrides(runtime, monkeypatch, tmp_path):
    leaf = tmp_path / "etc/tls/server.crt"
    monkeypatch.setenv("TINYCAST_TLS_CERT",str(leaf))
    monkeypatch.setenv("TINYCAST_TLS_KEY",str(runtime.config.tls.key))
    monkeypatch.setenv("TINYCAST_NO_TLS","1")
    cfg = Config.load()
    assert cfg.tls.cert == leaf and cfg.tls.key == runtime.config.tls.key and cfg.http


def test_simultaneous_tls_ports(servers,tmp_path):
    with servers(tls=True):
        context=ssl.create_default_context(cafile=str(tmp_path/"tls/ca.crt"))
        fingerprints=[]
        for port,kind in [(60001,"notes"),(60002,"todos")]:
            with socket.create_connection(("127.0.0.1",port),timeout=5) as sock, context.wrap_socket(sock,server_hostname=IP) as tls:
                leaf=tls.getpeercert(binary_form=True)
                tls.sendall(b"GET /api/v1/health HTTP/1.0\r\nHost: localhost\r\n\r\n")
                with tls.makefile("rb") as stream:
                    raw=stream.read()
                health=json.loads(raw.split(b"\r\n\r\n",1)[1])
                assert health["app"]==kind and hashlib.sha256(leaf).hexdigest()==health["tls_cert_sha256"]
                fingerprints.append(health["tls_cert_sha256"])
        assert len(set(fingerprints))==1


def test_events():
    async def run():
        bus=Events()
        stream=bus.stream()
        assert "event: ping" in await anext(stream)
        for kind in ("notes_changed","todos_changed","pomodoro_changed"):
            bus.publish(kind)
            assert "event: "+kind in await anext(stream)
        await stream.aclose()
        assert not bus.listeners
    asyncio.run(run())
