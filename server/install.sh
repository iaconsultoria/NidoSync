#!/usr/bin/env bash
#
# Instalador de NidoSync (servidor) para Ubuntu 24.04.
#
# Que hace:
#   1. Crea un entorno virtual de Python en /opt/nidosync e instala el servicio.
#   2. Inicializa la configuracion y genera el certificado TLS propio.
#   3. Instala un servicio systemd con prioridad baja (nice/ionice) que escucha
#      SOLO en la IP de tu red local.
#
# NO abre puertos en el router ni usa internet. Ejecutalo con sudo EN EL SERVIDOR.
#
# Uso:
#   sudo ./install.sh --bind-host 192.168.1.50 [--port 8787] [--user TU_USUARIO]
#
set -euo pipefail

# --- Valores por defecto ---
PORT=8787
SERVER_NAME="NidoSync"
INSTALL_DIR="/opt/nidosync"
BIND_HOST=""
RUN_USER="${SUDO_USER:-$(whoami)}"
DATA_DIR=""
STATE_DIR=""
SERVICE_NAME="nidosync"

usage() {
  cat <<EOF
Uso: sudo ./install.sh --bind-host <IP_LAN> [opciones]

  --bind-host IP     IP fija de tu servidor en la red local (obligatorio)
  --port N           Puerto (por defecto: $PORT)
  --user USUARIO     Usuario que ejecuta el servicio (por defecto: $RUN_USER)
  --server-name N    Nombre a mostrar del servidor (por defecto: $SERVER_NAME)
  --data-dir RUTA    Carpeta destino de los archivos (por defecto: ~USUARIO/Servidor/NidoSync)
  --install-dir RUTA Carpeta del programa (por defecto: $INSTALL_DIR)
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --bind-host) BIND_HOST="$2"; shift 2;;
    --port) PORT="$2"; shift 2;;
    --user) RUN_USER="$2"; shift 2;;
    --server-name) SERVER_NAME="$2"; shift 2;;
    --data-dir) DATA_DIR="$2"; shift 2;;
    --install-dir) INSTALL_DIR="$2"; shift 2;;
    -h|--help) usage; exit 0;;
    *) echo "Opcion desconocida: $1"; usage; exit 1;;
  esac
done

if [[ "$(uname -s)" != "Linux" ]]; then
  echo "Este instalador es para Linux (tu servidor Ubuntu)."; exit 1
fi
if [[ $EUID -ne 0 ]]; then
  echo "Ejecutalo con sudo."; exit 1
fi
if [[ -z "$BIND_HOST" ]]; then
  echo "Falta --bind-host con la IP de tu servidor en la red local."; usage; exit 1
fi

USER_HOME="$(getent passwd "$RUN_USER" | cut -d: -f6)"
[[ -z "$DATA_DIR" ]] && DATA_DIR="$USER_HOME/Servidor/NidoSync"
[[ -z "$STATE_DIR" ]] && STATE_DIR="$USER_HOME/.local/share/nidosync"
CONFIG_FILE="/etc/nidosync/config.yaml"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

echo "==> Se va a instalar NidoSync con esta configuracion:"
echo "      Usuario del servicio : $RUN_USER"
echo "      Escuchara en         : https://$BIND_HOST:$PORT  (solo red local)"
echo "      Carpeta destino      : $DATA_DIR"
echo "      Programa             : $INSTALL_DIR"
echo "      Configuracion        : $CONFIG_FILE"
read -r -p "¿Continuar? [s/N] " RESP
[[ "$RESP" =~ ^[sS]$ ]] || { echo "Cancelado."; exit 0; }

echo "==> Instalando dependencias del sistema (python3-venv)..."
apt-get update -y
apt-get install -y python3-venv python3-pip

echo "==> Creando entorno virtual en $INSTALL_DIR..."
mkdir -p "$INSTALL_DIR"
python3 -m venv "$INSTALL_DIR/venv"
"$INSTALL_DIR/venv/bin/pip" install --upgrade pip
"$INSTALL_DIR/venv/bin/pip" install "$SCRIPT_DIR"

echo "==> Inicializando configuracion y certificado..."
# /etc/nidosync debe pertenecer a RUN_USER: el comando `init` se ejecuta como ese
# usuario (sudo -u) y tiene que poder escribir config.yaml ahi. Si se crea como
# root (mkdir), init falla con "Permission denied" al guardar la configuracion.
install -d -o "$RUN_USER" -g "$RUN_USER" /etc/nidosync
install -d -o "$RUN_USER" -g "$RUN_USER" "$DATA_DIR" "$STATE_DIR"
sudo -u "$RUN_USER" "$INSTALL_DIR/venv/bin/nidosync-admin" init \
  --config "$CONFIG_FILE" \
  --bind-host "$BIND_HOST" \
  --port "$PORT" \
  --server-name "$SERVER_NAME" \
  --data-dir "$DATA_DIR" \
  --state-dir "$STATE_DIR"
chown "$RUN_USER":"$RUN_USER" "$CONFIG_FILE"
chmod 640 "$CONFIG_FILE"

echo "==> Instalando servicio systemd (prioridad baja)..."
cat > "/etc/systemd/system/${SERVICE_NAME}.service" <<EOF
[Unit]
Description=NidoSync - servidor de copias de la red local
After=network-online.target
Wants=network-online.target

[Service]
Type=simple
User=$RUN_USER
Group=$RUN_USER
ExecStart=$INSTALL_DIR/venv/bin/python -m nidosync_server --config $CONFIG_FILE
Restart=on-failure
RestartSec=5

# Prioridad baja: el servidor es modesto y no debe ahogarse.
Nice=10
CPUWeight=20
IOSchedulingClass=idle
IOWeight=20

# Endurecimiento basico.
NoNewPrivileges=true
PrivateTmp=true
ProtectSystem=full
ProtectControlGroups=true

[Install]
WantedBy=multi-user.target
EOF

systemctl daemon-reload
systemctl enable "${SERVICE_NAME}.service"
systemctl restart "${SERVICE_NAME}.service"

echo
echo "==> NidoSync instalado y en marcha."
echo "    Estado del servicio : systemctl status $SERVICE_NAME"
echo "    Ver registro        : journalctl -u $SERVICE_NAME -f"
echo
echo "    Para emparejar un equipo nuevo, ejecuta:"
echo "      sudo -u $RUN_USER $INSTALL_DIR/venv/bin/nidosync-admin pair --config $CONFIG_FILE"
echo
echo "    Para ver el estado de los equipos:"
echo "      sudo -u $RUN_USER $INSTALL_DIR/venv/bin/nidosync-admin status --config $CONFIG_FILE"
