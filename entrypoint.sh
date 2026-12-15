#!/usr/bin/env bash
set -euo pipefail

export DISPLAY="${DISPLAY:-:99}"
export HOME="/home/openbot"
export XDG_RUNTIME_DIR="/run/openbot"
export LANG="${LANG:-pt_BR.UTF-8}"
export LC_ALL="${LC_ALL:-pt_BR.UTF-8}"
NOVNC_PORT="${NOVNC_PORT:-6080}"

mkdir -p "$HOME/.openbot" "$XDG_RUNTIME_DIR"
rm -f "/tmp/.X${DISPLAY#:}-lock"

# 1. Tela virtual Xvfb
Xvfb "$DISPLAY" -screen 0 "${OPENBOT_SCREEN_SIZE:-1600x900x24}" -ac +extension GLX +render -noreset >/tmp/xvfb.log 2>&1 &
XVFB_PID=$!

for _ in $(seq 1 30); do
  [ -e "/tmp/.X11-unix/X${DISPLAY#:}" ] && break
  sleep 0.2
done

# 1.1 Sincroniza os buffers de área de transferência do X11 (CLIPBOARD e PRIMARY) em UTF-8
autocutsel -fork
autocutsel -selection PRIMARY -fork

# 2. Gerenciador de janelas leve para redimensionar e focar a janela do OpenBot
openbox >/tmp/openbox.log 2>&1 &
OB_PID=$!

# 3. Servidor VNC + ponte Web (noVNC) na porta 6080 com suporte a UTF-8/XKB
x11vnc -display "$DISPLAY" -forever -shared -nopw -xkb -rfbport 5900 -quiet >/tmp/x11vnc.log 2>&1 &
VNC_PID=$!

websockify --web=/usr/share/novnc/ "$NOVNC_PORT" localhost:5900 >/tmp/novnc.log 2>&1 &
WS_PID=$!

cleanup() {
  pkill -f autocutsel 2>/dev/null || true
  kill "$WS_PID" "$VNC_PID" "$OB_PID" "$XVFB_PID" 2>/dev/null || true
}
trap cleanup EXIT INT TERM

# 4. Executa a aplicação OpenBot com armazenamento básico no volume persistente
exec dbus-run-session -- /opt/openbot/squashfs-root/openbot \
  --no-sandbox \
  --disable-gpu \
  --disable-dev-shm-usage \
  --password-store=basic