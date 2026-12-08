import ipaddress
import os
import plistlib
import uuid
from dataclasses import dataclass
from datetime import datetime, timedelta, timezone
from pathlib import Path

from cryptography import x509
from cryptography.hazmat.primitives import hashes, serialization
from cryptography.hazmat.primitives.asymmetric import ec
from cryptography.x509.oid import ExtendedKeyUsageOID, NameOID

from .files import atomic, directory, read_file, regular

IP = "101.132.115.46"
PEM = serialization.Encoding.PEM


def private_pem(key):
    return key.private_bytes(PEM, serialization.PrivateFormat.PKCS8, serialization.NoEncryption())


def name(label):
    return x509.Name([x509.NameAttribute(NameOID.COMMON_NAME, label)])


def certificate(subject, issuer, key, days, ca):
    start = datetime.now(timezone.utc) - timedelta(minutes=5)
    return (x509.CertificateBuilder().subject_name(subject).issuer_name(issuer)
            .public_key(key.public_key()).serial_number(x509.random_serial_number())
            .not_valid_before(start).not_valid_after(start + timedelta(days=days))
            .add_extension(x509.BasicConstraints(ca=ca, path_length=0 if ca else None), critical=True)
            .add_extension(x509.KeyUsage(not ca, False, False, False, False, ca, ca, False, False), True)
            .add_extension(x509.SubjectKeyIdentifier.from_public_key(key.public_key()), False))


def profile(ca):
    ident = "com.tinycast.sync.ca"
    fingerprint = ca.fingerprint(hashes.SHA256()).hex()
    def payload(kind, suffix, display):
        identifier = ident + suffix
        return dict(PayloadType=kind, PayloadVersion=1, PayloadIdentifier=identifier,
                    PayloadUUID=str(uuid.uuid5(uuid.NAMESPACE_URL, identifier + fingerprint)).upper(),
                    PayloadDisplayName=display)
    root = payload("com.apple.security.root", ".root", "Tinycast Sync Root CA")
    root.update(PayloadContent=ca.public_bytes(serialization.Encoding.DER), PayloadCertificateFileName="ca.crt")
    config = payload("Configuration", ".profile", "Tinycast Sync Root CA")
    config.update(PayloadOrganization="Tinycast", PayloadContent=[root])
    return plistlib.dumps(config)


@dataclass
class TLS:
    cert: Path
    key: Path
    ca: Path
    mobileconfig: Path
    leaf_sha: str
    ca_sha: str


def ensure_tls(folder: Path):
    directory(folder)
    ca_path, ca_key = folder / "ca.crt", folder / "ca.key"
    leaf, key = folder / "server.crt", folder / "server.key"
    chain, mobile = folder / "server-fullchain.crt", folder / "tinycast-ca.mobileconfig"
    if not regular(ca_path):
        root = serialization.load_pem_private_key(read_file(ca_key), None) if regular(ca_key) else ec.generate_private_key(ec.SECP256R1())
        if not ca_key.exists():
            atomic(ca_key, private_pem(root))
        subject = name("Tinycast Sync Root CA")
        ca = certificate(subject, subject, root, 3652, True).sign(root, hashes.SHA256())
        atomic(ca_path, ca.public_bytes(PEM), 0o644)
    ca = x509.load_pem_x509_certificate(read_file(ca_path))
    override_cert, override_key = os.getenv("TINYCAST_TLS_CERT"), os.getenv("TINYCAST_TLS_KEY")
    if override_cert:
        active = Path(override_cert)
    else:
        current = x509.load_pem_x509_certificate(read_file(leaf)) if regular(leaf) else None
        if current is None or (not override_key and not regular(key)) or current.not_valid_after_utc <= datetime.now(timezone.utc) + timedelta(days=7):
            root = serialization.load_pem_private_key(read_file(ca_key), None)
            signer = serialization.load_pem_private_key(read_file(key), None) if regular(key) else ec.generate_private_key(ec.SECP256R1())
            if not key.exists():
                atomic(key, private_pem(signer))
            current = (certificate(name("Tinycast Sync"), ca.subject, signer, 365, False)
                       .add_extension(x509.SubjectAlternativeName([x509.IPAddress(ipaddress.ip_address(IP))]), False)
                       .add_extension(x509.ExtendedKeyUsage([ExtendedKeyUsageOID.SERVER_AUTH]), False)
                       .add_extension(x509.AuthorityKeyIdentifier.from_issuer_public_key(root.public_key()), False)
                       .sign(root, hashes.SHA256()))
            atomic(leaf, current.public_bytes(PEM), 0o644)
        bundle = current.public_bytes(PEM) + ca.public_bytes(PEM)
        if not regular(chain) or read_file(chain) != bundle:
            atomic(chain, bundle, 0o644)
        active = chain
    blob = profile(ca)
    if not regular(mobile) or read_file(mobile) != blob:
        atomic(mobile, blob, 0o644)
    actual = x509.load_pem_x509_certificate(read_file(active))
    return TLS(active, Path(override_key) if override_key else key, ca_path, mobile,
               actual.fingerprint(hashes.SHA256()).hex(), ca.fingerprint(hashes.SHA256()).hex())
