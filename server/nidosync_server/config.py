"""Configuracion del servidor.

NINGUN dato privado vive en el repositorio. La configuracion se crea al
instalar (comando `nidosync-admin init`) y se guarda fuera del codigo:
  - data_dir : carpeta destino de los archivos subidos (entra en la copia 09:00)
  - state_dir: carpeta interna del servicio (tokens, estado, certificados)
Puede cargarse de un YAML o construirse a mano (p. ej. en las pruebas).
"""
from __future__ import annotations

import os
from dataclasses import dataclass, field
from pathlib import Path
from typing import List, Optional

DEFAULT_PORT = 8787
DEFAULT_MAX_FILE_BYTES = 5 * 1024 * 1024 * 1024  # 5 GiB por archivo, configurable.


@dataclass
class Config:
    # Identidad del servidor (se genera en `init`, no es secreta).
    server_id: str = ""
    server_name: str = "NidoSync"

    # Red: por defecto solo escucha en la IP de la LAN que indiques al instalar.
    bind_host: str = "127.0.0.1"
    port: int = DEFAULT_PORT

    # Carpetas.
    data_dir: Path = field(default_factory=lambda: Path.home() / "Servidor" / "NidoSync")
    state_dir: Path = field(default_factory=lambda: Path.home() / ".local" / "share" / "nidosync")

    # Certificado TLS (lo genera `init`). Rutas fuera del repo.
    cert_file: Optional[Path] = None
    key_file: Optional[Path] = None

    # Limites.
    max_file_bytes: int = DEFAULT_MAX_FILE_BYTES

    def __post_init__(self) -> None:
        self.data_dir = Path(self.data_dir)
        self.state_dir = Path(self.state_dir)
        if self.cert_file:
            self.cert_file = Path(self.cert_file)
        if self.key_file:
            self.key_file = Path(self.key_file)

    # --- Rutas derivadas dentro de state_dir ---
    @property
    def tokens_file(self) -> Path:
        return self.state_dir / "tokens.json"

    @property
    def pairings_file(self) -> Path:
        return self.state_dir / "pairings.json"

    @property
    def state_history_dir(self) -> Path:
        return self.state_dir / "state"

    @property
    def hashcache_file(self) -> Path:
        return self.state_dir / "hashcache.json"

    def device_root(self, device_name: str) -> Path:
        """Carpeta destino de un equipo: data_dir/<equipo>/."""
        return self.data_dir / device_name

    def ensure_dirs(self) -> None:
        self.data_dir.mkdir(parents=True, exist_ok=True)
        self.state_dir.mkdir(parents=True, exist_ok=True)
        self.state_history_dir.mkdir(parents=True, exist_ok=True)

    # --- Carga / guardado en YAML ---
    @classmethod
    def from_dict(cls, d: dict) -> "Config":
        known = {f.name for f in cls.__dataclass_fields__.values()}  # type: ignore[attr-defined]
        return cls(**{k: v for k, v in d.items() if k in known})

    @classmethod
    def load(cls, path: os.PathLike | str) -> "Config":
        import yaml  # import diferido: las pruebas pueden no necesitar YAML

        data = yaml.safe_load(Path(path).read_text("utf-8")) or {}
        return cls.from_dict(data)

    def to_dict(self) -> dict:
        return {
            "server_id": self.server_id,
            "server_name": self.server_name,
            "bind_host": self.bind_host,
            "port": self.port,
            "data_dir": str(self.data_dir),
            "state_dir": str(self.state_dir),
            "cert_file": str(self.cert_file) if self.cert_file else None,
            "key_file": str(self.key_file) if self.key_file else None,
            "max_file_bytes": self.max_file_bytes,
        }

    def save(self, path: os.PathLike | str) -> None:
        import yaml

        p = Path(path)
        p.parent.mkdir(parents=True, exist_ok=True)
        p.write_text(yaml.safe_dump(self.to_dict(), allow_unicode=True, sort_keys=False), "utf-8")
