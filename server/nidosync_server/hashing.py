"""Calculo de huellas SHA-256 de archivos, con una cache opcional.

En el servidor (modesto) no queremos recalcular la huella de archivos grandes
cada vez que un equipo pregunta si ya existen. Guardamos una cache por
(ruta, tamano, fecha-de-modificacion) para responder rapido.
"""
from __future__ import annotations

import hashlib
import json
import os
from pathlib import Path
from typing import Dict, Optional

# Tamano del bloque de lectura al calcular la huella (1 MiB).
_CHUNK = 1024 * 1024


def sha256_bytes(data: bytes) -> str:
    """Huella SHA-256 (hex) de unos bytes en memoria."""
    return hashlib.sha256(data).hexdigest()


def sha256_file(path: os.PathLike | str) -> str:
    """Huella SHA-256 (hex) de un archivo, leyendolo por bloques."""
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for block in iter(lambda: f.read(_CHUNK), b""):
            h.update(block)
    return h.hexdigest()


class HashCache:
    """Cache en disco de huellas de archivos del servidor.

    La clave es la ruta absoluta; el valor guarda tamano, mtime y huella.
    Si el archivo cambio (distinto tamano o mtime), se recalcula.
    """

    def __init__(self, cache_path: Path):
        self.cache_path = Path(cache_path)
        self._data: Dict[str, dict] = {}
        self._load()

    def _load(self) -> None:
        try:
            self._data = json.loads(self.cache_path.read_text("utf-8"))
        except (FileNotFoundError, json.JSONDecodeError):
            self._data = {}

    def _save(self) -> None:
        self.cache_path.parent.mkdir(parents=True, exist_ok=True)
        tmp = self.cache_path.with_suffix(".tmp")
        tmp.write_text(json.dumps(self._data), "utf-8")
        os.replace(tmp, self.cache_path)

    def get(self, path: Path) -> Optional[str]:
        """Devuelve la huella del archivo usando la cache si sigue valida."""
        path = Path(path)
        try:
            st = path.stat()
        except FileNotFoundError:
            return None
        key = str(path)
        entry = self._data.get(key)
        if entry and entry.get("size") == st.st_size and entry.get("mtime") == st.st_mtime:
            return entry["sha256"]
        digest = sha256_file(path)
        self._data[key] = {"size": st.st_size, "mtime": st.st_mtime, "sha256": digest}
        self._save()
        return digest

    def invalidate(self, path: Path) -> None:
        """Olvida la entrada de una ruta (p. ej. tras moverla o reemplazarla)."""
        self._data.pop(str(Path(path)), None)
        self._save()
