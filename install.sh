#!/usr/bin/env bash
# gemini-no-tun installer
#
# Routes only the Gemini desktop app through your local HTTP/SOCKS5 proxy,
# without enabling a global TUN/VPN mode.
#
# Based on ProxyBridge (MIT) by InterceptSuite:
#   https://github.com/InterceptSuite/ProxyBridge
set -euo pipefail

[[ -n "${HOME:-}" ]] || { echo "Error: HOME must be set" >&2; exit 1; }

PROXY_HOST="${PROXY_HOST:-127.0.0.1}"
PROXY_PORT="${PROXY_PORT:-7897}"
PROXY_TYPE="${PROXY_TYPE:-socks5}"
ASSUME_YES="${YES:-0}"
NO_WAIT="${NO_WAIT:-0}"
NO_DNS="${NO_DNS:-1}"   # 1 = DNS proxy off (default)
ALLOW_UNSIGNED=0          # --allow-unsigned: the only way past signature checks
PROCESS_MATCH=""          # --process override; empty = auto-detect
LOCAL_PKG=""              # --pkg value: a local file path or an https URL
VERBOSE=1                 # CLI verbosity for the background agent (1-3)

LABEL="com.user.proxybridge.gemini"
APP="/Applications/ProxyBridge.app"
APP_BIN="$APP/Contents/MacOS/ProxyBridge"
CONFIG_DIR="${XDG_CONFIG_HOME:-$HOME/.config}/gemini-no-tun"
PROFILE="$CONFIG_DIR/gemini.pbprofile"
LOG_DIR="$HOME/Library/Logs"
LOG="$LOG_DIR/gemini-no-tun.log"
LOG_MAX_BYTES=$((10 * 1024 * 1024))
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"
DOWNLOADS_JSON="https://download.interceptsuite.com/proxybridge.json"
# Fallback used when the metadata endpoint is unreachable.
PINNED_PKG_URL="https://github.com/InterceptSuite/ProxyBridge/releases/download/v4.1.3_Macos/ProxyBridge-v4.1.3-Universal-Installer.pkg"
# CLI --profile support landed in 4.1.0; refuse to drive older builds.
MIN_PB_VERSION="4.1.0"

# Git ref used to fetch the matching uninstaller when the installer itself is
# piped in. Defaults to main; pin it when running from a release tag, e.g.
#   curl -fsSL .../v1.1.1/install.sh | REPO_REF=v1.1.1 bash
REPO_REF="${REPO_REF:-main}"
REPO_RAW_URL="https://raw.githubusercontent.com/bass-baritone/gemini-no-tun/$REPO_REF"

# Single temp area + one cleanup trap for the whole script. (Nested per-function
# EXIT traps overwrite each other, so every temp path lives under WORK_DIR.)
WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/gemini-no-tun.XXXXXX")"
cleanup() { rm -rf "$WORK_DIR"; }
trap cleanup EXIT

die() { echo "Error: $*" >&2; exit 1; }

# Read yes/no from the terminal, never from piped stdin. Under `curl | bash`
# stdin is the script itself; `read -p` there would swallow the next script line.
confirm() {
  local prompt="$1" answer=""
  [[ "$ASSUME_YES" == "1" ]] && return 0
  if [[ -r /dev/tty ]]; then
    read -r -p "$prompt [y/N] " answer < /dev/tty || return 1
  else
    echo "No terminal available. Re-run with --yes to continue anyway." >&2
    return 1
  fi
  [[ "$answer" =~ ^[Yy]$ ]]
}

usage() {
  cat <<'EOF'
Usage: ./install.sh [options]

Options:
  --host HOST     Proxy host (default: 127.0.0.1)
  --port PORT     Proxy port (default: 7897)
  --type TYPE     Proxy type: socks5 or http (default: socks5)
  --pkg PATH      ProxyBridge .pkg to install: a local file or an https URL
                  (default: download the latest official macOS build)
  --process NAME  Override the rule's process/bundle match
                  (default: exact Gemini match, or *Gemini* if Gemini.app is absent)
  --no-dns        Keep ProxyBridge's DNS proxy off (the default). This is what
                  avoids the repeated "wants to add network configuration" prompt.
  --dns           Enable ProxyBridge's DNS proxy. Only needed when your proxy
                  client must match host-name rules; it competes for macOS's
                  single DNS-proxy slot (Surge enhanced mode, Proxifier, VPNs).
  --verbose N     CLI log level 1-3 (default 1). Use 2 while debugging to log
                  every connection. Level 0 is silent and not allowed: the
                  installer watches the log for progress.
  --no-wait       Do not wait here for system-extension approval (used by the .pkg)
  -y, --yes       Assume yes for non-security prompts (also: YES=1)
  --allow-unsigned
                  Override a FAILED signature check. --yes never does this.
  -h, --help      Show this help

Environment variables PROXY_HOST, PROXY_PORT, PROXY_TYPE, NO_WAIT, NO_DNS, YES,
REPO_REF are also supported.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --host)
      [[ $# -ge 2 ]] || die "--host requires a value"
      PROXY_HOST="$2"; shift 2 ;;
    --port)
      [[ $# -ge 2 ]] || die "--port requires a value"
      PROXY_PORT="$2"; shift 2 ;;
    --type)
      [[ $# -ge 2 ]] || die "--type requires a value"
      PROXY_TYPE="$2"; shift 2 ;;
    --pkg)
      [[ $# -ge 2 ]] || die "--pkg requires a value"
      LOCAL_PKG="$2"; shift 2 ;;
    --process)
      [[ $# -ge 2 ]] || die "--process requires a value"
      PROCESS_MATCH="$2"; shift 2 ;;
    --no-dns) NO_DNS=1; shift ;;
    --dns) NO_DNS=0; shift ;;
    --verbose)
      [[ $# -ge 2 ]] || die "--verbose requires a value"
      [[ "$2" =~ ^[1-3]$ ]] || die "--verbose must be 1-3 (0 is silent and would stall the installer)"
      VERBOSE="$2"; shift 2 ;;
    --no-wait) NO_WAIT=1; shift ;;
    --allow-unsigned) ALLOW_UNSIGNED=1; shift ;;
    -y|--yes) ASSUME_YES=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "Unknown option: $1" >&2; usage; exit 2 ;;
  esac
done

case "$PROXY_TYPE" in
  socks5|http) ;;
  *) die "--type must be socks5 or http" ;;
esac
# Only hostname/IPv4/IPv6 characters: anything else (quotes, braces, spaces)
# would corrupt the generated JSON profile.
[[ "$PROXY_HOST" =~ ^[A-Za-z0-9._:-]+$ ]] || die "invalid --host '$PROXY_HOST'"
[[ "$PROXY_PORT" =~ ^[0-9]+$ ]] && [[ "$PROXY_PORT" -ge 1 ]] && [[ "$PROXY_PORT" -le 65535 ]] \
  || die "--port must be a number between 1 and 65535"

# Validate --pkg before anything else: a typo must fail immediately, not
# after a successful proxy test. An explicit --pkg always installs (overwrite),
# even when a new-enough ProxyBridge.app already exists.
if [[ -n "$LOCAL_PKG" ]]; then
  case "$LOCAL_PKG" in
    https://*) ;;
    http://*) die "refusing to download over plaintext http; use an https:// URL" ;;
    *) [[ -f "$LOCAL_PKG" ]] || die "--pkg '$LOCAL_PKG' is not a file or https URL" ;;
  esac
fi

# The rule matches process names and bundle ids. Quotes, backslashes and
# control characters would corrupt the generated JSON profile.
PROCESS_RE='^[A-Za-z0-9 @._*?;-]*$'
[[ "$PROCESS_MATCH" =~ $PROCESS_RE ]] \
  || die "invalid --process '$PROCESS_MATCH': letters, digits, space and . _ - @ * ? ; only"

if [[ "$(uname -s)" != "Darwin" ]]; then
  die "this installer is for macOS only."
fi

OS_MAJOR="$(sw_vers -productVersion | cut -d. -f1)"
[[ "${OS_MAJOR:-0}" -ge 13 ]] || die "macOS 13 (Ventura) or later is required."

echo "==> Target proxy: $PROXY_TYPE://$PROXY_HOST:$PROXY_PORT"

# --- 1. Check that the proxy is reachable -----------------------------------
if [[ "$PROXY_TYPE" == "socks5" ]]; then
  TEST_PROXY="socks5h://$PROXY_HOST:$PROXY_PORT"
else
  TEST_PROXY="http://$PROXY_HOST:$PROXY_PORT"
fi

PROXY_OK=0
echo "==> Testing proxy connectivity..."
if curl -sS -m 15 -x "$TEST_PROXY" -o /dev/null https://www.google.com/; then
  PROXY_OK=1
else
  echo
  echo "Warning: could not reach https://www.google.com/ through $TEST_PROXY"
  echo "Make sure your proxy client (Clash, Surge, etc.) is running and the port is correct."
  if confirm "Continue anyway?"; then
    echo "Continuing without a verified proxy."
  else
    exit 1
  fi
fi

# Downloads go through the verified proxy too: the target audience runs without
# TUN and often without terminal proxy env vars, so direct GitHub access fails.
# Both helpers try the verified proxy first (only when PROXY_OK is literally 1)
# and fall back to a direct connection.
download() {  # download URL OUTPUT
  local url="$1" out="$2"
  if [[ "$PROXY_OK" == "1" ]]; then
    if curl -fL --retry 3 -m 600 -x "$TEST_PROXY" -o "$out" "$url"; then return 0; fi
    echo "==> Download via the proxy failed; retrying without it..."
  fi
  curl -fL --retry 3 -m 600 -o "$out" "$url"
}

fetch_text() {  # fetch_text URL → stdout
  local url="$1"
  if [[ "$PROXY_OK" == "1" ]]; then
    if curl -fsSL -m 60 -x "$TEST_PROXY" "$url"; then return 0; fi
  fi
  curl -fsSL -m 60 "$url"
}

# --- 2. Decide what should match Gemini -------------------------------------
# Rules match the bundle identifier or the process name. Prefer the exact
# bundle id ("com.google.GeminiMacOS"): the loose default "*Gemini*" also
# catches unrelated apps such as MacPaw's "Gemini 2" duplicate finder.
GEMINI_APP_PLIST() {
  /usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$1/Contents/Info.plist" 2>/dev/null || true
}
GEMINI_APP_NAME() {
  /usr/libexec/PlistBuddy -c 'Print :CFBundleName' "$1/Contents/Info.plist" 2>/dev/null || true
}
resolve_match() {
  local dir
  if [[ -n "$PROCESS_MATCH" ]]; then return; fi
  for dir in "/Applications/Gemini.app" "$HOME/Applications/Gemini.app"; do
    if [[ -d "$dir" ]]; then
      PROCESS_MATCH="$(GEMINI_APP_PLIST "$dir")"
      [[ -n "$PROCESS_MATCH" ]] && return
      PROCESS_MATCH="$(GEMINI_APP_NAME "$dir")"
      [[ -n "$PROCESS_MATCH" ]] && return
    fi
  done
  PROCESS_MATCH="*Gemini*"
}
resolve_match
echo "==> Matching processes: $PROCESS_MATCH"

# HTTP CONNECT proxies cannot carry UDP, so the rule must be TCP-only for them.
if [[ "$PROXY_TYPE" == "http" ]]; then
  RULE_PROTOCOL="TCP"
  echo "==> Note: HTTP proxies cannot forward UDP; the rule is TCP-only. QUIC/HTTP3 from"
  echo "    Gemini will fall back to TCP automatically."
else
  RULE_PROTOCOL="BOTH"
fi

# --- 3. Install ProxyBridge.app ---------------------------------------------
app_version() {
  /usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist" 2>/dev/null || true
}

version_ge() {  # version_ge A B  → true when A >= B (dotted numeric)
  local a b i
  IFS=. read -r -a a <<< "$1"
  IFS=. read -r -a b <<< "$2"
  for i in 0 1 2; do
    a[i]=${a[i]:-0}; b[i]=${b[i]:-0}
    [[ "${a[i]}" =~ ^[0-9]+$ ]] && [[ "${b[i]}" =~ ^[0-9]+$ ]] || return 1
    # 10# forces base 10: bare (( 08 > 7 )) would abort on octal parsing.
    (( 10#${a[i]} > 10#${b[i]} )) && return 0
    (( 10#${a[i]} < 10#${b[i]} )) && return 1
  done
  return 0
}

# Security checks are never skipped by --yes: an unsigned or tampered package
# only passes when --allow-unsigned is given explicitly.
verify_pkg() {  # verify_pkg FILE — hard signal for a broken download
  local pkg="$1"
  echo "==> Verifying package signature..."
  if pkgutil --check-signature "$pkg" >/dev/null 2>&1; then
    pkgutil --check-signature "$pkg" | sed -n '2,3p' | sed 's/^/    /'
    return 0
  fi
  echo "    The package is not signed/notarized. Official ProxyBridge builds are;"
  echo "    this one may be corrupt or tampered with."
  if [[ "$ALLOW_UNSIGNED" == "1" ]]; then
    echo "    Continuing (--allow-unsigned)."
    return 0
  fi
  echo "    Refusing to install. Pass --allow-unsigned to override."
  return 1
}

install_app() {  # install_app PKG_FILE
  local pkg="$1" src expand="$WORK_DIR/expanded"
  verify_pkg "$pkg" || die "package signature check failed."

  if ! pkgutil --expand-full "$pkg" "$expand" >/dev/null 2>&1; then
    echo "==> Could not extract the package; using the macOS installer (admin password required)."
    sudo installer -pkg "$pkg" -target /
    return
  fi

  src="$(find "$expand" -name 'ProxyBridge.app' -type d 2>/dev/null | head -1)"
  if [[ -z "$src" ]]; then
    echo "==> Could not find ProxyBridge.app in the package; using the macOS installer."
    sudo installer -pkg "$pkg" -target /
    return
  fi

  echo "==> Verifying the app's code signature..."
  if ! codesign --verify --deep --strict "$src" >/dev/null 2>&1; then
    if [[ "$ALLOW_UNSIGNED" == "1" ]]; then
      echo "    Signature verification failed; continuing (--allow-unsigned)."
    else
      die "the app failed signature verification. Pass --allow-unsigned to override."
    fi
  fi

  # An existing app installed by the official .pkg is root-owned; a plain user
  # rm would abort under set -e before any sudo fallback. Clear the way first,
  # then ditto (better than cp -R for symlinks, resource forks, signatures).
  if [[ -d "$APP" ]]; then
    rm -rf "$APP" 2>/dev/null || sudo rm -rf "$APP"
  fi
  if ! ditto "$src" "$APP" 2>/dev/null; then
    echo "==> Copying to /Applications needs administrator rights."
    sudo ditto "$src" "$APP"
  fi
  # A sudo ditto may leave quarantine attributes a plain user cannot clear.
  xattr -dr com.apple.quarantine "$APP" 2>/dev/null \
    || sudo xattr -dr com.apple.quarantine "$APP" 2>/dev/null || true
  echo "==> Installed $APP ($(app_version))"
}

pb_version_ok() {  # true when an installed app is new enough to drive
  local v
  v="$(app_version)"
  [[ -n "$v" ]] || return 1
  [[ "$v" =~ ^[0-9]+(\.[0-9]+)*$ ]] || return 1   # unparseable → treat as too old
  version_ge "$v" "$MIN_PB_VERSION"
}

# An explicit --pkg means "install exactly this build": overwrite whatever is
# there. Otherwise only install when the app is missing or too old to drive.
if [[ -n "$LOCAL_PKG" ]]; then
  needs_install=1
elif [[ -d "$APP" ]] && pb_version_ok; then
  echo "==> ProxyBridge.app $(app_version) is already installed."
  needs_install=0
else
  if [[ -d "$APP" ]]; then
    echo "==> ProxyBridge.app $(app_version) is older than $MIN_PB_VERSION or has an unreadable version."
  fi
  needs_install=1
fi

if [[ "$needs_install" == "1" ]]; then
  PKG_FILE=""
  if [[ -n "$LOCAL_PKG" ]]; then
    case "$LOCAL_PKG" in
      https://*)
        PKG_FILE="$WORK_DIR/proxybridge.pkg"
        echo "==> Downloading ProxyBridge from: $LOCAL_PKG"
        download "$LOCAL_PKG" "$PKG_FILE"
        ;;
      *)
        PKG_FILE="$LOCAL_PKG"
        ;;
    esac
  else
    # Upstream ships per-OS releases (GitHub /releases/latest may point at a
    # Linux build) and the anonymous API is rate-limited, so resolve the macOS
    # package from the first-party metadata instead.
    echo "==> Looking up the latest ProxyBridge macOS build..."
    PKG_URL=""
    if META="$(fetch_text "$DOWNLOADS_JSON" 2>/dev/null)" && [[ -n "$META" ]]; then
      MACOS_BLOCK="$(printf '%s' "$META" | tr -d '\n' \
        | sed -E 's/.*"macos"[[:space:]]*:[[:space:]]*\{([^}]*)\}.*/\1/')"
      PKG_URL="$(printf '%s' "$MACOS_BLOCK" \
        | grep -oE '"download"[[:space:]]*:[[:space:]]*"[^"]+"' \
        | head -1 \
        | sed -E 's/.*"([^"]+)"/\1/')"
    fi
    case "$PKG_URL" in
      https://*.pkg) ;;
      *) echo "==> Metadata unavailable; using pinned build $PINNED_PKG_URL"
         PKG_URL="$PINNED_PKG_URL" ;;
    esac
    PKG_FILE="$WORK_DIR/proxybridge.pkg"
    echo "==> Downloading ProxyBridge from: $PKG_URL"
    download "$PKG_URL" "$PKG_FILE"
  fi
  install_app "$PKG_FILE"
fi

# --- 4. Write the per-app profile -------------------------------------------
echo "==> Writing profile: $PROFILE"
mkdir -p "$CONFIG_DIR" "$LOG_DIR"
DNS_FLAG="true"; [[ "$NO_DNS" == "1" ]] && DNS_FLAG="false"
# sendDomain needs the DNS map to resolve an IP back to a host name.
SEND_DOMAIN="true"; [[ "$NO_DNS" == "1" ]] && SEND_DOMAIN="false"
cat > "$PROFILE" <<EOF
{
  "name": "Gemini",
  "trafficLoggingEnabled": true,
  "closeToMenuBar": true,
  "runAtStartup": false,
  "dnsEnabled": $DNS_FLAG,
  "proxyConfigs": [
    {
      "id": "local",
      "name": "Local proxy",
      "type": "$PROXY_TYPE",
      "host": "$PROXY_HOST",
      "port": $PROXY_PORT,
      "sendDomain": $SEND_DOMAIN
    }
  ],
  "proxyRules": [
    {
      "name": "Gemini",
      "processNames": "$PROCESS_MATCH",
      "targetHosts": "*",
      "targetPorts": "*",
      "protocol": "$RULE_PROTOCOL",
      "action": "local",
      "enabled": true
    }
  ]
}
EOF

# --- 5. Install the LaunchAgent ---------------------------------------------
# The agent runs ProxyBridge directly (exec): launchd owns the real PID, so
# SIGTERM reaches ProxyBridge and it clears the extension rules on stop. When
# the extension is not approved yet, ProxyBridge exits non-zero and launchd
# respawns the runner (throttled to one start per 10s) until approval happens —
# approving minutes or days later still works without a reinstall.
RUNNER="$CONFIG_DIR/GeminiNoTun"
echo "==> Writing runner: $RUNNER"
mkdir -p "$HOME/Library/LaunchAgents"
# Write to a temporary file first: macOS 15 shows a "can run in the background"
# notification whenever a login item's contents change, so an identical reinstall
# must not touch the file.
cat > "$RUNNER.new" <<EOF
#!/bin/sh
# Managed by gemini-no-tun. Do not edit; reinstall to change it.
BIN="$APP_BIN"
PROFILE="$PROFILE"
LOG="$LOG"
CONF="$CONFIG_DIR"
HINT="\$CONF/settings-opened"

# The GUI owns the same extension. Do not fight it (exit 0 = no respawn).
if pgrep -fl 'ProxyBridge.app/Contents/MacOS/ProxyBridge' | grep -v -- '--profile' | grep -q .; then
  echo "[\$(date)] ProxyBridge GUI is running; CLI stopped." >> "\$LOG"
  exit 0
fi

# Keep the log bounded; verbosity 2 writes one line per connection.
if [ -f "\$LOG" ] && [ "\$(stat -f%z "\$LOG" 2>/dev/null || echo 0)" -gt $LOG_MAX_BYTES ]; then
  : > "\$LOG"
fi

# Login starts us long before the network can carry traffic. A tunnel started
# too early fails with "the device is not connected to the network", and
# ProxyBridge then throws its saved configuration away and creates a new one -
# which is exactly what makes macOS show "ProxyBridge wants to add proxy
# configuration" on every boot. So wait until traffic really flows.
network_ready() {
  route -n get default >/dev/null 2>&1 || return 1
  # Reachability on an address that is routed everywhere (no packet is sent):
  # catches Wi-Fi that is associated but has no usable path yet.
  scutil -r 223.5.5.5 2>/dev/null | grep -q Reachable || return 1
  # The default interface must own an IPv4 address; at login it often does not.
  iface=\$(route -n get default 2>/dev/null | awk '/interface:/{print \$2}')
  [ -n "\$iface" ] && /usr/sbin/ipconfig getifaddr "\$iface" >/dev/null 2>&1
}

if ! network_ready; then
  echo "[\$(date)] waiting for the network before starting the tunnel" >> "\$LOG"
  waited=0
  while ! network_ready; do
    sleep 3
    waited=\$((waited+3))
    if [ \$((waited % 60)) -eq 0 ]; then
      echo "[\$(date)] still waiting for the network (\${waited}s)" >> "\$LOG"
    fi
  done
  echo "[\$(date)] network is ready" >> "\$LOG"
  sleep 5
fi

# Creating the configuration before the extension is enabled would trigger the
# permission prompt for nothing; wait for it instead of asking the user.
extension_enabled() {
  systemextensionsctl list 2>/dev/null | grep 'com.interceptsuite.ProxyBridge.extension' | grep -q 'activated enabled'
}
i=0
while [ \$i -lt 100 ]; do
  extension_enabled && break
  i=\$((i+1)); sleep 3
done
if ! extension_enabled; then
  echo "[\$(date)] the ProxyBridge network extension is not enabled yet; not starting, so macOS does not ask for permission." >> "\$LOG"
  exit 1
fi

if grep -q 'waiting for your approval' "\$LOG" 2>/dev/null && [ ! -f "\$HINT" ]; then
  touch "\$HINT"
  open 'x-apple.systempreferences:com.apple.LoginItems-Settings.extension' >/dev/null 2>&1 || true
fi

[ -f "\$CONF/stop" ] && exit 0

exec "\$BIN" --profile - --verbose $VERBOSE < "\$PROFILE"
EOF
if [ -f "$RUNNER" ] && cmp -s "$RUNNER.new" "$RUNNER"; then
  rm -f "$RUNNER.new"
else
  chmod +x "$RUNNER.new"
  mv -f "$RUNNER.new" "$RUNNER"
fi
rm -f "$CONFIG_DIR/run.sh"   # pre-1.3.1 name
rm -f "$CONFIG_DIR/stop" "$CONFIG_DIR/settings-opened"

cat > "$PLIST.new" <<EOF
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
  <dict>
    <key>SuccessfulExit</key>
    <false/>
  </dict>
  <key>ThrottleInterval</key>
  <integer>30</integer>
  <key>StandardOutPath</key>
  <string>$LOG</string>
  <key>StandardErrorPath</key>
  <string>$LOG</string>
</dict>
</plist>
EOF

if [ -f "$PLIST" ] && cmp -s "$PLIST.new" "$PLIST"; then
  rm -f "$PLIST.new"
else
  mv -f "$PLIST.new" "$PLIST"
fi

# The GUI app and the CLI share the same system extension: only one can run.
# Stop our own agent first so its ProxyBridge (now a child of launchd) is gone
# before we look at what else is holding the extension.
echo "==> Stopping the previous LaunchAgent (if any)..."
launchctl bootout "gui/$(id -u)/$LABEL" >/dev/null 2>&1 || true
sleep 1
if pgrep -f "$APP_BIN" >/dev/null 2>&1; then
  echo "==> Quitting the ProxyBridge GUI (the CLI needs the extension)..."
  osascript -e 'quit app "ProxyBridge"' >/dev/null 2>&1 || true
  sleep 2
  pkill -f "$APP_BIN" >/dev/null 2>&1 || true
fi

echo "==> Starting ProxyBridge..."
: > "$LOG"
launchctl bootstrap "gui/$(id -u)" "$PLIST"

# --- 6. Keep an uninstaller next to the config -------------------------------
# Saved before waiting for (or skipping) the extension approval, so .pkg
# installs (--no-wait) and wait-timeout exits still leave a local uninstaller.
UNINSTALL_SRC=""
self="${BASH_SOURCE[0]:-$0}"
# Only trust a sibling uninstaller when the installer itself comes from a real
# local file. Under `curl | bash` $self can be the literal string "bash", whose
# dirname is "." — copying "./uninstall.sh" from the user's cwd would grab an
# unrelated file (or /dev/fd/* which is the piped script, not a directory).
if [[ -f "$self" && "$self" != /dev/fd/* && "$self" != /dev/stdin ]]; then
  script_dir="$(cd "$(dirname "$self")" 2>/dev/null && pwd)" || script_dir=""
  if [[ -n "$script_dir" && -f "$script_dir/uninstall.sh" ]]; then
    UNINSTALL_SRC="$script_dir/uninstall.sh"
  fi
fi
if [[ -z "$UNINSTALL_SRC" ]]; then
  # Piped install (curl | bash): fetch the matching uninstaller, locked to
  # the same REPO_REF this installer came from.
  UNINSTALL_SRC="$WORK_DIR/uninstall.sh"
  if fetch_text "$REPO_RAW_URL/uninstall.sh" > "$UNINSTALL_SRC" && [[ -s "$UNINSTALL_SRC" ]]; then
    chmod +x "$UNINSTALL_SRC"
  else
    UNINSTALL_SRC=""
  fi
fi
if [[ -n "$UNINSTALL_SRC" ]]; then
  cp "$UNINSTALL_SRC" "$CONFIG_DIR/uninstall.sh" && chmod +x "$CONFIG_DIR/uninstall.sh"
  UNINSTALL_CMD="$CONFIG_DIR/uninstall.sh"
else
  UNINSTALL_CMD="curl -fsSL $REPO_RAW_URL/uninstall.sh | bash"
fi

# --- 7. Wait for the system extension ---------------------------------------
if [[ "$NO_WAIT" == "1" ]]; then
  cat <<EOF

Installed. One manual step remains (once only):
  System Settings > General > Login Items & Extensions > Network Extensions
  > enable ProxyBridge
The agent retries in the background, so approving it later still works.
Gemini.app will work right after that.

Uninstall:
  $UNINSTALL_CMD
EOF
  exit 0
fi

agent_running() {
  launchctl print "gui/$(id -u)/$LABEL" 2>/dev/null | grep -q 'state = running'
}

HINTED=0
DEAD=0
for _ in $(seq 1 60); do
  # Success requires the routing line in THIS run's log (the log is truncated
  # at each install) AND a live agent. The extension alone stays "enabled"
  # from a previous install, so it proves nothing about the new agent.
  if grep -q "Redirecting traffic" "$LOG" 2>/dev/null && agent_running; then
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
    echo " 系统设置 → 通用 → 登录项与扩展 → 网络扩展 → 开启 ProxyBridge"
    echo " (or Privacy & Security > Allow InterceptSuite system software)"
    echo
    open "x-apple.systempreferences:com.apple.LoginItems-Settings.extension" >/dev/null 2>&1 || true
    echo "Waiting for approval..."
    echo
  fi
  # Fail fast when the agent cannot even run (bad profile, missing binary...)
  # instead of waiting out the full five minutes. While the log shows the
  # approval wait, ProxyBridge is legitimately between launchd respawns: do
  # not count that as dead.
  if grep -q "waiting for your approval" "$LOG" 2>/dev/null; then
    :
  elif agent_running; then
    DEAD=0
  elif tail -5 "$LOG" 2>/dev/null | grep -q 'CLI stopped'; then
    echo
    die "the ProxyBridge GUI app is running; the CLI cannot take the extension.
Quit the GUI (Cmd+Q) and re-run this installer."
  else
    DEAD=$((DEAD + 1))
    if [[ "$DEAD" -ge 4 ]]; then
      echo
      echo "The LaunchAgent is not running. Last log lines:" >&2
      tail -20 "$LOG" >&2 2>/dev/null || true
      die "see the log above; fix the problem and run:
  launchctl bootout gui/$(id -u)/$LABEL 2>/dev/null
  launchctl bootstrap gui/$(id -u) \"$PLIST\""
    fi
  fi
  sleep 5
done

if ! grep -q "Redirecting traffic" "$LOG" 2>/dev/null || ! agent_running; then
  echo
  echo "Timed out waiting for the system extension." >&2
  echo "Approve it in System Settings, then run:" >&2
  echo "  launchctl bootout gui/$(id -u)/$LABEL 2>/dev/null" >&2
  echo "  launchctl bootstrap gui/$(id -u) \"$PLIST\"" >&2
  exit 1
fi

cat <<EOF

Done. Only "$PROCESS_MATCH" traffic is routed through $PROXY_TYPE://$PROXY_HOST:$PROXY_PORT.

Open Gemini.app and watch the connections:
  tail -f "$LOG"

Uninstall:
  $UNINSTALL_CMD

Note: do not open the ProxyBridge GUI app while this setup is active. The GUI
takes over the same system extension and stops the command-line rules.
EOF
