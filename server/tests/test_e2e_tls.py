"""Prueba de extremo a extremo con TLS real.

Arranca el servicio como un uvicorn real con certificado propio y habla con el
por HTTPS verificando el certificado (como hara el cliente tras fijarlo al
emparejar). Comprueba el flujo completo: whoami, emparejar, subir en dos
trozos, no duplicar y apartar version al cambiar.
"""
import socket
import threading
import time
from pathlib import Path

import httpx
import pytest

from nidosync_server.app import create_app
from nidosync_server.certs import fingerprint_of_cert_file, generate_self_signed
from nidosync_server.config import Config
from nidosync_server.hashing import sha256_bytes


def _free_port() -> int:
    with socket.socket(socket.AF_INET, socket.SOCK_STREAM) as s:
        s.bind(("127.0.0.1", 0))
        return s.getsockname()[1]


@pytest.fixture
def servidor_tls(tmp_path: Path):
    import uvicorn

    cert = tmp_path / "cert.pem"
    key = tmp_path / "key.pem"
    fingerprint = generate_self_signed(cert, key, "NidoSync Test", ["127.0.0.1"])
    assert fingerprint == fingerprint_of_cert_file(cert)

    port = _free_port()
    config = Config(
        server_id="e2e-server-id",
        server_name="E2E",
        bind_host="127.0.0.1",
        port=port,
        data_dir=tmp_path / "datos",
        state_dir=tmp_path / "estado",
        cert_file=cert,
        key_file=key,
        max_file_bytes=50 * 1024 * 1024,
    )
    app = create_app(config)

    uconfig = uvicorn.Config(
        app, host="127.0.0.1", port=port,
        ssl_certfile=str(cert), ssl_keyfile=str(key),
        log_level="warning",
    )
    server = uvicorn.Server(uconfig)
    thread = threading.Thread(target=server.run, daemon=True)
    thread.start()

    base = f"https://127.0.0.1:{port}"
    # Esperamos a que el servidor este listo.
    deadline = time.time() + 20
    client = httpx.Client(verify=str(cert), timeout=5.0)
    while time.time() < deadline:
        try:
            if client.get(f"{base}/api/v1/whoami").status_code == 200:
                break
        except httpx.TransportError:
            time.sleep(0.2)
    else:
        server.should_exit = True
        pytest.fail("el servidor TLS no arranco a tiempo")

    yield base, client, config, fingerprint

    client.close()
    server.should_exit = True
    thread.join(timeout=10)


def test_flujo_completo_sobre_tls(servidor_tls):
    base, client, config, fingerprint = servidor_tls

    # 1) whoami con TLS verificado contra el certificado propio.
    who = client.get(f"{base}/api/v1/whoami").json()
    assert who["server_id"] == "e2e-server-id"

    # 2) Emparejamiento (el admin crea el codigo en el servidor).
    code = app_pairing_code(config)
    pr = client.post(f"{base}/api/v1/pair", json={"code": code, "device_name": "PortatilTLS"})
    assert pr.status_code == 200, pr.text
    token = pr.json()["token"]
    auth = {"Authorization": f"Bearer {token}"}
    assert pr.json()["server_id"] == "e2e-server-id"

    # 3) Subida en dos trozos de un archivo de 1 MiB.
    contenido = bytes((i % 256) for i in range(1024 * 1024))
    sha = sha256_bytes(contenido)
    mitad = len(contenido) // 2
    r1 = client.post(
        f"{base}/api/v1/upload",
        params={"path": "Fotos/foto.jpg", "sha256": sha, "offset": 0, "total": len(contenido)},
        content=contenido[:mitad], headers=auth,
    )
    assert r1.json()["complete"] is False
    r2 = client.post(
        f"{base}/api/v1/upload",
        params={"path": "Fotos/foto.jpg", "sha256": sha, "offset": mitad, "total": len(contenido)},
        content=contenido[mitad:], headers=auth,
    )
    assert r2.json()["complete"] is True and r2.json()["status"] == "stored"

    guardado = config.device_root("PortatilTLS") / "Fotos" / "foto.jpg"
    assert guardado.read_bytes() == contenido

    # 4) Misma foto otra vez: no se vuelve a subir.
    chk = client.post(f"{base}/api/v1/check", headers=auth,
                      json={"path": "Fotos/foto.jpg", "sha256": sha, "size": len(contenido)})
    assert chk.json()["action"] == "skip"

    # 5) Cambia el contenido -> se aparta la version anterior.
    nuevo = contenido + b"EXTRA"
    sha2 = sha256_bytes(nuevo)
    client.post(
        f"{base}/api/v1/upload",
        params={"path": "Fotos/foto.jpg", "sha256": sha2, "offset": 0, "total": len(nuevo)},
        content=nuevo, headers=auth,
    )
    assert guardado.read_bytes() == nuevo
    versiones = list((config.device_root("PortatilTLS") / ".nidosync" / "versiones").rglob("*"))
    assert any(v.is_file() and v.read_bytes() == contenido for v in versiones)


def app_pairing_code(config: Config) -> str:
    """Crea un codigo de emparejamiento directamente en el almacen del servidor."""
    from datetime import datetime

    from nidosync_server.pairing import PairingStore

    store = PairingStore(config.pairings_file)
    return store.create(datetime.now())
