#!/usr/bin/env bash
# Build a double-clickable macOS installer (.pkg) for gemini-no-tun.
#
# The package bundles:
#   - install.sh / uninstall.sh / README
#   - the official ProxyBridge.app package (MIT, attribution included)
#   - a postinstall script that auto-detects the local proxy port and
#     runs install.sh as the logged-in user
set -euo pipefail
export COPYFILE_DISABLE=1   # avoid ._ AppleDouble files in the payload

VERSION="${VERSION:-1.1.1}"
HERE="$(cd "$(dirname "$0")" && pwd)"
OUT="${OUT:-$HERE/dist/gemini-no-tun-$VERSION.pkg}"
DOWNLOADS_JSON="https://download.interceptsuite.com/proxybridge.json"
PINNED_PKG="https://github.com/InterceptSuite/ProxyBridge/releases/download/v4.1.3_Macos/ProxyBridge-v4.1.3-Universal-Installer.pkg"

WORK="$(mktemp -d "${TMPDIR:-/tmp}/gemini-no-tun-pkg.XXXXXX")"
trap 'rm -rf "$WORK"' EXIT
ROOT="$WORK/root"
SCRIPTS="$WORK/scripts"
RES="$WORK/resources"
BASE="/Library/Application Support/gemini-no-tun"
mkdir -p "$ROOT$BASE" "$SCRIPTS" "$RES" "$(dirname "$OUT")"

echo "==> Resolving the ProxyBridge macOS package..."
PKG_URL=""
if META="$(curl -fsSL -m 30 "$DOWNLOADS_JSON" 2>/dev/null)"; then
  BLOCK="$(printf '%s' "$META" | tr -d '\n' | sed -E 's/.*"macos"[[:space:]]*:[[:space:]]*\{([^}]*)\}.*/\1/')"
  PKG_URL="$(printf '%s' "$BLOCK" | grep -oE '"download"[[:space:]]*:[[:space:]]*"[^"]+"' | head -1 | sed -E 's/.*"([^"]+)"/\1/')"
fi
case "$PKG_URL" in https://*.pkg) ;; *) PKG_URL="$PINNED_PKG" ;; esac
PKG_NAME="$(basename "$PKG_URL")"
# The bundled upstream version, for release notes and THIRD_PARTY_LICENSES.txt.
PB_VERSION="$(printf '%s' "$PKG_URL" | sed -E 's/.*ProxyBridge-v([0-9.]+)-.*/\1/')"
case "$PB_VERSION" in
  *[0-9].[0-9]*) ;;
  *) PB_VERSION="unknown" ;;
esac

echo "==> Downloading $PKG_NAME"
curl -fL --retry 3 "$PKG_URL" -o "$ROOT$BASE/$PKG_NAME"
PB_SHA256="$(shasum -a 256 "$ROOT$BASE/$PKG_NAME" | awk '{print $1}')"

# Machine-readable provenance for the release notes / SHA256SUMS workflow.
cat > "$(dirname "$OUT")/PROXYBRIDGE_INFO.txt" <<EOF
bundled_proxybridge_version: $PB_VERSION
upstream_package_url: $PKG_URL
upstream_package_sha256: $PB_SHA256
gemini_no_tun_version: $VERSION
EOF

echo "==> Copying project files"
cp "$HERE/install.sh" "$HERE/uninstall.sh" "$HERE/README.md" "$HERE/LICENSE" "$ROOT$BASE/"
find "$ROOT" -name '._*' -delete 2>/dev/null || true
find "$ROOT" -exec xattr -c {} + 2>/dev/null || true

cat > "$ROOT$BASE/THIRD_PARTY_LICENSES.txt" <<EOF
This installer bundles ProxyBridge $PB_VERSION by InterceptSuite.
The bundled macOS package is the official, Apple-notarized build, unmodified:

  $PKG_URL
  SHA256: $PB_SHA256

Source:  https://github.com/InterceptSuite/ProxyBridge
License: MIT

Copyright (c) InterceptSuite

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
EOF

cat > "$RES/README.txt" <<EOF
gemini-no-tun $VERSION
=====================

让 Gemini 桌面版走你本机的代理，不开启 TUN / 全局 VPN。

安装后只有一步需要你手动完成（只需一次）：
  系统设置 → 通用 → 登录项与扩展 → 网络扩展 → 打开 ProxyBridge
安装完成后会自动弹出提示并打开该设置页。

然后打开 Gemini.app 即可正常使用。

说明：
  - 安装脚本会自动探测本机代理端口（7897 / 7890 / 6152 / 6153 / 1080 等）。
  - 如果探测不到，默认使用 socks5://127.0.0.1:7897。
  - 请在安装前先启动你的代理软件（Clash / Surge / mihomo 等）。
  - 不要打开 ProxyBridge 的图形界面，否则命令行规则会失效。
  - 卸载：运行 $BASE/uninstall.sh

日志：$BASE/install.log
项目：https://github.com/bass-baritone/gemini-no-tun
EOF
cp "$HERE/LICENSE" "$RES/LICENSE.txt"

# --- postinstall ------------------------------------------------------------
cat > "$SCRIPTS/postinstall" <<EOF
#!/bin/bash
set -u
BASE="$BASE"
LOG="\$BASE/install.log"
: > "\$LOG"
exec >> "\$LOG" 2>&1
echo "gemini-no-tun postinstall \$(date)"

CONSOLE_USER=\$(stat -f%Su /dev/console 2>/dev/null || true)
if [ -z "\$CONSOLE_USER" ] || [ "\$CONSOLE_USER" = "root" ] || [ "\$CONSOLE_USER" = "loginwindow" ]; then
  CONSOLE_USER=\$(dscl . -list /Users UniqueID 2>/dev/null | awk '\$2 >= 500 && \$2 < 100000 {print \$1}' | head -1)
fi
if [ -z "\$CONSOLE_USER" ]; then
  echo "No console user found."
  exit 0
fi
UID_NUM=\$(id -u "\$CONSOLE_USER")
echo "Installing for user: \$CONSOLE_USER (\$UID_NUM)"

# Detect a running proxy on common ports. A bare open TCP port is not enough:
# each candidate must pass a real proxy handshake (SOCKS5 or HTTP CONNECT), so
# unrelated services (say, a dev server on 8080) are skipped. Surge's 6152 is
# HTTP and 6153 is SOCKS5; the handshake decides the reported type.
PORT=""
TYPE=""
for p in 7897 7890 7891 6152 6153 1080 1087 8080 8888 2080 10808 10809; do
  lsof -nP -iTCP:\$p -sTCP:LISTEN >/dev/null 2>&1 || continue
  for scheme in socks5h http; do
    if curl -fsS -m 5 -x "\$scheme://127.0.0.1:\$p" -o /dev/null https://www.google.com/ 2>/dev/null; then
      PORT=\$p
      TYPE="\${scheme%h}"
      break 2
    fi
  done
done
if [ -z "\$PORT" ]; then PORT=7897; TYPE=socks5; fi
echo "Using proxy: \$TYPE://127.0.0.1:\$PORT"

BUNDLED_PKG=\$(find "\$BASE" -maxdepth 1 -name '*.pkg' -type f | head -1)
# This script runs as root: clear a root-owned app bundle (e.g. installed by
# the official .pkg) so the user-level installer can overwrite it without a
# sudo prompt it could never answer. install.sh reinstalls from the bundled
# package right away.
if [ -d /Applications/ProxyBridge.app ]; then
  rm -rf /Applications/ProxyBridge.app || true
fi
OK=0
if launchctl asuser "\$UID_NUM" sudo -H -u "\$CONSOLE_USER" "\$BASE/install.sh" \
    --port "\$PORT" --type "\$TYPE" --pkg "\$BUNDLED_PKG" --no-wait --yes; then
  OK=1
fi

if [ "\$OK" -eq 1 ]; then
  ANSWER=\$(launchctl asuser "\$UID_NUM" /usr/bin/osascript \\
    -e 'display dialog "安装完成！还需手动允许一次网络扩展（只需一次）：\n\n系统设置 → 通用 → 登录项与扩展 → 网络扩展 → 打开 ProxyBridge\n\n然后打开 Gemini.app 即可。" buttons {"稍后自己设置", "打开系统设置"} default button "打开系统设置"' \\
    -e 'button returned of result' 2>/dev/null || true)
  if [ "\$ANSWER" = "打开系统设置" ]; then
    launchctl asuser "\$UID_NUM" /usr/bin/open "x-apple.systempreferences:com.apple.LoginItems-Settings.extension" >/dev/null 2>&1 || true
  fi
else
  launchctl asuser "\$UID_NUM" /usr/bin/osascript \\
    -e 'display dialog "安装失败，请查看日志：\n/Library/Application Support/gemini-no-tun/install.log" buttons {"好"} default button "好"' >/dev/null 2>&1 || true
fi
EOF
chmod +x "$SCRIPTS/postinstall"
bash -n "$SCRIPTS/postinstall"   # fail the build on a syntax error here, not on the user's Mac

# --- build ------------------------------------------------------------------
echo "==> Building component package"
COMPONENT="$WORK/component.pkg"
/usr/bin/pkgbuild --root "$ROOT" \
  --identifier com.gemini-no-tun.pkg \
  --version "$VERSION" \
  --scripts "$SCRIPTS" \
  --install-location / \
  "$COMPONENT"

echo "==> Adding installer Read Me / License panes"
/usr/bin/productbuild --synthesize --package "$COMPONENT" "$WORK/dist.xml"
python3 - "$WORK/dist.xml" <<'PY'
import sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()
extra = ('  <title>gemini-no-tun</title>\n'
         '  <readme file="README.txt" mime-type="text/plain"/>\n'
         '  <license file="LICENSE.txt" mime-type="text/plain"/>\n')
if "<title>" not in s:
    start = s.index("<installer-gui-script")
    end = s.index(">", start) + 1
    s = s[:end] + "\n" + extra + s[end:]
open(p, "w", encoding="utf-8").write(s)
PY

/usr/bin/productbuild --distribution "$WORK/dist.xml" \
  --package-path "$WORK" --resources "$RES" "$OUT"

shasum -a 256 "$OUT" > "$OUT.sha256"
echo "==> Done"
echo "    $OUT"
cat "$OUT.sha256"
echo "==> Package contents"
/usr/sbin/pkgutil --payload-files "$OUT" | head -20
