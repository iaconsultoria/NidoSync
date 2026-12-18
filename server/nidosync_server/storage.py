"""Almacenamiento de archivos subidos: sin borrar, sin sobrescribir.

Garantias que cumple este modulo (y que estan cubiertas por las pruebas):

1. No sobrescribir: si llega un archivo con la MISMA huella que el que ya hay,
   no se toca nada. Si cambia, se sube el nuevo y el anterior se APARTA en
   `.nidosync/versiones/` con la fecha. Nunca se borra.
2. Verificacion por huella: la subida se escribe primero en un temporal
   (`.nidosync/tmp/<sha>.part`). Solo si la huella del temporal coincide con la
   esperada se renombra (os.replace, atomico) al destino final.
3. Reanudable: si una subida se corta, el temporal conserva lo recibido; el
   equipo consulta cuantos bytes hay y continua desde ahi. Nunca quedan
   archivos a medias en el destino final.
"""
from __future__ import annotations

import os
import shutil
from dataclasses import dataclass
from datetime import datetime
from pathlib import Path
from typing import Callable, Optional

from . import pathsafe
from .hashing import HashCache, sha256_file

# Subcarpetas internas dentro de la carpeta de cada equipo.
_META_DIR = ".nidosync"
_TMP_DIR = "tmp"
_VERSIONS_DIR = "versiones"


class StorageError(Exception):
    """Error de almacenamiento (p. ej. huella que no coincide)."""


@dataclass
class CheckResult:
    action: str          # "skip" | "upload"
    reason: str          # "present" | "absent" | "changed"
    offset: int          # bytes ya recibidos en el temporal (para reanudar)


@dataclass
class FinalizeResult:
    status: str          # "stored" | "unchanged"
    versioned: Optional[str]  # ruta relativa de la version apartada, si hubo


def _default_now() -> datetime:
    return datetime.now()


class DeviceStorage:
    """Operaciones de almacenamiento para la carpeta de UN equipo.

    `now` se puede inyectar para que las pruebas controlen la fecha de las
    versiones apartadas.
    """

    def __init__(
        self,
        device_root: Path,
        max_file_bytes: int,
        hash_cache: Optional[HashCache] = None,
        now: Callable[[], datetime] = _default_now,
    ):
        self.device_root = Path(device_root)
        self.max_file_bytes = max_file_bytes
        self.hash_cache = hash_cache
        self._now = now
        self.device_root.mkdir(parents=True, exist_ok=True)
        self._tmp_root.mkdir(parents=True, exist_ok=True)

    # --- rutas internas ---
    @property
    def _meta_root(self) -> Path:
        return self.device_root / _META_DIR

    @property
    def _tmp_root(self) -> Path:
        return self._meta_root / _TMP_DIR

    @property
    def _versions_root(self) -> Path:
        return self._meta_root / _VERSIONS_DIR

    def _tmp_path(self, sha256: str) -> Path:
        # El temporal se identifica por la huella del contenido esperado: asi,
        # si el contenido cambia, se usa un temporal distinto.
        safe = pathsafe.safe_device_name(sha256)
        return self._tmp_root / f"{safe}.part"

    # --- huella de un archivo del servidor (con cache si esta disponible) ---
    def _sha_of(self, path: Path) -> str:
        if self.hash_cache is not None:
            digest = self.hash_cache.get(path)
            if digest is not None:
                return digest
        return sha256_file(path)

    # --- API publica ---
    def current_offset(self, sha256: str) -> int:
        """Bytes ya recibidos del temporal de este contenido (0 si no hay)."""
        tmp = self._tmp_path(sha256)
        try:
            return tmp.stat().st_size
        except FileNotFoundError:
            return 0

    def check(self, relative_path: str, sha256: str) -> CheckResult:
        """Decide si hay que subir el archivo y desde que byte reanudar."""
        final = pathsafe.safe_join(self.device_root, relative_path)
        offset = self.current_offset(sha256)
        if final.exists() and final.is_file():
            existing = self._sha_of(final)
            if existing == sha256:
                return CheckResult(action="skip", reason="present", offset=0)
            return CheckResult(action="upload", reason="changed", offset=offset)
        return CheckResult(action="upload", reason="absent", offset=offset)

    def write_chunk(self, sha256: str, offset: int, data: bytes, total_size: int) -> int:
        """Escribe un trozo en el temporal y devuelve el nuevo tamano.

        - offset debe ser 0 (empezar) o coincidir con el tamano actual
          (continuar). Permitimos reescribir desde un punto anterior (reenvio).
        - Controla el limite de tamano total.
        """
        if total_size > self.max_file_bytes:
            raise StorageError(
                f"archivo demasiado grande: {total_size} > {self.max_file_bytes}"
            )
        if offset < 0:
            raise StorageError("offset negativo")

        tmp = self._tmp_path(sha256)
        tmp.parent.mkdir(parents=True, exist_ok=True)

        current = self.current_offset(sha256)
        if offset > current:
            # Hay un hueco: no podemos dejar el temporal inconsistente.
            raise StorageError(
                f"hueco en la subida: offset {offset} > recibido {current}"
            )

        mode = "r+b" if tmp.exists() else "wb"
        with open(tmp, mode) as f:
            f.seek(offset)
            f.write(data)
            f.truncate()  # descarta cualquier resto posterior (reenvio limpio)
            new_size = f.tell()

        if new_size > total_size:
            raise StorageError("se recibieron mas bytes de los anunciados")
        return new_size

    def finalize(self, relative_path: str, sha256: str) -> FinalizeResult:
        """Verifica la huella del temporal y lo coloca en su sitio.

        Si el destino ya existe con contenido distinto, lo aparta en
        `.nidosync/versiones/` antes de colocar el nuevo. Nunca borra datos.
        """
        final = pathsafe.safe_join(self.device_root, relative_path)
        tmp = self._tmp_path(sha256)
        if not tmp.exists():
            raise StorageError("no hay subida temporal que finalizar")

        # 1) Verificacion por huella: condicion para aceptar el archivo.
        real = sha256_file(tmp)
        if real != sha256:
            tmp.unlink(missing_ok=True)
            raise StorageError(
                f"la huella no coincide: esperada {sha256}, calculada {real}"
            )

        # 2) Si ya existe con la misma huella, no tocamos nada.
        versioned_rel: Optional[str] = None
        if final.exists() and final.is_file():
            existing = self._sha_of(final)
            if existing == sha256:
                tmp.unlink(missing_ok=True)
                return FinalizeResult(status="unchanged", versioned=None)
            # 3) Cambio: apartamos la version anterior con la fecha.
            versioned_rel = self._archive_version(final, relative_path)

        # 4) Colocacion atomica del nuevo contenido.
        final.parent.mkdir(parents=True, exist_ok=True)
        os.replace(tmp, final)
        if self.hash_cache is not None:
            self.hash_cache.invalidate(final)
        return FinalizeResult(status="stored", versioned=versioned_rel)

    def _archive_version(self, final: Path, relative_path: str) -> str:
        """Mueve el archivo actual a `.nidosync/versiones/` con fecha."""
        rel = pathsafe._normalize_relative(relative_path)
        stamp = self._now().strftime("%Y-%m-%d_%H%M%S")
        name = rel.name
        if "." in name:
            base, ext = name.rsplit(".", 1)
            versioned_name = f"{base}.{stamp}.{ext}"
        else:
            versioned_name = f"{name}.{stamp}"
        dest_dir = self._versions_root / Path(*rel.parent.parts)
        dest_dir.mkdir(parents=True, exist_ok=True)
        dest = dest_dir / versioned_name
        # Si (muy raro) ya existe esa version exacta, no la pisamos.
        counter = 1
        while dest.exists():
            dest = dest_dir / f"{versioned_name}.{counter}"
            counter += 1
        shutil.move(str(final), str(dest))
        if self.hash_cache is not None:
            self.hash_cache.invalidate(final)
        return str(dest.relative_to(self.device_root)).replace(os.sep, "/")
