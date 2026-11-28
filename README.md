# gemini-no-tun

[![shellcheck](https://github.com/bass-baritone/gemini-no-tun/actions/workflows/shellcheck.yml/badge.svg)](https://github.com/bass-baritone/gemini-no-tun/actions/workflows/shellcheck.yml)
[![Latest release](https://img.shields.io/github/v/release/bass-baritone/gemini-no-tun)](https://github.com/bass-baritone/gemini-no-tun/releases)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

[English](README.md) | [中文](README_ZH.md)

Route **only** the Gemini desktop app (`/Applications/Gemini.app`) through your local
HTTP/SOCKS5 proxy — **without** enabling TUN / global VPN mode.

macOS apps built on `Network.framework` (Gemini is one of them) ignore the system
proxy settings and connect directly to Google IPs, which then fail or hang. The usual
workarounds are a full TUN mode or a browser. This project does neither: it intercepts
the traffic of a single application and sends it to the proxy you already run
(Clash, Surge, sing-box, mihomo, ...).

Everything else on your Mac keeps its normal route.

## How it works

It wraps [ProxyBridge](https://github.com/InterceptSuite/ProxyBridge) (MIT licensed),
which installs a macOS **Network Extension** and redirects the TCP/UDP traffic of the
processes you list to a proxy — no TUN interface, no default-route hijacking.

`install.sh`:

1. checks that your proxy is reachable, then reuses it for downloads,
2. installs the official ProxyBridge `.pkg` (downloaded, `--pkg /path/to.pkg`,
   `--pkg https://…`, or skipped if a new-enough copy already exists; the package
   and app signatures are verified before anything is copied),
3. writes a profile that matches Gemini by its **bundle identifier**
   (`com.google.GeminiMacOS`) when the app is present — the fallback `*Gemini*`
   pattern would also catch unrelated apps like MacPaw's "Gemini 2" —
4. installs a `LaunchAgent` that runs the CLI directly (launchd owns the PID, so
   stop signals clear the extension rules; the log is capped at 10 MB), and
5. waits for you to approve the system extension once, retrying in the background
   until you do.

## Requirements

- macOS 13 (Ventura) or later
- A running local proxy, HTTP or SOCKS5 (default `socks5://127.0.0.1:7897`)
- A proxy exit in a region Gemini supports (US / JP / SG / TW …). Hong Kong exits are
  rejected by Google with `User location is not supported for the API use`.
- Admin rights once, to approve the system extension

Common client ports: Clash Verge Rev **7897**, ClashX / mihomo **7890**,
Surge **6152 (HTTP) / 6153 (SOCKS5)**, V2RayN **10808**. The `.pkg` installer probes
these for you with a real proxy handshake (not just an open TCP port).

## Install (recommended for non-technical users)

Download the `.pkg` from the
[Releases page](https://github.com/bass-baritone/gemini-no-tun/releases), double-click it
and follow the installer. The package:

- bundles the **official, Apple-notarized ProxyBridge build** (unmodified; version and
  upstream SHA256 are listed in every release's notes), so nothing else needs
  downloading,
- detects your local proxy port automatically (7897 / 7890 / 6152 / 6153 / 1080 …),
- installs the rule and the login agent,
- opens System Settings and reminds you to allow the network extension once.

The `.pkg` is **unsigned** (an Apple Developer ID certificate costs $99/year). On
macOS 15 (Sequoia) the old right-click → Open bypass is gone:

1. Double-click the `.pkg` and click **Done** when macOS refuses to open it.
2. Open **System Settings → Privacy & Security** and click **Open Anyway** near the
   bottom, then **Open**.

Terminal alternative: `xattr -d com.apple.quarantine gemini-no-tun-<version>.pkg`,
then double-click as usual. If you own a Developer ID, sign the package with
`productsign` and submit it via `xcrun notarytool` + `xcrun stapler staple` to remove
this step entirely.

### Script install

One command (downloads and installs the latest official ProxyBridge build):

```bash
curl -fsSL https://raw.githubusercontent.com/bass-baritone/gemini-no-tun/main/install.sh | bash
```

Security-minded users can pin the version instead of tracking `main`; set `REPO_REF`
so the fallback uninstaller fetch matches the same ref:

```bash
curl -fsSL https://raw.githubusercontent.com/bass-baritone/gemini-no-tun/v1.1.1/install.sh | REPO_REF=v1.1.1 bash
```

Or clone it to pass options:

```bash
git clone https://github.com/bass-baritone/gemini-no-tun.git
cd gemini-no-tun
./install.sh                      # socks5://127.0.0.1:7897
./install.sh --port 7890          # different port
./install.sh --type http --port 8080
./install.sh --pkg ~/Downloads/ProxyBridge.pkg   # offline / pinned version
./install.sh --no-dns             # something else on this Mac owns the DNS proxy
./install.sh --process 'com.google.GeminiMacOS'  # override the match rule
./install.sh --verbose 2          # log every connection (debugging)
./install.sh --yes                # never prompt for non-security questions
```

Environment variables work with the one-liner too, e.g.
`PROXY_PORT=7890 bash <(curl -fsSL <the-url>)`.

Notes:

- **Re-running the installer is the way to change settings.** Pass the new
  `--port` / `--type` / `--host` and it overwrites the profile and restarts the
  agent in place — no manual JSON editing, no reboot.
- If the proxy is unreachable and no terminal is attached (plain `curl | bash`),
  the installer **aborts**. Add `--yes` to continue anyway; interactive runs
  prompt through `/dev/tty`.
- With `--type http` the rule is TCP-only: HTTP proxies cannot forward UDP.
  Gemini falls back to TCP (QUIC/HTTP3 disabled) automatically.
- DNS proxying conflicts with anything else that owns the macOS DNS proxy
  (Surge enhanced mode, Proxifier, corporate VPNs). `--no-dns` disables it;
  per-process rules still work without DNS, but hostname-based rules would not.
- Signature failures (a corrupt or tampered download) are never bypassed by
  `--yes`; only the explicit `--allow-unsigned` flag overrides them.

During install macOS asks you to allow the network extension **once**:

> System Settings → General → Login Items & Extensions → Network Extensions → enable **ProxyBridge**

(or: System Settings → Privacy & Security → *Allow* the InterceptSuite system software).

Then open Gemini.app. The agent logs to `~/Library/Logs/gemini-no-tun.log`; once you
see `Redirecting traffic.` routing is on. The default log level 1 records errors only —
re-run the installer with `--verbose 2` if you want one line per connection:

```
[18:34:14] TCP Gemini -> 172.217.118.4:443 via SOCKS5 127.0.0.1:7897
[18:34:15] UDP Gemini -> 10.211.14.112:53 via SOCKS5
```

## Verify

```bash
# all Gemini connections should point at your proxy port, none should be stuck in SYN_SENT
lsof -nP -a -p "$(pgrep -f '/Applications/Gemini.app/Contents/MacOS/Gemini' | head -1)" -iTCP
```

## Manage

```bash
# stop (Gemini goes back to direct connections)
launchctl bootout gui/$(id -u)/com.user.proxybridge.gemini

# start again
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/com.user.proxybridge.gemini.plist
```

The LaunchAgent has `RunAtLoad = true` and restarts automatically after a crash
(restarts are throttled to one per 10 s), so approving the system extension late
still works without reinstalling. The approval survives reboots; only major macOS
upgrades may ask again.

## Uninstall

```bash
~/.config/gemini-no-tun/uninstall.sh         # installed by install.sh
./uninstall.sh                               # from a git clone
./uninstall.sh --keep-app                    # keeps ProxyBridge.app installed

# remote (no clone needed):
curl -fsSL https://raw.githubusercontent.com/bass-baritone/gemini-no-tun/main/uninstall.sh | bash
```

## Notes and limits

- **Do not open the ProxyBridge GUI while this setup is active.** The GUI and the CLI
  share the same system extension; the GUI takes it over with its own (empty) profile
  and your rules stop applying. If that happens, quit the GUI and re-run
  `launchctl bootstrap ...`.
- The agent runs ProxyBridge at verbosity 1 (errors only). The runner truncates the
  log automatically once it exceeds 10 MB; temporarily raising the level to 2 or 3
  shows every connection.
- Only traffic from the matched Gemini process/bundle is redirected. Nothing is routed
  globally.
- This is not affiliated with Google. "Gemini" is a trademark of Google LLC.

## Credits

- [ProxyBridge](https://github.com/InterceptSuite/ProxyBridge) — MIT, by InterceptSuite.
  Two distribution paths, both compliant:
  - **Script install** redistributes nothing: the installer downloads the current
    official macOS build at install time and verifies its signature before use.
  - **The `.pkg` release** embeds the official, Apple-notarized ProxyBridge package,
    unmodified; the bundled version and its upstream SHA256 are recorded in
    `THIRD_PARTY_LICENSES.txt` inside the package and in every release's notes.
- MIT License, see [LICENSE](LICENSE).
