import base64
import json
import os
import secrets
from dataclasses import dataclass
from pathlib import Path

from cryptography.hazmat.primitives import serialization
from cryptography.hazmat.primitives.asymmetric import ec

from .files import atomic, directory, packed, read_file, regular
from .tls_manager import TLS, ensure_tls, private_pem


def sync_token(path):
    if regular(path):
        config = json.loads(read_file(path))
    else:
        config = {}
    if "sync_token" not in config:
        config["sync_token"] = secrets.token_urlsafe(32)
        atomic(path, packed(config).encode())
    if not isinstance(config["sync_token"], str) or not config["sync_token"]:
        raise ValueError("invalid sync_token")
    return config["sync_token"]


def vapid_keys(data):
    path = data / "vapid.json"
    if not regular(path):
        key = ec.generate_private_key(ec.SECP256R1())
        public = key.public_key().public_bytes(serialization.Encoding.X962, serialization.PublicFormat.UncompressedPoint)
        values = dict(private_key_pem=private_pem(key).decode(),
                      public_key_b64url=base64.urlsafe_b64encode(public).rstrip(b"=").decode(),
                      subject="mailto:tinycast-sync@localhost")
        atomic(path, packed(values).encode())
    return json.loads(read_file(path))


@dataclass
class Config:
    data: Path
    tls: TLS
    token: str
    vapid: dict
    http: bool

    @classmethod
    def load(cls):
        path = Path(os.getenv("TINYCAST_CONFIG_FILE", "/etc/tinycast-sync/config.json"))
        data = Path(os.getenv("TINYCAST_DATA_DIR", "/srv/tinycast-sync"))
        directory(data)
        tls = ensure_tls(Path(os.getenv("TINYCAST_TLS_DIR", str(path.parent / "tls"))))
        return cls(data, tls, sync_token(path), vapid_keys(data), os.getenv("TINYCAST_NO_TLS") == "1")


if __name__ == "__main__":
    Config.load()
