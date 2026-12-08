"""Read-only checks of both production origins with a separately obtained trusted CA."""
import argparse
import hashlib
import http.client
import json
import plistlib
import socket
import ssl
import sys
from pathlib import Path

HOST = "101.132.115.46"


def verify(ca, config, connect_host):
    context = ssl.create_default_context(cafile=str(ca))
    ca_der = ssl.PEM_cert_to_DER_cert(ca.read_text())
    ca_hash = hashlib.sha256(ca_der).hexdigest()
    for port, kind, name in [(60001,"notes","笔记"),(60002,"todos","待办")]:
        conn = http.client.HTTPSConnection(HOST, port, timeout=10, context=context)
        with socket.create_connection((connect_host, port), timeout=10) as tcp, context.wrap_socket(tcp, server_hostname=HOST) as stream:
            conn.sock = stream
            leaf_hash = hashlib.sha256(stream.getpeercert(binary_form=True)).hexdigest()
            def get(path, auth=False):
                headers = {"Authorization":"Bearer " + config["sync_token"]} if auth else {}
                conn.request("GET", path, headers=headers)
                response = conn.getresponse()
                if response.status != 200:
                    raise RuntimeError(f"{port} {path} returned {response.status}")
                return response.read()
            health = json.loads(get("/api/v1/health"))
            assert health == dict(status="ok", app=kind, version="1.0.0", tls_cert_sha256=leaf_hash, ca_cert_sha256=ca_hash)
            assert "<title>Tinycast " + name in get("/").decode()
            assert json.loads(get("/manifest.webmanifest"))["name"] == "Tinycast " + name
            assert b"/shared/worker.js" in get("/sw.js") and b"notificationclick" in get("/shared/worker.js")
            assert json.loads(get("/api/v1/push/vapid-public-key",True))["public_key"]
            assert plistlib.loads(get("/cert/tinycast-ca.mobileconfig"))["PayloadContent"][0]["PayloadContent"] == ca_der
            assert ssl.PEM_cert_to_DER_cert(get("/cert/ca.crt").decode()) == ca_der
            for image in ("icon-192.png","icon-512.png","apple-touch-icon.png"):
                assert get("/"+image).startswith(b"\x89PNG\r\n\x1a\n")
            print(f"https://{HOST}:{port}/ {kind}: TLS, health, app shell, manifest, service worker, icons, VAPID, CA and profile OK")
            print(f"leaf SHA-256 {leaf_hash}\nCA SHA-256   {ca_hash}")
        conn.close()


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--ca", type=Path, required=True)
    parser.add_argument("--config", type=Path, help="Defaults to JSON on stdin")
    parser.add_argument("--connect-host", default=HOST)
    args = parser.parse_args()
    secret = json.loads(args.config.read_bytes()) if args.config else json.load(sys.stdin)
    verify(args.ca, secret, args.connect_host)
