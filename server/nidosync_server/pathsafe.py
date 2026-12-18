"""Saneado de rutas: un equipo nunca puede escribir fuera de su carpeta.

Regla de oro: la ruta que envia el equipo es SIEMPRE relativa a la carpeta de
ese equipo. Rechazamos rutas absolutas, con "..", con letra de unidad (C:),
con bytes nulos o que, una vez resueltas, se salgan de la carpeta del equipo.
"""
from __future__ import annotations

import os
import re
from pathlib import Path, PurePosixPath


class UnsafePathError(ValueError):
    """Se lanza cuando una ruta relativa es peligrosa o no permitida."""


# Letra de unidad de Windows al principio, p. ej. "C:" o "c:/".
_DRIVE_RE = re.compile(r"^[A-Za-z]:")


def _normalize_relative(relative_path: str) -> PurePosixPath:
    """Valida y normaliza la ruta relativa recibida de un equipo.

    Devuelve un PurePosixPath con las partes seguras. Lanza UnsafePathError
    ante cualquier intento de salirse de la carpeta.
    """
    if relative_path is None:
        raise UnsafePathError("ruta vacia")

    raw = str(relative_path)

    if raw == "" or raw.strip() == "":
        raise UnsafePathError("ruta vacia")

    if "\x00" in raw:
        raise UnsafePathError("la ruta contiene un byte nulo")

    # Unificamos separadores de Windows a '/'.
    unified = raw.replace("\\", "/")

    # Rutas absolutas: empiezan por '/' o por letra de unidad (C:).
    if unified.startswith("/"):
        raise UnsafePathError("no se permiten rutas absolutas")
    if _DRIVE_RE.match(unified):
        raise UnsafePathError("no se permiten rutas con letra de unidad")

    parts = []
    for part in unified.split("/"):
        if part in ("", "."):
            # Ignoramos partes vacias (p. ej. '//') y '.' (directorio actual).
            continue
        if part == "..":
            raise UnsafePathError("no se permite '..' en la ruta")
        parts.append(part)

    if not parts:
        raise UnsafePathError("la ruta no apunta a ningun archivo")

    return PurePosixPath(*parts)


def safe_join(device_root: Path, relative_path: str) -> Path:
    """Une la carpeta del equipo con la ruta relativa de forma segura.

    Comprueba, ademas de las reglas sintacticas, que la ruta resultante queda
    DENTRO de device_root tras resolver enlaces y '..' del sistema de archivos.
    """
    device_root = Path(device_root).resolve()
    rel = _normalize_relative(relative_path)
    candidate = (device_root / Path(*rel.parts)).resolve()

    # Verificacion final: candidate debe estar dentro de device_root.
    try:
        candidate.relative_to(device_root)
    except ValueError:
        raise UnsafePathError("la ruta se sale de la carpeta del equipo")

    return candidate


def safe_device_name(name: str) -> str:
    """Normaliza el nombre de un equipo para usarlo como carpeta.

    Permite letras, numeros, guion, guion bajo y punto; el resto se sustituye
    por guion. Evita nombres vacios, '.', '..' y rutas.
    """
    if not name or not name.strip():
        raise UnsafePathError("nombre de equipo vacio")
    # \w (modo unicode por defecto en Python 3) admite letras acentuadas.
    cleaned = re.sub(r"[^\w.-]+", "-", name.strip(), flags=re.UNICODE)
    cleaned = cleaned.strip("-.")
    if cleaned in ("", ".", ".."):
        raise UnsafePathError("nombre de equipo invalido")
    return cleaned
