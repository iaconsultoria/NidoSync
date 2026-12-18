"""Reanudar subidas cortadas: nunca quedan archivos a medias en el destino."""
from nidosync_server.hashing import sha256_bytes
from nidosync_server.storage import DeviceStorage


def test_reanuda_subida_cortada(tmp_path, clock):
    storage = DeviceStorage(tmp_path / "MiPC", max_file_bytes=10_000_000, now=clock)
    contenido = b"A" * 5000 + b"B" * 5000  # 10 000 bytes
    sha = sha256_bytes(contenido)

    # Primer trozo: solo la mitad. Se "corta" la conexion aqui.
    recibido = storage.write_chunk(sha, 0, contenido[:5000], len(contenido))
    assert recibido == 5000

    # El destino final NO debe existir todavia (nada a medias).
    final = tmp_path / "MiPC" / "grande.bin"
    assert not final.exists()

    # El equipo pregunta desde donde seguir.
    assert storage.current_offset(sha) == 5000

    # Segundo trozo: el resto, desde el offset indicado.
    recibido = storage.write_chunk(sha, 5000, contenido[5000:], len(contenido))
    assert recibido == 10000

    res = storage.finalize("grande.bin", sha)
    assert res.status == "stored"
    assert final.read_bytes() == contenido


def test_reenvio_desde_un_punto_anterior_no_corrompe(tmp_path, clock):
    """Si el equipo reenvia desde un punto ya recibido, no debe corromperse."""
    storage = DeviceStorage(tmp_path / "MiPC", max_file_bytes=10_000_000, now=clock)
    contenido = b"0123456789" * 1000  # 10 000 bytes
    sha = sha256_bytes(contenido)

    storage.write_chunk(sha, 0, contenido[:7000], len(contenido))
    # Reenvio solapado: vuelve a mandar desde 3000.
    storage.write_chunk(sha, 3000, contenido[3000:], len(contenido))

    res = storage.finalize("f.bin", sha)
    assert res.status == "stored"
    assert (tmp_path / "MiPC" / "f.bin").read_bytes() == contenido
