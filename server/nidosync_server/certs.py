"""Generacion del certificado TLS propio (autofirmado) del servidor.

El equipo "fija" la huella de este certificado al emparejar; asi detecta si
otro servidor intenta suplantar la IP. El certificado incluye la IP de la LAN
como SubjectAltName para que la verificacion TLS funcione contra la IP.
"""
from __future__ import annotations

import datetime
import hashlib
import ipaddress
from pathlib import Path
from typing import List, Tuple


def generate_self_signed(
    cert_file: Path,
    key_file: Path,
    common_name: str,
    san_hosts: List[str],
    days: int = 3650,
) -> str:
    """Genera cert.pem y key.pem. Devuelve la huella SHA-256 del certificado.

    san_hosts: lista de IPs y/o nombres (p. ej. ["192.168.1.50", "nidosync.local"]).
    """
    from cryptography import x509
    from cryptography.hazmat.primitives import hashes, serialization
    from cryptography.hazmat.primitives.asymmetric import rsa
    from cryptography.x509.oid import NameOID

    key = rsa.generate_private_key(public_exponent=65537, key_size=2048)

    subject = issuer = x509.Name(
        [x509.NameAttribute(NameOID.COMMON_NAME, common_name)]
    )

    san: List[x509.GeneralName] = []
    for host in san_hosts:
        try:
            san.append(x509.IPAddress(ipaddress.ip_address(host)))
        except ValueError:
            san.append(x509.DNSName(host))

    now = datetime.datetime.now(datetime.timezone.utc)
    cert = (
        x509.CertificateBuilder()
        .subject_name(subject)
        .issuer_name(issuer)
        .public_key(key.public_key())
        .serial_number(x509.random_serial_number())
        .not_valid_before(now - datetime.timedelta(days=1))
        .not_valid_after(now + datetime.timedelta(days=days))
        .add_extension(x509.SubjectAlternativeName(san), critical=False)
        .add_extension(x509.BasicConstraints(ca=True, path_length=None), critical=True)
        .sign(key, hashes.SHA256())
    )

    cert_file = Path(cert_file)
    key_file = Path(key_file)
    cert_file.parent.mkdir(parents=True, exist_ok=True)
    key_file.parent.mkdir(parents=True, exist_ok=True)

    cert_file.write_bytes(cert.public_bytes(serialization.Encoding.PEM))
    key_file.write_bytes(
        key.private_bytes(
            encoding=serialization.Encoding.PEM,
            format=serialization.PrivateFormat.TraditionalOpenSSL,
            encryption_algorithm=serialization.NoEncryption(),
        )
    )
    try:
        key_file.chmod(0o600)
    except (NotImplementedError, PermissionError, OSError):
        pass  # en Windows chmod es limitado; en Linux protege la clave

    return fingerprint_of_cert_file(cert_file)


def fingerprint_of_cert_file(cert_file: Path) -> str:
    """Huella SHA-256 (hex en minusculas) del certificado en formato DER."""
    from cryptography import x509

    data = Path(cert_file).read_bytes()
    cert = x509.load_pem_x509_certificate(data)
    from cryptography.hazmat.primitives import serialization

    der = cert.public_bytes(serialization.Encoding.DER)
    return hashlib.sha256(der).hexdigest()
