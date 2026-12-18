"""Configuracion comun de las pruebas.

Todo ocurre en carpetas temporales: NUNCA se tocan archivos reales.
"""
from __future__ import annotations

from datetime import datetime
from pathlib import Path

import pytest

from nidosync_server.config import Config


class Clock:
    """Reloj controlable para que las versiones apartadas sean deterministas."""

    def __init__(self, start: datetime):
        self.value = start

    def __call__(self) -> datetime:
        return self.value

    def advance(self, **kwargs) -> None:
        from datetime import timedelta

        self.value = self.value + timedelta(**kwargs)


@pytest.fixture
def clock() -> Clock:
    return Clock(datetime(2026, 1, 2, 14, 0, 0))


@pytest.fixture
def config(tmp_path: Path) -> Config:
    return Config(
        server_id="servidor-de-prueba-0001",
        server_name="Servidor de prueba",
        bind_host="127.0.0.1",
        port=8787,
        data_dir=tmp_path / "datos",
        state_dir=tmp_path / "estado",
        max_file_bytes=10 * 1024 * 1024,
    )


@pytest.fixture
def app(config: Config, clock: Clock):
    from nidosync_server.app import create_app

    return create_app(config, now=clock)


@pytest.fixture
def client(app):
    from fastapi.testclient import TestClient

    return TestClient(app)


@pytest.fixture
def token(app, clock: Clock) -> str:
    """Empareja un equipo 'MiPC' y devuelve su token."""
    code = app.state.pairings.create(clock())
    from fastapi.testclient import TestClient

    with TestClient(app) as c:
        r = c.post("/api/v1/pair", json={"code": code, "device_name": "MiPC"})
        assert r.status_code == 200, r.text
        return r.json()["token"]


@pytest.fixture
def auth(token: str) -> dict:
    return {"Authorization": f"Bearer {token}"}
