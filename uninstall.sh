#!/usr/bin/env bash
# gemini-no-tun uninstaller
#
# Removes the LaunchAgent, the profile and (optionally) ProxyBridge.app.
set -euo pipefail

LABEL="com.user.proxybridge.gemini"
APP="/Applications/ProxyBridge.app"
CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/gemini-no-tun"
PROFILE="$CONFIG_DIR/gemini.pbprofile"
LOG="$HOME/Library/Logs/gemini-no-tun.log"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"

echo "==> Stopping the LaunchAgent..."
launchctl bootout "gui/$(id -u)/$LABEL" >/dev/null 2>&1 || true

echo "==> Removing the LaunchAgent..."
rm -f "$PLIST"

echo "==> Removing the profile and log..."
rm -f "$PROFILE" "$LOG"
rmdir "$CONFIG_DIR" 2>/dev/null || true

if [[ "${1:-}" == "--keep-app" ]]; then
  echo "==> Keeping $APP (--keep-app)"
else
  echo "==> Removing $APP..."
  pkill -f "$APP/Contents/MacOS/ProxyBridge" >/dev/null 2>&1 || true
  sleep 1
  rm -rf "$APP"
  echo "    Note: the system extension may stay registered until reboot."
  echo "    Remove it in System Settings > General > Login Items & Extensions"
  echo "    > Network Extensions, or reboot."
fi

cat <<'EOF'

Uninstalled. Gemini.app now uses the normal network path again.
EOF
