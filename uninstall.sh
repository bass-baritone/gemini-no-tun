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

usage() {
  cat <<'EOF'
Usage: ./uninstall.sh [options]

Options:
  --keep-app      Keep ProxyBridge.app installed (only remove the agent,
                  profile and log)
  -h, --help      Show this help
EOF
}

KEEP_APP=0
while [[ $# -gt 0 ]]; do
  case "$1" in
    --keep-app) KEEP_APP=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage >&2; exit 2 ;;
  esac
done

# Bootout first: the CLI clears its extension rules on a clean SIGTERM. If it
# was killed instead, the rules stay active until the next ProxyBridge run.
echo "==> Stopping the LaunchAgent..."
launchctl bootout "gui/$(id -u)/$LABEL" >/dev/null 2>&1 || true
sleep 1
rm -f "$PLIST"

echo "==> Removing the profile and log..."
rm -f "$PROFILE" "$LOG"
rm -rf "$CONFIG_DIR"

if [[ "$KEEP_APP" == "1" ]]; then
  echo "==> Keeping $APP (--keep-app)"
else
  echo "==> Removing $APP..."
  # Quit a running instance (GUI or CLI) before deleting the bundle. Only call
  # osascript when something is actually running: it would otherwise launch
  # the app and may trigger a macOS automation-permission prompt.
  if pgrep -f "$APP/Contents/MacOS/ProxyBridge" >/dev/null 2>&1; then
    osascript -e 'quit app "ProxyBridge"' >/dev/null 2>&1 || true
    sleep 2
    pkill -f "$APP/Contents/MacOS/ProxyBridge" >/dev/null 2>&1 || true
    sleep 1
  fi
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
