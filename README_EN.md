<div align="center">

[简体中文](./README.md) | English

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="./docs/icon-dark.png">
  <source media="(prefers-color-scheme: light)" srcset="./docs/icon-light.png">
  <img alt="Gemini No TUN" src="./docs/icon-light.png" width="80" height="80">
</picture>

# Gemini No TUN

**Route only the Gemini desktop app through your local proxy — no TUN mode**

[![shellcheck](https://github.com/bass-baritone/gemini-no-tun/actions/workflows/shellcheck.yml/badge.svg)](https://github.com/bass-baritone/gemini-no-tun/actions/workflows/shellcheck.yml)
[![Latest release](https://img.shields.io/github/v/release/bass-baritone/gemini-no-tun)](https://github.com/bass-baritone/gemini-no-tun/releases)
![macOS 13+](https://img.shields.io/badge/macOS-13%2B-black)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

</div>

Route **only** the Gemini desktop app (`/Applications/Gemini.app`) through your local
HTTP/SOCKS5 proxy — **without** enabling TUN / global VPN mode.

macOS apps built on `Network.framework` (Gemini is one of them) ignore the system
proxy settings and connect directly to Google IPs, which then fail or hang. The usual
workarounds are a full TUN mode or a browser. This project does neither: it intercepts
the traffic of a single application and sends it to the proxy you already run
(Clash, Surge, sing-box, mihomo, ...). Everything else on your Mac keeps its normal
route.

## Install option 1: download the `.pkg` (recommended for non-technical users)

Download the `.pkg` from the
[Releases page](https://github.com/bass-baritone/gemini-no-tun/releases) and double-click
it. The package:

- bundles the **official, Apple-notarized ProxyBridge build** (unmodified; version and
  upstream SHA-256 are in each release's notes), so nothing else needs downloading,
- detects your local proxy port automatically via a **real proxy handshake**
  (7897 / 7890 / 6152 / 6153 / 1080 …), so an unrelated local service is never
  mistaken for a proxy,
- installs the rule and the login agent, then opens System Settings for the
  one-time step below.

> **First-launch steps on macOS 15 (Sequoia)** for an unsigned `.pkg` (once only):
>
> 1. Double-click the `.pkg` and click **Done** when macOS refuses to open it.
> 2. Open **System Settings → Privacy & Security** and click **Open Anyway** near
>    the bottom, then **Open**.
>
> Terminal alternative: `xattr -d com.apple.quarantine gemini-no-tun-<version>.pkg`,
> then double-click as usual.

> **One-time network-extension approval:**
>
> **System Settings → General → Login Items & Extensions → Network Extensions →
> enable ProxyBridge**
>
> Approving later still works — the agent retries in the background, no reinstall
> needed.

## Requirements and common proxy ports

- macOS 13 (Ventura) or later
- A running local proxy, HTTP or SOCKS5
- Admin rights once, to approve the network extension

| Proxy client | Default ports |
|---|---|
| Clash Verge Rev | `7897` |
| ClashX / mihomo | `7890` |
| Surge | `6152` (HTTP) / `6153` (SOCKS5) |
| V2RayN | `10808` |

> ⚠️ **Do not use a Hong Kong exit node**: Google rejects it with
> `User location is not supported for the API use`. Use US / JP / SG / TW or another
> supported region.

## Install option 2: the script (advanced users)

One command (downloads and verifies the latest official ProxyBridge build):

```bash
curl -fsSL https://raw.githubusercontent.com/bass-baritone/gemini-no-tun/main/install.sh | bash
```

Security-minded users can pin the release tag and set `REPO_REF` so the matching
uninstaller is fetched from the same ref:

```bash
curl -fsSL https://raw.githubusercontent.com/bass-baritone/gemini-no-tun/v1.3.1/install.sh | REPO_REF=v1.3.1 bash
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
./install.sh --verbose 2          # log every connection (debugging, levels 1-3)
./install.sh --yes                # skip non-security prompts
./install.sh --allow-unsigned     # the only override for a failed signature check
```

> 💡 **To change the proxy port or protocol, just re-run the installer with the new
> arguments** — it overwrites the profile and restarts the agent in place. No manual
> JSON editing, no reboot.

## Verify, manage and uninstall

Open Gemini.app, then confirm routing is on (`Redirecting traffic.` in the log):

```bash
tail -f ~/Library/Logs/gemini-no-tun.log

# all Gemini connections should point at your proxy port, none stuck in SYN_SENT
# (matches /Applications/Gemini.app and ~/Applications/Gemini.app)
lsof -nP -a -p "$(pgrep -f 'Gemini.app/Contents/MacOS/Gemini' | head -1)" -iTCP
```

```bash
# stop (Gemini goes back to direct connections)
launchctl bootout gui/$(id -u)/com.user.proxybridge.gemini

# start again
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/com.user.proxybridge.gemini.plist
```

Uninstall:

```bash
~/.config/gemini-no-tun/uninstall.sh         # installed by install.sh
./uninstall.sh                               # from a git clone
./uninstall.sh --keep-app                    # keeps ProxyBridge.app installed

# remote (no clone needed):
curl -fsSL https://raw.githubusercontent.com/bass-baritone/gemini-no-tun/main/uninstall.sh | bash
```

## FAQ

**I opened the ProxyBridge GUI and the rules stopped working. What now?**
The GUI and the CLI control the same system extension; the GUI takes it over with its
own (empty) profile. Quit the GUI (Cmd+Q), then reload the LaunchAgent — the job is
still loaded at that point, so a bare `bootstrap` fails with `Bootstrap failed: 5`;
`bootout` first:

```bash
launchctl bootout gui/$(id -u)/com.user.proxybridge.gemini 2>/dev/null
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/com.user.proxybridge.gemini.plist
```

**Every login shows "ProxyBridge wants to add network configuration", several times?**
The tunnel was starting before the network was usable. When that start fails,
ProxyBridge deletes its saved network configuration and creates a new one, and macOS
asks for permission every time it is recreated. Since 1.3.1 the background service
waits until the network actually works and the system extension is enabled before it
starts the tunnel, so a normal boot no longer prompts. The DNS proxy is also **off by
default** (`dnsEnabled: false`) now; use `--dns` only for hostname-based rules. Re-run
the installer once to upgrade an existing setup.

**macOS says "GeminiNoTun can run in the background" at login?**
That is the macOS 15 background-item notice for the login item, not an error. Click
Allow, or manage it in System Settings > General > Login Items & Extensions > Allow in
the Background. It appears once, after an install or when the helper script changes.

**Gemini stops working after I switch the proxy group to Hong Kong, even though the
"AI services" group points at the US?**
Some Gemini connections carry only an IP address, no hostname (especially when the
DNS proxy is off). Your proxy client cannot match `DOMAIN-SUFFIX,googleapis.com` and
falls through to the final `MATCH -> other traffic -> foreign traffic` group. If that
group is on Hong Kong, those connections break. Two fixes:

1. **Recommended: match by process.** Add
   `- PROCESS-NAME,Gemini,🤖AI服务` to the prepended rules in Clash Verge / Clash Neo so
   the whole Gemini process (including IP-only flows) always uses the AI group.
2. Or install with `--dns` so ProxyBridge hands hostnames to the proxy and domain rules
   match; this competes with Surge/Proxifier for the single DNS proxy slot and may
   bring the permission prompt back.

Note that **Hong Kong exits are not supported by Gemini at all** (Google does not offer
Gemini in Hong Kong), so an HK node fails even when the rule matches the AI group.

**How is UDP / QUIC handled with an HTTP proxy?**
HTTP proxies cannot forward UDP. With `--type http` the rule is TCP-only and Gemini
falls back to TCP automatically (QUIC/HTTP3 unavailable). Use a SOCKS5 port when you
need UDP forwarding.

**Why is the `.pkg` unsigned? How do I verify it? What if I have a Developer ID?**
A Developer ID costs USD 99/year, so the package is unsigned — follow the two
first-launch steps above. To verify: every release ships `SHA256SUMS.txt`
(`shasum -a 256 -c SHA256SUMS.txt`), build provenance via `gh attestation verify`,
and the bundled ProxyBridge version plus its upstream SHA-256 in the release notes
and in `THIRD_PARTY_LICENSES.txt` inside the package. With a Developer ID: sign with
`productsign`, submit via `xcrun notarytool submit`, then `xcrun stapler staple` to
remove the bypass steps entirely.

## How it works

It wraps [ProxyBridge](https://github.com/InterceptSuite/ProxyBridge) (MIT licensed),
which installs a macOS **Network Extension** (`NETransparentProxyProvider`) and
redirects only the traffic of processes matching your rules — no TUN interface, no
default-route hijacking. The rule matches Gemini by its **bundle identifier**
(`com.google.GeminiMacOS`), so unrelated apps like MacPaw's "Gemini 2" are not
affected; if Gemini.app is absent the fallback `*Gemini*` pattern applies, and
`--process` overrides both. The background agent is exec'd so launchd owns the PID:
stop signals clear the extension rules cleanly, crashes respawn automatically, and
the log is truncated above 10 MB.

## Credits

- Upstream: [ProxyBridge](https://github.com/InterceptSuite/ProxyBridge)
  ([MIT](https://github.com/InterceptSuite/ProxyBridge/blob/main/LICENSE), by
  InterceptSuite). Both distribution paths comply:
  - **Script install** redistributes nothing: the installer downloads the current
    official macOS build at install time and verifies its signature before use.
  - **The `.pkg` release** embeds the official, Apple-notarized ProxyBridge package,
    unmodified; the bundled version and its upstream SHA-256 are recorded in
    `THIRD_PARTY_LICENSES.txt` inside the package and in every release's notes.

- Project collaboration credits:
  - **Planner**: Gemini Neon
  - **Co-developer**: DeepSeek V4
  - **Implementer**: GLM

- Not affiliated with Google LLC. "Gemini" is a trademark of Google LLC.
- MIT License, see [LICENSE](LICENSE).
