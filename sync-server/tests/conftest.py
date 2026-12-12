import base64
import json
import time
from pathlib import Path

import pytest
from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric import ec
from fastapi.testclient import TestClient

from server.app import Runtime, create_app
from server.config import Config

ROOT = Path(__file__).resolve().parents[1]


@pytest.fixture
def runtime(tmp_path, monkeypatch):
    monkeypatch.setenv("TINYCAST_CONFIG_FILE", str(tmp_path / "etc/config.json"))
    monkeypatch.setenv("TINYCAST_DATA_DIR", str(tmp_path / "data"))
    monkeypatch.setenv("TINYCAST_TLS_DIR", str(tmp_path / "etc/tls"))
    monkeypatch.delenv("TINYCAST_TLS_CERT", raising=False)
    monkeypatch.delenv("TINYCAST_TLS_KEY", raising=False)
    monkeypatch.delenv("TINYCAST_NO_TLS", raising=False)
    service = Runtime(Config.load())
    yield service
    service.store.db.close()


@pytest.fixture
def clients(runtime):
    with (TestClient(create_app("notes", runtime), base_url="https://testserver:60001") as notes,
          TestClient(create_app("todos", runtime), base_url="https://testserver:60002") as todos):
        yield notes, todos


@pytest.fixture
def client(clients, runtime):
    c = clients[0]
    c.headers["Authorization"] = "Bearer " + runtime.config.token
    return c


@pytest.fixture
def subscription():
    public = ec.generate_private_key(ec.SECP256R1()).public_key().public_bytes(
        serialization.Encoding.X962, serialization.PublicFormat.UncompressedPoint)
    encode = lambda data: base64.urlsafe_b64encode(data).rstrip(b"=").decode()
    return dict(endpoint="https://push.example.org/delivery/1", keys=dict(p256dh=encode(public), auth=encode(bytes(16))),
                app="todos", device_name="iPhone")


@pytest.fixture
def servers(tmp_path):
    import os
    import socket
    import subprocess
    import sys
    import urllib.request
    from contextlib import contextmanager

    @contextmanager
    def start(tls=False):
        for port in (60001, 60002):
            with socket.socket() as probe:
                probe.setsockopt(socket.SOL_SOCKET, socket.SO_REUSEADDR, 1)
                probe.bind(("127.0.0.1", port))
        config = tmp_path / "config.json"
        env = {**os.environ, "TINYCAST_DATA_DIR":str(tmp_path / "data"), "TINYCAST_CONFIG_FILE":str(config),
               "TINYCAST_TLS_DIR":str(tmp_path / "tls"), "TINYCAST_NO_TLS":"0" if tls else "1",
               "PYTHONUNBUFFERED":"1"}
        for key in ("TINYCAST_TLS_CERT", "TINYCAST_TLS_KEY"):
            env.pop(key, None)
        launch = "import asyncio; from server.main import main; asyncio.run(main('127.0.0.1'))"
        proc = subprocess.Popen([sys.executable,"-c",launch], cwd=ROOT, env=env)
        try:
            for _ in range(150):
                if proc.poll() is not None:
                    pytest.fail("dual listener exited during startup")
                if config.exists():
                    try:
                        for port in (60001, 60002):
                            with socket.create_connection(("127.0.0.1",port), timeout=.15):
                                pass
                        break
                    except OSError:
                        pass
                time.sleep(.05)
            else:
                pytest.fail("dual listener startup timed out")
            yield json.loads(config.read_text())["sync_token"]
        finally:
            proc.terminate()
            try:
                proc.wait(timeout=8)
            except subprocess.TimeoutExpired:
                proc.kill()
                proc.wait()
    return start
