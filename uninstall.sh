#!/usr/bin/env bash
# gemini-no-tun uninstaller
#
# Removes the LaunchAgent, the profile and (optionally) ProxyBridge.app.
set -euo pipefail

LABEL="com.user.proxybridge.gemini"
APP="/Applications/ProxyBridge.app"
CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/gemini-no-tun"
LOG="$HOME/Library/Logs/gemini-no-tun.log"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"

# Bootout first: the CLI clears its extension rules on a clean SIGTERM. If it
# was killed instead, the rules stay active until the next ProxyBridge run.
echo "==> Stopping the LaunchAgent..."
launchctl bootout "gui/$(id -u)/$LABEL" >/dev/null 2>&1 || true
sleep 1
rm -f "$PLIST"

echo "==> Removing the profile and log..."
rm -f "$PROFILE" "$LOG"
rm -rf "$CONFIG_DIR"

if [[ "${1:-}" == "--keep-app" ]]; then
  echo "==> Keeping $APP (--keep-app)"
else
  echo "==> Removing $APP..."
  # Quit any running instance (GUI or CLI) before deleting the bundle.
  osascript -e 'quit app "ProxyBridge"' >/dev/null 2>&1 || true
  sleep 2
  pkill -f "$APP/Contents/MacOS/ProxyBridge" >/dev/null 2>&1 || true
  sleep 1
  # The official .pkg installs root-owned files: fall back to sudo.
  rm -rf "$APP" 2>/dev/null || sudo rm -rf "$APP"
  cat <<'EOF'

    Note: macOS keeps the ProxyBridge system extension registered until the
    app bundle is uninstalled the "proper" way or the extension is disabled.
    If "System Settings > General > Login Items & Extensions > Network
    Extensions" still lists ProxyBridge:
      - move /Applications/ProxyBridge.app to the Trash with Finder (if it
        somehow still exists), or
      - toggle ProxyBridge off in that settings pane, or
      - reboot; a leftover extension disappears after the reboot.
EOF
fi

cat <<'EOF'

Uninstalled. Gemini.app now uses the normal network path again.
EOF
