"""No sobrescribir y apartar versiones (a nivel de almacenamiento)."""
from pathlib import Path

import pytest

from nidosync_server.hashing import sha256_bytes
from nidosync_server.storage import DeviceStorage, StorageError


def _subir_completo(storage: DeviceStorage, relpath: str, contenido: bytes):
    sha = sha256_bytes(contenido)
    storage.write_chunk(sha, 0, contenido, len(contenido))
    return storage.finalize(relpath, sha), sha


def test_no_sobrescribe_si_mismo_contenido(tmp_path, clock):
    storage = DeviceStorage(tmp_path / "MiPC", max_file_bytes=10_000_000, now=clock)
    contenido = b"hola mundo"
    res1, sha = _subir_completo(storage, "doc.txt", contenido)
    assert res1.status == "stored"

    # Segunda vez: check debe decir "skip" (ya esta, misma huella).
    chk = storage.check("doc.txt", sha)
    assert chk.action == "skip" and chk.reason == "present"

    # Y si forzaramos finalize de nuevo, no cambia nada (unchanged).
    storage.write_chunk(sha, 0, contenido, len(contenido))
    res2 = storage.finalize("doc.txt", sha)
    assert res2.status == "unchanged"
    assert res2.versioned is None


def test_aparta_version_anterior_al_cambiar(tmp_path, clock):
    storage = DeviceStorage(tmp_path / "MiPC", max_file_bytes=10_000_000, now=clock)
    _subir_completo(storage, "Documentos/informe.txt", b"version uno")

    clock.advance(hours=1)  # fecha distinta para la version apartada
    res, _ = _subir_completo(storage, "Documentos/informe.txt", b"version dos cambiada")

    final = tmp_path / "MiPC" / "Documentos" / "informe.txt"
    assert final.read_bytes() == b"version dos cambiada"
    assert res.status == "stored"
    assert res.versioned is not None

    # La version anterior sigue existiendo, apartada, sin borrarse.
    versionada = tmp_path / "MiPC" / res.versioned
    assert versionada.exists()
    assert versionada.read_bytes() == b"version uno"
    assert ".nidosync/versiones" in res.versioned.replace("\\", "/")


def test_finalize_rechaza_huella_que_no_coincide(tmp_path, clock):
    storage = DeviceStorage(tmp_path / "MiPC", max_file_bytes=10_000_000, now=clock)
    contenido = b"datos buenos"
    sha_falsa = sha256_bytes(b"otra cosa")
    storage.write_chunk(sha_falsa, 0, contenido, len(contenido))
    with pytest.raises(StorageError):
        storage.finalize("x.bin", sha_falsa)
    # No debe haber dejado el archivo final.
    assert not (tmp_path / "MiPC" / "x.bin").exists()


def test_rechaza_archivo_demasiado_grande(tmp_path, clock):
    storage = DeviceStorage(tmp_path / "MiPC", max_file_bytes=10, now=clock)
    with pytest.raises(StorageError):
        storage.write_chunk("a" * 64, 0, b"0123456789abc", total_size=13)
