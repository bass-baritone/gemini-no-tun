# gemini-no-tun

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

1. checks that your proxy is reachable,
2. downloads the official ProxyBridge `.pkg` from its GitHub releases (or uses
   `--pkg /path/to/ProxyBridge.pkg`),
3. writes a profile whose only rule matches `*Gemini*`,
4. installs a `LaunchAgent` so the rule is applied at login,
5. waits for you to approve the system extension once.

## Requirements

- macOS 13 (Ventura) or later
- A running local proxy, HTTP or SOCKS5 (default `socks5://127.0.0.1:7897`)
- A proxy exit in a region Gemini supports (US / JP / SG / TW …). Hong Kong exits are
  rejected by Google with `User location is not supported for the API use`.
- Admin rights once, to approve the system extension

## Install (recommended for non-technical users)

Download `gemini-no-tun-1.0.0.pkg` from the
[Releases page](https://github.com/bass-baritone/gemini-no-tun/releases), double-click it
and follow the installer. The package:

- bundles ProxyBridge.app, so nothing else needs downloading,
- detects your local proxy port automatically (7897 / 7890 / 1080 / 8080 …),
- installs the rule and the login agent,
- opens System Settings and reminds you to allow the network extension once.

The `.pkg` is **unsigned** (an Apple Developer ID certificate costs $99/year).
On a Mac downloaded from GitHub, right-click the `.pkg` → **Open** → **Open** to bypass
Gatekeeper. After that the installer runs normally. Once you have a Developer ID you
can run `codesign`/`notarize` on the pkg and skip this step.

The script below is equivalent and useful if you want to pass options.

### Script install

One command:

```bash
curl -fsSL https://raw.githubusercontent.com/bass-baritone/gemini-no-tun/main/install.sh | bash
```

Or clone it to pass options:

```bash
git clone https://github.com/bass-baritone/gemini-no-tun.git
cd gemini-no-tun
./install.sh                      # socks5://127.0.0.1:7897
./install.sh --port 7890          # different port
./install.sh --type http --port 8080
./install.sh --pkg ~/Downloads/ProxyBridge.pkg   # offline / pinned version
```

Environment variables work with the one-liner too, e.g.
`PROXY_PORT=7890 bash <(curl -fsSL <the-url>)`.

During install macOS asks you to allow the network extension **once**:

> System Settings → General → Login Items & Extensions → Network Extensions → enable **ProxyBridge**

(or: System Settings → Privacy & Security → *Allow* the InterceptSuite system software).

Then open Gemini.app. Watch it work:

```bash
tail -f ~/Library/Logs/gemini-no-tun.log
```

You should see lines like:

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

The LaunchAgent has `RunAtLoad = true`, so it starts automatically after you log in.
The system-extension approval survives reboots; only major macOS upgrades may ask again.

## Uninstall

```bash
./uninstall.sh              # removes the agent, profile, log and ProxyBridge.app
./uninstall.sh --keep-app   # keeps ProxyBridge.app installed
```

## Notes and limits

- **Do not open the ProxyBridge GUI while this setup is active.** The GUI and the CLI
  share the same system extension; the GUI takes it over with its own (empty) profile
  and your rules stop applying. If that happens, quit the GUI and re-run
  `launchctl bootstrap ...`.
- Changing your proxy port: edit `~/.config/gemini-no-tun/gemini.pbprofile`, then
  restart the LaunchAgent.
- DNS proxying may report `permission denied` on first run; the per-app rules still
  work because they match the process, not the hostname.
- Only traffic from processes matching `*Gemini*` is redirected. Nothing is routed
  globally.
- This is not affiliated with Google. "Gemini" is a trademark of Google LLC.

## Credits

- [ProxyBridge](https://github.com/InterceptSuite/ProxyBridge) — MIT, by InterceptSuite.
  This project does not redistribute its binaries; the installer downloads them from
  the official releases.
- MIT License, see [LICENSE](LICENSE).
