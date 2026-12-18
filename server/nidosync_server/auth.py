"""Tokens por equipo, revocables.

Cada equipo tiene un token (secreto) que se le entrega al emparejar. En disco
NO guardamos el token en claro, solo su huella SHA-256; asi, aunque alguien
lea el fichero, no obtiene el secreto. El token puede revocarse.
"""
from __future__ import annotations

import json
import os
import secrets
from dataclasses import dataclass
from pathlib import Path
from typing import Dict, Optional

from .hashing import sha256_bytes


def _hash_token(token: str) -> str:
    return sha256_bytes(token.encode("utf-8"))


@dataclass
class DeviceToken:
    device_name: str
    token_sha256: str
    created_at: str
    revoked: bool = False


class TokenStore:
    """Almacen de tokens en un JSON dentro de state_dir."""

    def __init__(self, path: Path):
        self.path = Path(path)
        self._tokens: Dict[str, DeviceToken] = {}  # clave: token_sha256
        self._load()

    def _load(self) -> None:
        try:
            raw = json.loads(self.path.read_text("utf-8"))
        except (FileNotFoundError, json.JSONDecodeError):
            raw = []
        self._tokens = {
            t["token_sha256"]: DeviceToken(**t) for t in raw
        }

    def _save(self) -> None:
        self.path.parent.mkdir(parents=True, exist_ok=True)
        tmp = self.path.with_suffix(".tmp")
        data = [vars(t) for t in self._tokens.values()]
        tmp.write_text(json.dumps(data, indent=2, ensure_ascii=False), "utf-8")
        os.replace(tmp, self.path)

    def create_token(self, device_name: str, created_at: str) -> str:
        """Genera un token nuevo para un equipo y devuelve el secreto en claro.

        El secreto solo se devuelve aqui (en el emparejamiento); luego solo
        queda su huella.
        """
        self._load()  # no pisar tokens escritos por otro proceso
        token = secrets.token_urlsafe(32)
        entry = DeviceToken(
            device_name=device_name,
            token_sha256=_hash_token(token),
            created_at=created_at,
        )
        self._tokens[entry.token_sha256] = entry
        self._save()
        return token

    def resolve(self, token: str) -> Optional[str]:
        """Devuelve el nombre del equipo si el token es valido y no revocado."""
        # Releemos del disco: el servidor y 'nidosync-admin' son procesos
        # distintos; asi el servidor ve al momento las revocaciones.
        self._load()
        entry = self._tokens.get(_hash_token(token))
        if entry is None or entry.revoked:
            return None
        return entry.device_name

    def revoke_device(self, device_name: str) -> int:
        """Revoca todos los tokens de un equipo. Devuelve cuantos revoco."""
        self._load()
        n = 0
        for entry in self._tokens.values():
            if entry.device_name == device_name and not entry.revoked:
                entry.revoked = True
                n += 1
        if n:
            self._save()
        return n

    def list_devices(self) -> Dict[str, DeviceToken]:
        """Mapa nombre_equipo -> token activo mas reciente (o cualquiera)."""
        self._load()
        result: Dict[str, DeviceToken] = {}
        for entry in self._tokens.values():
            if entry.revoked:
                continue
            result[entry.device_name] = entry
        return result
