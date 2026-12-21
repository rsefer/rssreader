#!/usr/bin/env bash
# Manage the Tailscale relay that lets `make install-iphone` reach an iPhone on
# another network. See "Away from home: install over Tailscale" in docs/installing.md.

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
RELAY_DIR="$SCRIPT_DIR/tailnet"
CONFIG_DIR="${IPHONE_TAILNET_DIR:-$HOME/.config/iphone-tailnet}"
CONF="${IPHONE_TAILNET_CONF:-$CONFIG_DIR/device.env}"
LOG="$CONFIG_DIR/relay.log"
LABEL="local.iphone-tailnet"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
DOMAIN="gui/$(id -u)"

usage() {
  cat <<EOF
Usage: $(basename "$0") <command>

  capture <phone>  With the phone on this Mac's LAN, record its pairing details.
                   <phone> is its Tailscale name or IPv4 (see 'tailscale status').
                   Set INSTANCE=<name> if more than one device is advertising.
  setup            Install the LaunchAgent (does not start it).
  start            Start (or restart) the relay.
  stop             Stop the relay.
  status           Show relay, Tailscale, and device reachability.
EOF
}

require_config() {
  [[ -f "$CONF" ]] || { echo "No $CONF. Run '$(basename "$0") capture <phone>' with the phone on this LAN first." >&2; exit 1; }
}

# Run a command for a few seconds and print what it wrote.
sample() {
  local seconds="$1" out pid
  shift
  out="$(mktemp)"
  "$@" >"$out" 2>&1 &
  pid=$!
  sleep "$seconds"
  kill "$pid" 2>/dev/null || true
  wait "$pid" 2>/dev/null || true
  cat "$out"
  rm -f "$out"
}

capture() {
  local phone="${1:-}" phone_ip instance browse lookup port txt
  [[ -n "$phone" ]] || { usage >&2; exit 1; }
  command -v tailscale >/dev/null || { echo "tailscale CLI not found." >&2; exit 1; }
  phone_ip="$(tailscale ip -4 "$phone" 2>/dev/null | head -n1)"
  [[ "$phone_ip" =~ ^[0-9.]+$ ]] || { echo "Could not resolve '$phone' on the tailnet." >&2; exit 1; }

  instance="${INSTANCE:-}"
  if [[ -z "$instance" ]]; then
    echo "Browsing for paired devices on this LAN..."
    browse="$(sample 6 dns-sd -B _remotepairing._tcp local.)"
    instance="$(awk '$2 == "Add" && /_remotepairing\._tcp\./ { sub(/.*_remotepairing\._tcp\. +/, ""); print }' <<<"$browse" | sort -u)"
    case "$(grep -c . <<<"$instance" || true)" in
      1) ;;
      0) echo "No _remotepairing._tcp service found. Is the phone awake, on this Wi-Fi, and paired in Xcode with 'Connect via network'?" >&2; exit 1 ;;
      *) echo "Several devices found; rerun with INSTANCE=<one of these>:" >&2; echo "$instance" >&2; exit 1 ;;
    esac
  fi

  lookup="$(sample 5 dns-sd -L "$instance" _remotepairing._tcp local.)"
  port="$(sed -n 's/.*can be reached at .*:\([0-9][0-9]*\) (interface.*/\1/p' <<<"$lookup" | head -n1)"
  txt="$(grep '^ ' <<<"$lookup" | tr -s ' ' | sed 's/^ //; s/ $//' | tr '\n' ' ' | sed 's/ $//')"
  [[ -n "$port" && "$txt" == *authTag=* ]] || { echo "Could not read the pairing record for '$instance'." >&2; exit 1; }

  mkdir -p "$CONFIG_DIR"
  chmod 700 "$CONFIG_DIR"
  (
    umask 077
    cat >"$CONF" <<EOF
# Written by scripts/tailnet.sh capture. PAIR_TXT holds the phone's authTag: keep this file private.
PHONE_IP=$phone_ip
SPOOF_HOSTNAME=iphone-tailnet.local
INSTANCE="$instance"
PAIR_PORT=$port
PAIR_TXT="$txt"
# Roughly where the phone's tunnel ports are; the relay learns the rest.
TUNNEL_PORT_GUESS=64000
EOF
  )
  chmod 600 "$CONF"
  echo "Saved $CONF (phone $phone_ip, pairing port $port)."
}

setup() {
  require_config
  mkdir -p "$CONFIG_DIR" "$HOME/Library/LaunchAgents"
  chmod +x "$RELAY_DIR/relay.sh" "$RELAY_DIR/tunnel_relay.py"
  cat >"$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key>
  <array><string>/bin/bash</string><string>$RELAY_DIR/relay.sh</string></array>
  <key>EnvironmentVariables</key>
  <dict>
    <key>IPHONE_TAILNET_CONF</key><string>$CONF</string>
  </dict>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>ThrottleInterval</key><integer>30</integer>
  <key>StandardOutPath</key><string>$LOG</string>
  <key>StandardErrorPath</key><string>$LOG</string>
</dict>
</plist>
EOF
  echo "Installed $PLIST. Run 'make tailnet-start' to start the relay."
}

stop() {
  launchctl bootout "$DOMAIN/$LABEL" 2>/dev/null || true
}

start() {
  [[ -f "$PLIST" ]] || { echo "Run '$(basename "$0") setup' first." >&2; exit 1; }
  stop
  launchctl bootstrap "$DOMAIN" "$PLIST"
  echo "Relay started. Logs: $LOG"
}

status() {
  local device_id phone_ip="" pair_port=""
  source "$SCRIPT_DIR/load_env.sh"
  load_device_env "$SCRIPT_DIR/../.env"
  device_id="$DEVICE_ID"
  echo "== Relay"
  launchctl print "$DOMAIN/$LABEL" 2>/dev/null | grep -E '^\s*state' || echo "not loaded"
  [[ -f "$LOG" ]] && tail -n 5 "$LOG"
  if [[ -f "$CONF" ]]; then
    phone_ip="$(sed -n 's/^PHONE_IP=//p' "$CONF" | head -n1)"
    echo "== Tailscale"
    tailscale ping -c 1 --timeout 5s "$phone_ip" 2>&1 | grep -v '^Warning' | head -n 3 || true
    pair_port="$(sed -n 's/^PAIR_PORT=//p' "$CONF" | head -n1)"
    if nc -z -G 5 "$phone_ip" "$pair_port" 2>/dev/null; then
      echo "pairing port $pair_port: open"
    else
      echo "pairing port $pair_port: CLOSED (the phone must be on Wi-Fi, not cellular only; open the Tailscale app on it)"
    fi
  fi
  echo "== Device"
  if [[ -n "$device_id" ]]; then
    xcrun devicectl list devices 2>/dev/null | grep -E "^Name|$device_id" || echo "$device_id not listed"
  else
    echo "DEVICE_ID not set"
  fi
}

case "${1:-}" in
  capture) shift; capture "$@" ;;
  setup) setup ;;
  start) start ;;
  stop) stop ;;
  status) status ;;
  *) usage; exit 1 ;;
esac
