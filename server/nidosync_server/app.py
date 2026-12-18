"""Aplicacion FastAPI de NidoSync.

Expone la API que usan los equipos (emparejar, comprobar, subir) y una vista
de estado. Pensada para escuchar SOLO en la IP de la red local.
"""
from __future__ import annotations

from datetime import datetime
from typing import Callable, Optional

from fastapi import Depends, FastAPI, Header, HTTPException, Query, Request
from fastapi.responses import JSONResponse

from . import __version__
from .auth import TokenStore
from .config import Config
from .hashing import HashCache
from .models import (
    CheckRequest,
    CheckResponse,
    DeviceStatus,
    PairRequest,
    PairResponse,
    StatusResponse,
    UploadResponse,
    WhoAmI,
)
from .pairing import PairingStore
from .pathsafe import UnsafePathError, safe_device_name
from .state import StateStore, UploadEvent
from .storage import DeviceStorage, StorageError


def create_app(config: Config, now: Callable[[], datetime] = datetime.now) -> FastAPI:
    config.ensure_dirs()

    tokens = TokenStore(config.tokens_file)
    pairings = PairingStore(config.pairings_file)
    states = StateStore(config.state_history_dir)
    hash_cache = HashCache(config.hashcache_file)

    app = FastAPI(title="NidoSync", version=__version__)
    app.state.config = config
    app.state.tokens = tokens
    app.state.pairings = pairings
    app.state.states = states
    app.state.hash_cache = hash_cache
    app.state.now = now

    def storage_for(device_name: str) -> DeviceStorage:
        return DeviceStorage(
            device_root=config.device_root(device_name),
            max_file_bytes=config.max_file_bytes,
            hash_cache=hash_cache,
            now=now,
        )

    # --- Dependencia de autenticacion por token ---
    def require_device(authorization: Optional[str] = Header(default=None)) -> str:
        if not authorization or not authorization.lower().startswith("bearer "):
            raise HTTPException(status_code=401, detail="Falta el token")
        token = authorization.split(" ", 1)[1].strip()
        device_name = tokens.resolve(token)
        if device_name is None:
            raise HTTPException(status_code=401, detail="Token no valido o revocado")
        return device_name

    # --- Identidad del servidor (sin autenticacion) ---
    @app.get("/api/v1/whoami", response_model=WhoAmI)
    def whoami() -> WhoAmI:
        return WhoAmI(
            server_id=config.server_id,
            server_name=config.server_name,
            version=__version__,
        )

    # --- Emparejamiento ---
    @app.post("/api/v1/pair", response_model=PairResponse)
    def pair(req: PairRequest) -> PairResponse:
        try:
            pairing = pairings.redeem(req.code, now())
        except ValueError as e:
            raise HTTPException(status_code=400, detail=str(e))

        # El servidor puede fijar el nombre; si no, lo elige el equipo.
        chosen = pairing.device_name or req.device_name
        try:
            device_name = safe_device_name(chosen)
        except UnsafePathError as e:
            raise HTTPException(status_code=400, detail=f"Nombre de equipo invalido: {e}")

        token = tokens.create_token(device_name, now().isoformat())
        states.touch(device_name, now().isoformat())
        return PairResponse(
            token=token,
            device_name=device_name,
            server_id=config.server_id,
            server_name=config.server_name,
        )

    # --- Comprobar si hay que subir y desde que byte ---
    @app.post("/api/v1/check", response_model=CheckResponse)
    def check(req: CheckRequest, device_name: str = Depends(require_device)) -> CheckResponse:
        storage = storage_for(device_name)
        try:
            result = storage.check(req.path, req.sha256)
        except UnsafePathError as e:
            raise HTTPException(status_code=400, detail=f"Ruta no permitida: {e}")
        return CheckResponse(action=result.action, reason=result.reason, offset=result.offset)

    # --- Subida de un trozo (reanudable) ---
    @app.post("/api/v1/upload", response_model=UploadResponse)
    async def upload(
        request: Request,
        path: str = Query(...),
        sha256: str = Query(..., min_length=64, max_length=64),
        offset: int = Query(..., ge=0),
        total: int = Query(..., ge=0),
        device_name: str = Depends(require_device),
    ) -> UploadResponse:
        storage = storage_for(device_name)
        data = await request.body()
        try:
            received = storage.write_chunk(sha256, offset, data, total)
        except UnsafePathError as e:
            raise HTTPException(status_code=400, detail=f"Ruta no permitida: {e}")
        except StorageError as e:
            raise HTTPException(status_code=400, detail=str(e))

        if received < total:
            # Subida incompleta: el equipo seguira enviando desde 'received'.
            return UploadResponse(status="partial", received=received, complete=False)

        # Trozo final: verificamos la huella y colocamos el archivo.
        try:
            final = storage.finalize(path, sha256)
        except UnsafePathError as e:
            raise HTTPException(status_code=400, detail=f"Ruta no permitida: {e}")
        except StorageError as e:
            # La huella no coincidio: pedimos que reintente desde cero.
            raise HTTPException(status_code=409, detail=str(e))

        return UploadResponse(
            status=final.status,
            received=received,
            complete=True,
            versioned=final.versioned,
        )

    # --- Estado (requiere token; cada equipo ve su propio estado) ---
    @app.get("/api/v1/status", response_model=StatusResponse)
    def status(device_name: str = Depends(require_device)) -> StatusResponse:
        st = states.load(device_name)
        return StatusResponse(
            server_name=config.server_name,
            devices=[
                DeviceStatus(
                    device_name=st.device_name,
                    last_seen=st.last_seen,
                    history=[e.__dict__ if hasattr(e, "__dict__") else e for e in st.history],
                )
            ],
        )

    # --- Registro de resultado de una sesion de subida (lo llama el equipo) ---
    @app.post("/api/v1/report")
    def report(
        files_uploaded: int = Query(0, ge=0),
        files_skipped: int = Query(0, ge=0),
        bytes_uploaded: int = Query(0, ge=0),
        ok: bool = Query(True),
        message: str = Query(""),
        device_name: str = Depends(require_device),
    ) -> dict:
        event = UploadEvent(
            timestamp=now().isoformat(timespec="seconds"),
            files_uploaded=files_uploaded,
            files_skipped=files_skipped,
            bytes_uploaded=bytes_uploaded,
            ok=ok,
            message=message,
        )
        states.record_event(device_name, event)
        return {"recorded": True}

    @app.exception_handler(UnsafePathError)
    async def _unsafe(_request: Request, exc: UnsafePathError) -> JSONResponse:
        return JSONResponse(status_code=400, content={"detail": f"Ruta no permitida: {exc}"})

    return app
