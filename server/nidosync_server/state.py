"""Estado e historial por equipo.

Guarda, por equipo, la ultima subida y un historial de los ultimos dias para
poder mostrar "Ultima subida: hoy 14:03 - 12 archivos - OK" y ver que paso.
"""
from __future__ import annotations

import json
import os
from dataclasses import asdict, dataclass, field
from pathlib import Path
from typing import List, Optional

MAX_HISTORY = 30  # ultimos ~30 dias/eventos


@dataclass
class UploadEvent:
    timestamp: str          # ISO 8601
    files_uploaded: int
    files_skipped: int
    bytes_uploaded: int
    ok: bool
    message: str = ""


@dataclass
class DeviceState:
    device_name: str
    last_seen: Optional[str] = None
    history: List[UploadEvent] = field(default_factory=list)

    def to_dict(self) -> dict:
        return {
            "device_name": self.device_name,
            "last_seen": self.last_seen,
            "history": [asdict(e) for e in self.history],
        }

    @classmethod
    def from_dict(cls, d: dict) -> "DeviceState":
        return cls(
            device_name=d["device_name"],
            last_seen=d.get("last_seen"),
            history=[UploadEvent(**e) for e in d.get("history", [])],
        )


class StateStore:
    def __init__(self, directory: Path):
        self.directory = Path(directory)
        self.directory.mkdir(parents=True, exist_ok=True)

    def _path(self, device_name: str) -> Path:
        return self.directory / f"{device_name}.json"

    def load(self, device_name: str) -> DeviceState:
        try:
            raw = json.loads(self._path(device_name).read_text("utf-8"))
            return DeviceState.from_dict(raw)
        except (FileNotFoundError, json.JSONDecodeError):
            return DeviceState(device_name=device_name)

    def save(self, state: DeviceState) -> None:
        p = self._path(state.device_name)
        tmp = p.with_suffix(".tmp")
        tmp.write_text(json.dumps(state.to_dict(), indent=2, ensure_ascii=False), "utf-8")
        os.replace(tmp, p)

    def record_event(self, device_name: str, event: UploadEvent) -> DeviceState:
        state = self.load(device_name)
        state.last_seen = event.timestamp
        state.history.insert(0, event)
        del state.history[MAX_HISTORY:]
        self.save(state)
        return state

    def touch(self, device_name: str, timestamp: str) -> None:
        state = self.load(device_name)
        state.last_seen = timestamp
        self.save(state)

    def all_devices(self) -> List[DeviceState]:
        out = []
        for p in sorted(self.directory.glob("*.json")):
            try:
                out.append(DeviceState.from_dict(json.loads(p.read_text("utf-8"))))
            except (json.JSONDecodeError, KeyError):
                continue
        return out
