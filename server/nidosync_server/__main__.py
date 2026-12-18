"""Arranque del servicio NidoSync.

Lee la configuracion, baja su propia prioridad (nice/ionice en Linux) y lanza
uvicorn con TLS escuchando SOLO en la IP de la LAN indicada en la config.

  python -m nidosync_server --config /etc/nidosync/config.yaml
"""
from __future__ import annotations

import argparse
import os
import sys


def _lower_priority() -> None:
    """Baja la prioridad del proceso para no ahogar un servidor modesto."""
    try:
        os.nice(10)  # solo existe en Unix
    except (AttributeError, OSError):
        pass


def main(argv=None) -> int:
    parser = argparse.ArgumentParser(prog="nidosync-server")
    parser.add_argument("--config", required=True)
    args = parser.parse_args(argv)

    from .config import Config
    from .app import create_app

    config = Config.load(args.config)
    _lower_priority()

    app = create_app(config)

    import uvicorn

    ssl_kwargs = {}
    if config.cert_file and config.key_file:
        ssl_kwargs = {
            "ssl_certfile": str(config.cert_file),
            "ssl_keyfile": str(config.key_file),
        }

    uvicorn.run(
        app,
        host=config.bind_host,
        port=config.port,
        log_level="info",
        **ssl_kwargs,
    )
    return 0


if __name__ == "__main__":
    sys.exit(main())
