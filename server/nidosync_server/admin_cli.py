"""nidosync-admin: inicializar el servidor, emparejar equipos y ver estado.

Uso tipico:
  nidosync-admin init   --config /etc/nidosync/config.yaml --bind-host 192.168.1.50
  nidosync-admin pair   --config /etc/nidosync/config.yaml          # muestra codigo + QR
  nidosync-admin status --config /etc/nidosync/config.yaml
  nidosync-admin revoke --config /etc/nidosync/config.yaml --device MiPC
"""
from __future__ import annotations

import argparse
import secrets
import sys
from datetime import datetime
from pathlib import Path

from . import __version__


def _load_config(path: str):
    from .config import Config

    return Config.load(path)


def cmd_init(args) -> int:
    from .config import Config, DEFAULT_PORT
    from .certs import generate_self_signed

    config_path = Path(args.config)
    state_dir = Path(args.state_dir).expanduser()
    data_dir = Path(args.data_dir).expanduser()
    cert_file = state_dir / "certs" / "cert.pem"
    key_file = state_dir / "certs" / "key.pem"

    server_id = secrets.token_hex(16)
    san = [args.bind_host]
    if args.bind_host not in ("127.0.0.1", "localhost"):
        san.append("localhost")
    fingerprint = generate_self_signed(
        cert_file, key_file, common_name=args.server_name, san_hosts=san
    )

    config = Config(
        server_id=server_id,
        server_name=args.server_name,
        bind_host=args.bind_host,
        port=args.port,
        data_dir=data_dir,
        state_dir=state_dir,
        cert_file=cert_file,
        key_file=key_file,
    )
    config.ensure_dirs()
    config.save(config_path)

    print("NidoSync inicializado.")
    print(f"  Configuracion:   {config_path}")
    print(f"  server_id:       {server_id}")
    print(f"  Escucha en:      https://{args.bind_host}:{args.port}")
    print(f"  Datos (destino): {data_dir}")
    print(f"  Certificado:     {cert_file}")
    print(f"  Huella del cert: {fingerprint}")
    return 0


def cmd_pair(args) -> int:
    from .pairing import PairingStore

    config = _load_config(args.config)
    config.ensure_dirs()
    store = PairingStore(config.pairings_file)
    code = store.create(datetime.now(), ttl_minutes=args.ttl, device_name=args.device)

    from .certs import fingerprint_of_cert_file

    fingerprint = fingerprint_of_cert_file(config.cert_file) if config.cert_file else ""
    payload = {
        "v": 1,
        "server_id": config.server_id,
        "server_name": config.server_name,
        "host": args.host or config.bind_host,
        "port": config.port,
        "cert_sha256": fingerprint,
        "code": code,
    }

    print(f"\n  Codigo de emparejamiento: {code}")
    print(f"  Valido durante {args.ttl} minutos.\n")
    _print_qr(payload)
    return 0


def _print_qr(payload: dict) -> None:
    import json

    text = json.dumps(payload, separators=(",", ":"))
    try:
        import qrcode

        qr = qrcode.QRCode(border=1)
        qr.add_data(text)
        qr.make(fit=True)
        qr.print_ascii(invert=True)
    except Exception:
        print("(instala 'qrcode' para ver el QR en el terminal)")
    print("\n  Datos (por si tecleas a mano):")
    print(f"    {text}\n")


def cmd_status(args) -> int:
    from .state import StateStore
    from .auth import TokenStore

    config = _load_config(args.config)
    tokens = TokenStore(config.tokens_file)
    states = StateStore(config.state_history_dir)

    active = tokens.list_devices()
    print(f"Servidor: {config.server_name}  (server_id {config.server_id})")
    print(f"Equipos emparejados activos: {len(active)}")
    for st in states.all_devices():
        last = st.last_seen or "nunca"
        print(f"\n  - {st.device_name}  (ultima actividad: {last})")
        for e in st.history[:5]:
            estado = "OK" if e.ok else "ERROR"
            print(
                f"      {e.timestamp}  {estado}  "
                f"subidos={e.files_uploaded} saltados={e.files_skipped} "
                f"bytes={e.bytes_uploaded}  {e.message}"
            )
    return 0


def cmd_revoke(args) -> int:
    from .auth import TokenStore

    config = _load_config(args.config)
    tokens = TokenStore(config.tokens_file)
    n = tokens.revoke_device(args.device)
    print(f"Revocados {n} token(s) del equipo '{args.device}'.")
    return 0


def build_parser() -> argparse.ArgumentParser:
    p = argparse.ArgumentParser(prog="nidosync-admin", description="Administracion de NidoSync")
    p.add_argument("--version", action="version", version=f"NidoSync {__version__}")
    sub = p.add_subparsers(dest="command", required=True)

    pi = sub.add_parser("init", help="Inicializa el servidor (config + certificado)")
    pi.add_argument("--config", required=True)
    pi.add_argument("--bind-host", required=True, help="IP de la LAN donde escuchar")
    pi.add_argument("--port", type=int, default=8787)
    pi.add_argument("--server-name", default="NidoSync")
    pi.add_argument("--data-dir", default=str(Path.home() / "Servidor" / "NidoSync"))
    pi.add_argument("--state-dir", default=str(Path.home() / ".local" / "share" / "nidosync"))
    pi.set_defaults(func=cmd_init)

    pp = sub.add_parser("pair", help="Genera un codigo/QR de emparejamiento")
    pp.add_argument("--config", required=True)
    pp.add_argument("--ttl", type=int, default=15, help="Minutos de validez")
    pp.add_argument("--device", default=None, help="Fijar el nombre del equipo (opcional)")
    pp.add_argument("--host", default=None, help="IP a anunciar en el QR (por defecto bind_host)")
    pp.set_defaults(func=cmd_pair)

    ps = sub.add_parser("status", help="Muestra el estado de los equipos")
    ps.add_argument("--config", required=True)
    ps.set_defaults(func=cmd_status)

    pr = sub.add_parser("revoke", help="Revoca los tokens de un equipo")
    pr.add_argument("--config", required=True)
    pr.add_argument("--device", required=True)
    pr.set_defaults(func=cmd_revoke)

    return p


def main(argv=None) -> int:
    parser = build_parser()
    args = parser.parse_args(argv)
    return args.func(args)


if __name__ == "__main__":
    sys.exit(main())
