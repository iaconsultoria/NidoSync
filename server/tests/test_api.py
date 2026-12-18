"""Pruebas de la API completa (emparejar, comprobar, subir) por HTTP."""
from nidosync_server.hashing import sha256_bytes


def _subir(client, auth, path, contenido):
    sha = sha256_bytes(contenido)
    chk = client.post("/api/v1/check", headers=auth, json={"path": path, "sha256": sha, "size": len(contenido)})
    assert chk.status_code == 200, chk.text
    if chk.json()["action"] == "skip":
        return "skip", None
    r = client.post(
        f"/api/v1/upload?path={path}&sha256={sha}&offset=0&total={len(contenido)}",
        headers=auth,
        content=contenido,
    )
    assert r.status_code == 200, r.text
    return r.json()["status"], r.json().get("versioned")


def test_whoami_publico(client, config):
    r = client.get("/api/v1/whoami")
    assert r.status_code == 200
    assert r.json()["server_id"] == config.server_id


def test_sin_token_rechazado(client):
    r = client.post("/api/v1/check", json={"path": "x.txt", "sha256": "0" * 64, "size": 1})
    assert r.status_code == 401


def test_token_invalido_rechazado(client):
    r = client.post(
        "/api/v1/check",
        headers={"Authorization": "Bearer noexiste"},
        json={"path": "x.txt", "sha256": "0" * 64, "size": 1},
    )
    assert r.status_code == 401


def test_emparejar_codigo_invalido(client):
    r = client.post("/api/v1/pair", json={"code": "NOEXISTE", "device_name": "MiPC"})
    assert r.status_code == 400


def test_flujo_subida_y_no_duplica(client, auth, config):
    estado, _ = _subir(client, auth, "Documentos/a.txt", b"contenido inicial")
    assert estado == "stored"
    assert (config.device_root("MiPC") / "Documentos" / "a.txt").read_bytes() == b"contenido inicial"

    # Segunda vez identica: no se vuelve a subir.
    estado2, _ = _subir(client, auth, "Documentos/a.txt", b"contenido inicial")
    assert estado2 == "skip"


def test_flujo_cambio_crea_version(client, auth, clock, config):
    _subir(client, auth, "nota.txt", b"uno")
    clock.advance(minutes=5)
    estado, versioned = _subir(client, auth, "nota.txt", b"dos distinto")
    assert estado == "stored"
    assert versioned is not None
    assert (config.device_root("MiPC") / versioned).read_bytes() == b"uno"
    assert (config.device_root("MiPC") / "nota.txt").read_bytes() == b"dos distinto"


def test_ruta_peligrosa_por_api(client, auth):
    sha = sha256_bytes(b"x")
    r = client.post(
        "/api/v1/check",
        headers=auth,
        json={"path": "../../fuera.txt", "sha256": sha, "size": 1},
    )
    assert r.status_code == 400

    r2 = client.post(
        f"/api/v1/upload?path=../../fuera.txt&sha256={sha}&offset=0&total=1",
        headers=auth,
        content=b"x",
    )
    assert r2.status_code == 400


def test_subida_reanudable_por_api(client, auth, config):
    contenido = b"X" * 4096 + b"Y" * 4096
    sha = sha256_bytes(contenido)
    # Primer trozo.
    r1 = client.post(
        f"/api/v1/upload?path=grande.bin&sha256={sha}&offset=0&total={len(contenido)}",
        headers=auth,
        content=contenido[:4096],
    )
    assert r1.status_code == 200
    assert r1.json()["complete"] is False
    assert r1.json()["received"] == 4096

    # El equipo pregunta por check desde donde seguir.
    chk = client.post("/api/v1/check", headers=auth, json={"path": "grande.bin", "sha256": sha, "size": len(contenido)})
    assert chk.json()["offset"] == 4096

    # Segundo trozo desde el offset.
    r2 = client.post(
        f"/api/v1/upload?path=grande.bin&sha256={sha}&offset=4096&total={len(contenido)}",
        headers=auth,
        content=contenido[4096:],
    )
    assert r2.status_code == 200
    assert r2.json()["complete"] is True
    assert (config.device_root("MiPC") / "grande.bin").read_bytes() == contenido


def test_huella_falsa_devuelve_conflicto(client, auth):
    # Anunciamos una huella que no corresponde al contenido.
    sha_mentira = sha256_bytes(b"lo que deberia ser")
    r = client.post(
        f"/api/v1/upload?path=f.bin&sha256={sha_mentira}&offset=0&total=5",
        headers=auth,
        content=b"otros",
    )
    assert r.status_code == 409


def test_revocar_token(client, app, auth):
    # Con token valido funciona.
    assert client.get("/api/v1/status", headers=auth).status_code == 200
    # Revocamos y deja de funcionar.
    app.state.tokens.revoke_device("MiPC")
    assert client.get("/api/v1/status", headers=auth).status_code == 401


def test_report_y_status(client, auth):
    client.post("/api/v1/report?files_uploaded=12&files_skipped=3&bytes_uploaded=999&ok=true&message=OK", headers=auth)
    r = client.get("/api/v1/status", headers=auth)
    assert r.status_code == 200
    dev = r.json()["devices"][0]
    assert dev["device_name"] == "MiPC"
    assert dev["history"][0]["files_uploaded"] == 12


def test_aislamiento_entre_equipos(client, app, auth, clock, config):
    # Emparejamos un segundo equipo y comprobamos que no ve lo del primero.
    _subir(client, auth, "secreto.txt", b"solo de MiPC")
    code = app.state.pairings.create(clock())
    r = client.post("/api/v1/pair", json={"code": code, "device_name": "OtroPC"})
    auth2 = {"Authorization": f"Bearer {r.json()['token']}"}
    # OtroPC pregunta por la misma ruta: para el, no existe.
    sha = sha256_bytes(b"solo de MiPC")
    chk = client.post("/api/v1/check", headers=auth2, json={"path": "secreto.txt", "sha256": sha, "size": 12})
    assert chk.json()["action"] == "upload"  # no lo ve: cada equipo su carpeta
    assert (config.device_root("MiPC") / "secreto.txt").exists()
    assert not (config.device_root("OtroPC") / "secreto.txt").exists()
