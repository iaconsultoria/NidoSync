"""Esquemas de peticion y respuesta de la API."""
from __future__ import annotations

from typing import List, Optional

from pydantic import BaseModel, Field


class WhoAmI(BaseModel):
    server_id: str
    server_name: str
    version: str


class PairRequest(BaseModel):
    code: str = Field(..., min_length=4, max_length=64)
    device_name: str = Field(..., min_length=1, max_length=64)


class PairResponse(BaseModel):
    token: str
    device_name: str
    server_id: str
    server_name: str


class CheckRequest(BaseModel):
    path: str = Field(..., description="Ruta relativa dentro de la carpeta del equipo")
    sha256: str = Field(..., min_length=64, max_length=64)
    size: int = Field(..., ge=0)


class CheckResponse(BaseModel):
    action: str   # "skip" | "upload"
    reason: str   # "present" | "absent" | "changed"
    offset: int   # byte desde el que reanudar


class UploadResponse(BaseModel):
    status: str                      # "stored" | "unchanged" | "partial"
    received: int                    # bytes totales en el temporal
    complete: bool
    versioned: Optional[str] = None  # ruta de la version apartada, si hubo


class DeviceStatus(BaseModel):
    device_name: str
    last_seen: Optional[str]
    history: List[dict]


class StatusResponse(BaseModel):
    server_name: str
    devices: List[DeviceStatus]
