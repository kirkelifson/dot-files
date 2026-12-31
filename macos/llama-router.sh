#!/bin/bash
# llama-router.sh — llama.cpp model router LaunchAgent for macOS.
#
# macOS counterpart of the Arch kit's llama-router.service: llama-server in
# ROUTER mode (no -m) on port 8080 — one OpenAI-compatible endpoint that
# spawns/unloads per-model child servers on demand from the preset at
# ~/.config/llama.cpp/models.ini (one model resident at a time, so agents can
# mix models without exhausting unified memory). The preset and GGUFs are
# host-local: curate them with `llama pull` (bin/arch/llama-pull), then
# re-run this script. Daily ops go through `llama` (bin/llama): status, test,
# ask, restart, log, register.
#
# Native HTTPS on the LAN (0.0.0.0), mirroring the Arch unit: certs are pushed
# by the OPNsense DNS-01 pipeline into ~/.config/llama-tls/$TLS_NAME/ (register
# with TLS_NAME=llama-prometheus.marg.town TLS_SFTP_PORT=8631
# TLS_CERT_DIR=~/.config/llama-tls bin/arch/opnsense-cert-register). The
# tls-watch agent restarts the router when pushed cert material changes —
# the macOS equivalent of llama-tls-reload.path.
#
# Usage:
#   macos/llama-router.sh            install/refresh the LaunchAgents + start
#   macos/llama-router.sh no-agent   run the server in the foreground (agent)
#   macos/llama-router.sh stop       unload the LaunchAgents
set -euo pipefail

PLIST_LABEL="dev.marg.llama-router"
WATCH_LABEL="dev.marg.llama-tls-watch"
PLIST_DIR="$HOME/Library/LaunchAgents"
PRESET="$HOME/.config/llama.cpp/models.ini"
PORT="8080"
TLS_NAME="${LLAMA_TLS_NAME:-llama-prometheus.marg.town}"
TLS_DIR="$HOME/.config/llama-tls/$TLS_NAME"

server_path() {
  if command -v llama-server > /dev/null 2>&1; then
    command -v llama-server
  elif [ -x /opt/homebrew/bin/llama-server ]; then
    echo /opt/homebrew/bin/llama-server
  else
    return 1
  fi
}

if [ "${1:-}" = "stop" ]; then
  launchctl bootout "gui/$(id -u)/$PLIST_LABEL" 2> /dev/null || true
  launchctl bootout "gui/$(id -u)/$WATCH_LABEL" 2> /dev/null || true
  rm -f "$PLIST_DIR/$PLIST_LABEL.plist" "$PLIST_DIR/$WATCH_LABEL.plist"
  echo "llama-router LaunchAgents removed."
  exit 0
fi

if [ "${1:-}" = "tls-watch" ]; then
  # Exit quietly when the host has no registered cert yet.
  [ -d "$TLS_DIR" ] || exit 0
  last=$(stat -f %m "$TLS_DIR" "$TLS_DIR"/* 2>/dev/null | sort -n | tail -1)
  while :; do
    sleep 60
    cur=$(stat -f %m "$TLS_DIR" "$TLS_DIR"/* 2>/dev/null | sort -n | tail -1)
    if [ -n "$cur" ] && [ "$cur" != "$last" ]; then
      last=$cur
      launchctl kickstart -k "gui/$(id -u)/$PLIST_LABEL" 2> /dev/null || true
    fi
  done
fi

if [ "${1:-}" = "no-agent" ]; then
  SERVER="$(server_path)" || {
    echo "llama-server not found — brew install llama.cpp" >&2
    exit 1
  }
  # Small fit margin: macOS wired-limits a process to ~75% of unified memory
  # (~24GB on 32GB) and the preset models are 15-20GB — a bigger margin would
  # make them unfittable.
  TLS_FLAGS=()
  if [ -f "$TLS_DIR/fullchain.pem" ] && [ -f "$TLS_DIR/key.pem" ]; then
    TLS_FLAGS=(--ssl-cert-file "$TLS_DIR/fullchain.pem" --ssl-key-file "$TLS_DIR/key.pem")
  else
    echo "[!] no TLS cert at $TLS_DIR — serving plain HTTP" >&2
  fi
  exec "$SERVER" \
    --models-preset "$PRESET" \
    --models-max 1 \
    --models-memory-margin 3072 \
    --fit-target 2048 \
    --host 0.0.0.0 \
    --port "$PORT" \
    "${TLS_FLAGS[@]}"
fi

# --- installer (no arguments) ---
if [ "$(uname)" != "Darwin" ]; then
  echo "llama-router.sh is macOS-only (Arch uses llama-router.service)." >&2
  exit 1
fi
if ! SERVER="$(server_path)"; then
  echo "[!] llama-server not found — run 'brew bundle' first; skipping." >&2
  exit 0
fi
if [ ! -f "$PRESET" ]; then
  echo "[!] no preset at $PRESET yet — pull models with 'llama pull'," >&2
  echo "    write models.ini, then re-run this script; skipping agent install." >&2
  exit 0
fi

mkdir -p "$PLIST_DIR"
SELF="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"
PLIST="$PLIST_DIR/$PLIST_LABEL.plist"
cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>$PLIST_LABEL</string>
    <key>ProgramArguments</key>
    <array>
        <string>/bin/bash</string>
        <string>$SELF</string>
        <string>no-agent</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <true/>
    <key>StandardOutPath</key>
    <string>$HOME/.local/state/llama-router.log</string>
    <key>StandardErrorPath</key>
    <string>$HOME/.local/state/llama-router.log</string>
</dict>
</plist>
EOF
if [ -d "$TLS_DIR" ]; then
  WLIST="$PLIST_DIR/$WATCH_LABEL.plist"
  cat > "$WLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>$WATCH_LABEL</string>
    <key>ProgramArguments</key>
    <array>
        <string>/bin/bash</string>
        <string>$SELF</string>
        <string>tls-watch</string>
    </array>
    <key>RunAtLoad</key>
    <true/>
    <key>KeepAlive</key>
    <true/>
    <key>StandardOutPath</key>
    <string>$HOME/.local/state/llama-router.log</string>
    <key>StandardErrorPath</key>
    <string>$HOME/.local/state/llama-router.log</string>
</dict>
</plist>
EOF
fi
mkdir -p "$HOME/.local/state"
# bootout first so a re-run picks up plist edits (KeepAlive restarts it).
launchctl bootout "gui/$(id -u)/$PLIST_LABEL" 2> /dev/null || true
launchctl bootout "gui/$(id -u)/$WATCH_LABEL" 2> /dev/null || true
launchctl bootstrap "gui/$(id -u)" "$PLIST"
if [ -d "$TLS_DIR" ]; then
  launchctl bootstrap "gui/$(id -u)" "$WLIST"
  echo "[+] llama-router LaunchAgent installed — endpoint: https://$TLS_NAME:$PORT/v1"
  echo "    (tls-watch agent installed: auto-restarts on pushed cert renewals)"
else
  echo "[+] llama-router LaunchAgent installed — endpoint: http://$(hostname -s):$PORT/v1"
  echo "    (no TLS cert at $TLS_DIR — register with bin/arch/opnsense-cert-register)"
fi
echo "    (preset: $PRESET)"
