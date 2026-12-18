"""Emparejamiento inicial de equipos nuevos.

El servidor genera un codigo de un solo uso (que tambien se muestra como QR).
El equipo lo presenta junto al nombre que quiere usar; si el codigo es valido
y no ha caducado, se le entrega un token. El codigo se guarda hasheado y con
fecha de caducidad; al usarse, se marca como gastado.
"""
from __future__ import annotations

import json
import os
import secrets
from dataclasses import dataclass
from datetime import datetime, timedelta
from pathlib import Path
from typing import Dict, Optional

from .hashing import sha256_bytes

# Alfabeto sin caracteres ambiguos (sin O/0, I/1) para teclear comodo.
_ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
DEFAULT_TTL_MINUTES = 15


def _hash_code(code: str) -> str:
    return sha256_bytes(code.upper().strip().encode("utf-8"))


def generate_code(length: int = 8) -> str:
    return "".join(secrets.choice(_ALPHABET) for _ in range(length))


@dataclass
class Pairing:
    code_sha256: str
    expires_at: str  # ISO 8601
    used: bool = False
    device_name: Optional[str] = None  # opcional: fijar nombre desde el servidor


class PairingStore:
    def __init__(self, path: Path):
        self.path = Path(path)
        self._pairings: Dict[str, Pairing] = {}
        self._load()

    def _load(self) -> None:
        try:
            raw = json.loads(self.path.read_text("utf-8"))
        except (FileNotFoundError, json.JSONDecodeError):
            raw = []
        self._pairings = {p["code_sha256"]: Pairing(**p) for p in raw}

    def _save(self) -> None:
        self.path.parent.mkdir(parents=True, exist_ok=True)
        tmp = self.path.with_suffix(".tmp")
        data = [vars(p) for p in self._pairings.values()]
        tmp.write_text(json.dumps(data, indent=2, ensure_ascii=False), "utf-8")
        os.replace(tmp, self.path)

    def create(
        self,
        now: datetime,
        ttl_minutes: int = DEFAULT_TTL_MINUTES,
        device_name: Optional[str] = None,
    ) -> str:
        """Crea un codigo nuevo y lo devuelve en claro (para mostrar/QR)."""
        self._load()  # procesos distintos (admin crea, servidor canjea)
        code = generate_code()
        expires = (now + timedelta(minutes=ttl_minutes)).isoformat()
        pairing = Pairing(
            code_sha256=_hash_code(code),
            expires_at=expires,
            device_name=device_name,
        )
        self._pairings[pairing.code_sha256] = pairing
        self._save()
        return code

    def redeem(self, code: str, now: datetime) -> Pairing:
        """Canjea un codigo: valida que exista, no este usado ni caducado.

        Lo marca como usado y devuelve el Pairing. Lanza ValueError si no vale.
        """
        self._load()  # ver codigos creados por 'nidosync-admin pair'
        key = _hash_code(code)
        pairing = self._pairings.get(key)
        if pairing is None:
            raise ValueError("codigo de emparejamiento no valido")
        if pairing.used:
            raise ValueError("codigo de emparejamiento ya utilizado")
        if now > datetime.fromisoformat(pairing.expires_at):
            raise ValueError("codigo de emparejamiento caducado")
        pairing.used = True
        self._save()
        return pairing

    def purge_expired(self, now: datetime) -> int:
        """Elimina codigos usados o caducados. Devuelve cuantos quito."""
        before = len(self._pairings)
        self._pairings = {
            k: p
            for k, p in self._pairings.items()
            if not p.used and now <= datetime.fromisoformat(p.expires_at)
        }
        removed = before - len(self._pairings)
        if removed:
            self._save()
        return removed
