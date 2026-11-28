#!/usr/bin/env bash
# gemini-no-tun installer
#
# Routes only the Gemini desktop app through your local HTTP/SOCKS5 proxy,
# without enabling a global TUN/VPN mode.
#
# Based on ProxyBridge (MIT) by InterceptSuite:
#   https://github.com/InterceptSuite/ProxyBridge
set -euo pipefail

PROXY_HOST="${PROXY_HOST:-127.0.0.1}"
PROXY_PORT="${PROXY_PORT:-7897}"
PROXY_TYPE="${PROXY_TYPE:-socks5}"

LABEL="com.user.proxybridge.gemini"
APP="/Applications/ProxyBridge.app"
CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/gemini-no-tun"
PROFILE="$CONFIG_DIR/gemini.pbprofile"
LOG_DIR="$HOME/Library/Logs"
LOG="$LOG_DIR/gemini-no-tun.log"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
DOWNLOADS_JSON="https://download.interceptsuite.com/proxybridge.json"
# Fallback used when the metadata endpoint is unreachable.
PINNED_PKG="https://github.com/InterceptSuite/ProxyBridge/releases/download/v4.1.3_Macos/ProxyBridge-v4.1.3-Universal-Installer.pkg"
LOCAL_PKG=""
NO_WAIT="${NO_WAIT:-0}"

usage() {
  cat <<'EOF'
Usage: ./install.sh [options]

Options:
  --host HOST     Proxy host (default: 127.0.0.1)
  --port PORT     Proxy port (default: 7897)
  --type TYPE     Proxy type: socks5 or http (default: socks5)
  --pkg PATH      Use a local ProxyBridge .pkg instead of downloading
  --no-wait       Do not wait here for system-extension approval (used by the .pkg)
  -h, --help      Show this help

Environment variables PROXY_HOST, PROXY_PORT, PROXY_TYPE, NO_WAIT are also supported.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --host) PROXY_HOST="$2"; shift 2 ;;
    --port) PROXY_PORT="$2"; shift 2 ;;
    --type) PROXY_TYPE="$2"; shift 2 ;;
    --pkg)  LOCAL_PKG="$2"; shift 2 ;;
    --no-wait) NO_WAIT=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage; exit 2 ;;
  esac
done

case "$PROXY_TYPE" in
  socks5|http) ;;
  *) echo "Error: --type must be socks5 or http" >&2; exit 2 ;;
esac

if [[ "$(uname -s)" != "Darwin" ]]; then
  echo "Error: this installer is for macOS only." >&2
  exit 1
fi

OS_MAJOR="$(sw_vers -productVersion | cut -d. -f1)"
if [[ "${OS_MAJOR:-0}" -lt 13 ]]; then
  echo "Error: macOS 13 (Ventura) or later is required." >&2
  exit 1
fi

echo "==> Target proxy: $PROXY_TYPE://$PROXY_HOST:$PROXY_PORT"

# --- 1. Check that the proxy is reachable -----------------------------------
if [[ "$PROXY_TYPE" == "socks5" ]]; then
  TEST_PROXY="socks5h://$PROXY_HOST:$PROXY_PORT"
else
  TEST_PROXY="http://$PROXY_HOST:$PROXY_PORT"
fi

echo "==> Testing proxy connectivity..."
if ! curl -sS -m 15 -x "$TEST_PROXY" -o /dev/null https://www.google.com/; then
  echo
  echo "Warning: could not reach https://www.google.com/ through $TEST_PROXY"
  echo "Make sure your proxy client (Clash, Surge, etc.) is running and the port is correct."
  if [[ -t 0 ]]; then
    read -r -p "Continue anyway? [y/N] " answer
    [[ "$answer" =~ ^[Yy]$ ]] || exit 1
  else
    echo "Non-interactive mode: continuing anyway."
  fi
fi

# --- 2. Install ProxyBridge.app --------------------------------------------
install_app() {
  local pkg="$1"
  local tmp
  tmp="$(mktemp -d)"
  trap 'rm -rf "$tmp"' EXIT

  if ! pkgutil --expand-full "$pkg" "$tmp/expanded" >/dev/null 2>&1; then
    echo "==> Could not extract the package; using the macOS installer (admin password required)."
    sudo installer -pkg "$pkg" -target /
    return
  fi

  local src
  src="$(find "$tmp/expanded" -name 'ProxyBridge.app' -type d 2>/dev/null | head -1)"
  if [[ -z "$src" ]]; then
    echo "==> Could not find ProxyBridge.app in the package; using the macOS installer."
    sudo installer -pkg "$pkg" -target /
    return
  fi

  rm -rf "$APP"
  if ! cp -R "$src" /Applications/ 2>/dev/null; then
    echo "==> Copying to /Applications needs administrator rights."
    sudo cp -R "$src" /Applications/
  fi
  xattr -dr com.apple.quarantine "$APP" 2>/dev/null || true
  rm -rf "$tmp"
  trap - EXIT
}

if [[ -d "$APP" ]]; then
  echo "==> ProxyBridge.app is already installed."
else
  if [[ -z "$LOCAL_PKG" ]]; then
    # The upstream has separate releases per OS (e.g. "latest" may be Linux),
    # so use the first-party download metadata rather than /releases/latest.
    echo "==> Looking up the latest ProxyBridge macOS build..."
    LOCAL_PKG=""
    if META="$(curl -fsSL -m 30 "$DOWNLOADS_JSON" 2>/dev/null)"; then
      MACOS_BLOCK="$(printf '%s' "$META" | tr -d '\n' \
        | sed -E 's/.*"macos"[[:space:]]*:[[:space:]]*\{([^}]*)\}.*/\1/')"
      LOCAL_PKG="$(printf '%s' "$MACOS_BLOCK" \
        | grep -oE '"download"[[:space:]]*:[[:space:]]*"[^"]+"' \
        | head -1 \
        | sed -E 's/.*"([^"]+)"/\1/')"
    fi
    case "$LOCAL_PKG" in
      https://*.pkg) ;;
      *) echo "==> Metadata unavailable; using pinned build $PINNED_PKG"
         LOCAL_PKG="$PINNED_PKG" ;;
    esac
  fi

  echo "==> Downloading ProxyBridge from: $LOCAL_PKG"
  TMP_PKG="$(mktemp -t proxybridge).pkg"
  trap 'rm -f "$TMP_PKG"' EXIT
  curl -fL "$LOCAL_PKG" -o "$TMP_PKG"
  install_app "$TMP_PKG"
  rm -f "$TMP_PKG"
  trap - EXIT
fi

# --- 3. Write the per-app profile ------------------------------------------
echo "==> Writing profile: $PROFILE"
mkdir -p "$CONFIG_DIR" "$LOG_DIR"
cat > "$PROFILE" <<EOF
{
  "name": "Gemini",
  "trafficLoggingEnabled": true,
  "closeToMenuBar": true,
  "runAtStartup": false,
  "dnsEnabled": true,
  "proxyConfigs": [
    {
      "id": "local",
      "name": "Local proxy",
      "type": "$PROXY_TYPE",
      "host": "$PROXY_HOST",
      "port": $PROXY_PORT,
      "sendDomain": true
    }
  ],
  "proxyRules": [
    {
      "name": "Gemini",
      "processNames": "*Gemini*",
      "targetHosts": "*",
      "targetPorts": "*",
      "protocol": "BOTH",
      "action": "local",
      "enabled": true
    }
  ]
}
EOF

# --- 4. Install the LaunchAgent -------------------------------------------
# The wrapper retries until the macOS network extension has been approved,
# so approving it minutes (or days) later still works without a reinstall.
RUNNER="$CONFIG_DIR/run.sh"
echo "==> Writing runner: $RUNNER"
mkdir -p "$HOME/Library/LaunchAgents"
cat > "$RUNNER" <<EOF
#!/bin/sh
BIN="$APP/Contents/MacOS/ProxyBridge"
PROFILE="$PROFILE"
LOG="$LOG"
CONF="$CONFIG_DIR"
HINT="\$CONF/settings-opened"
while :; do
  # The GUI owns the same extension. Do not fight it.
  if pgrep -fl 'ProxyBridge.app/Contents/MacOS/ProxyBridge' | grep -v -- '--profile' | grep -q .; then
    echo "[\$(date)] ProxyBridge GUI is running; CLI stopped." >> "\$LOG"
    exit 0
  fi
  cat "\$PROFILE" | "\$BIN" --profile - --verbose 2 >> "\$LOG" 2>&1
  [ -f "\$CONF/stop" ] && exit 0
  if grep -q 'waiting for your approval' "\$LOG" 2>/dev/null && [ ! -f "\$HINT" ]; then
    touch "\$HINT"
    open 'x-apple.systempreferences:com.apple.LoginItems-Settings.extension' >/dev/null 2>&1 || true
  fi
  echo "[\$(date)] ProxyBridge exited; retrying in 15s. Approve the extension in System Settings." >> "\$LOG"
  sleep 15
done
EOF
chmod +x "$RUNNER"
rm -f "$CONFIG_DIR/stop" "$CONFIG_DIR/settings-opened"

cat > "$PLIST" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>Label</key>
  <string>$LABEL</string>
  <key>ProgramArguments</key>
  <array>
    <string>$RUNNER</string>
  </array>
  <key>RunAtLoad</key>
  <true/>
  <key>KeepAlive</key>
  <false/>
  <key>StandardOutPath</key>
  <string>$LOG</string>
  <key>StandardErrorPath</key>
  <string>$LOG</string>
</dict>
</plist>
EOF

# The GUI app and the CLI share the same system extension: stop the GUI first.
if pgrep -f "/Applications/ProxyBridge.app/Contents/MacOS/ProxyBridge" >/dev/null 2>&1; then
  echo "==> Quitting the ProxyBridge GUI (the CLI needs the extension)..."
  osascript -e 'quit app "ProxyBridge"' >/dev/null 2>&1 || true
  sleep 2
  pkill -f '/Applications/ProxyBridge.app/Contents/MacOS/ProxyBridge' >/dev/null 2>&1 || true
fi

echo "==> Starting ProxyBridge..."
: > "$LOG"
launchctl bootout "gui/$(id -u)/$LABEL" >/dev/null 2>&1 || true
launchctl bootstrap "gui/$(id -u)" "$PLIST"

# --- 5. Wait for the system extension -------------------------------------
if [[ "$NO_WAIT" == "1" ]]; then
  cat <<EOF

Installed. One manual step remains (once only):
  System Settings > General > Login Items & Extensions > Network Extensions
  > enable ProxyBridge
The installer will guide you through it. Gemini.app will work right after that.
EOF
  exit 0
fi

HINTED=0
for _ in $(seq 1 60); do
  if grep -q "Redirecting traffic" "$LOG" 2>/dev/null; then
    break
  fi
  if [[ "$HINTED" -eq 0 ]] && grep -q "waiting for your approval" "$LOG" 2>/dev/null; then
    HINTED=1
    echo
    echo "=============================================================="
    echo " ACTION REQUIRED (once): allow the ProxyBridge system extension"
    echo "=============================================================="
    echo " System Settings > General > Login Items & Extensions"
    echo "   > Network Extensions > enable ProxyBridge"
    echo " (or Privacy & Security > Allow InterceptSuite system software)"
    echo
    open "x-apple.systempreferences:com.apple.LoginItems-Settings.extension" >/dev/null 2>&1 || true
    echo "Waiting for approval..."
    echo
  fi
  sleep 5
done

if ! grep -q "Redirecting traffic" "$LOG" 2>/dev/null; then
  echo
  echo "Timed out waiting for the system extension." >&2
  echo "Approve it in System Settings, then run:" >&2
  echo "  launchctl bootstrap gui/$(id -u) \"$PLIST\"" >&2
  exit 1
fi

cat <<EOF

Done. Only Gemini.app traffic is routed through $PROXY_TYPE://$PROXY_HOST:$PROXY_PORT.

Open Gemini.app and watch the connections:
  tail -f "$LOG"

Uninstall:
  ./uninstall.sh

Note: do not open the ProxyBridge GUI app while this setup is active. The GUI
takes over the same system extension and stops the command-line rules.
EOF
