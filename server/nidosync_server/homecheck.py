"""Verificacion "estas en casa" (contrato compartido con el cliente).

Antes de subir nada, el equipo debe asegurarse de que:
  1. Llega al servidor en la red local (reachable).
  2. El certificado TLS coincide con el que fijo al emparejar (cert_match):
     asi sabe que habla con ESTE servidor y no con otro que suplante la IP.
  3. El `server_id` que devuelve /whoami coincide con el emparejado
     (server_id_match).

Si cualquiera falla, NO se sube nada (no esta en casa / no es su servidor).

Esta logica se implementa aqui en Python para poder probarla, y el cliente
Flutter replica exactamente el mismo contrato.
"""
from __future__ import annotations

from dataclasses import dataclass
from typing import Optional


@dataclass
class HomeExpectation:
    """Lo que el equipo guardo al emparejar."""
    server_id: str
    cert_fingerprint_sha256: str


@dataclass
class HomeObservation:
    """Lo que el equipo observa ahora al contactar con la IP guardada."""
    reachable: bool
    cert_fingerprint_sha256: Optional[str]
    server_id: Optional[str]


@dataclass
class HomeResult:
    reachable: bool
    cert_match: bool
    server_id_match: bool
    reason: str

    @property
    def is_home(self) -> bool:
        return self.reachable and self.cert_match and self.server_id_match


def evaluate_home(expected: HomeExpectation, observed: HomeObservation) -> HomeResult:
    """Decide si el equipo esta en casa frente a SU servidor."""
    if not observed.reachable:
        return HomeResult(False, False, False, "No se encuentra el servidor en la red local")

    cert_match = (
        observed.cert_fingerprint_sha256 is not None
        and observed.cert_fingerprint_sha256 == expected.cert_fingerprint_sha256
    )
    if not cert_match:
        return HomeResult(True, False, False, "El certificado no coincide: podria no ser tu servidor")

    server_id_match = observed.server_id == expected.server_id
    if not server_id_match:
        return HomeResult(True, True, False, "Responde otro servidor distinto al emparejado")

    return HomeResult(True, True, True, "En casa")
