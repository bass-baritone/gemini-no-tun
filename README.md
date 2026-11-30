<div align="center">

简体中文 · [English](./README_EN.md)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="./docs/icon-dark.png">
  <source media="(prefers-color-scheme: light)" srcset="./docs/icon-light.png">
  <img alt="Gemini No TUN" src="./docs/icon-light.png" width="80" height="80">
</picture>

# Gemini No TUN

**无需 TUN 模式，仅让 macOS 版 Gemini 桌面端走本地代理**

[![shellcheck](https://github.com/bass-baritone/gemini-no-tun/actions/workflows/shellcheck.yml/badge.svg)](https://github.com/bass-baritone/gemini-no-tun/actions/workflows/shellcheck.yml)
[![Latest release](https://img.shields.io/github/v/release/bass-baritone/gemini-no-tun)](https://github.com/bass-baritone/gemini-no-tun/releases)
![macOS 13+](https://img.shields.io/badge/macOS-13%2B-black)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

[下载安装包](#安装方式一直接下载-pkg-安装包推荐非技术用户) · [一键脚本](#安装方式二命令行脚本进阶用户) · [常见代理端口](#使用前提与常见代理端口速查表) · [常见问题](#常见问题faq) · [卸载方法](#验证生效日常管理与彻底卸载) · [English](./README_EN.md)

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="./docs/preview-dark.png">
  <source media="(prefers-color-scheme: light)" srcset="./docs/preview-light.png">
  <img alt="Gemini No TUN 流量分流架构图" src="./docs/preview-light.png" width="100%">
</picture>

</div>

## 解决什么问题

macOS 原生 Gemini 应用基于 `Network.framework`，**不读系统代理设置**，会直连 Google 的 IP，结果就是不开 TUN 一直转圈。开全局 TUN 又会影响国内软件、公司内网和续航。这个工具通过一个网络扩展只拦截 Gemini 这一个进程的流量，转发到你本机已在运行的代理（Clash、Surge、mihomo、sing-box 等），其他软件完全不受影响。

## 安装方式一：直接下载 `.pkg` 安装包（推荐非技术用户）

从 [Releases 页面](https://github.com/bass-baritone/gemini-no-tun/releases) 下载 `.pkg`，双击安装即可。安装包会：

- 内嵌**官方已公证的 ProxyBridge**（未做修改，版本与校验值见 Release 说明），无需另外下载；
- 通过**真实代理握手**自动探测本机代理端口（7897 / 7890 / 6152 / 6153 / 1080 等），不会把普通本地服务误认成代理；
- 自动配置开机自启，并弹窗引导完成下方一次性设置。

> **macOS 15 (Sequoia) 首次打开未签名 `.pkg` 的放行步骤**（只需一次）：
>
> 1. 双击 `.pkg`，macOS 拦截时点 **「完成」**；
> 2. 打开 **系统设置 → 隐私与安全性**，拉到底部点 **「仍要打开」** → **「打开」**。
>
> 终端备选命令：`xattr -d com.apple.quarantine gemini-no-tun-<版本号>.pkg`，然后照常双击。

> **一次性允许网络扩展**（只需一次，装完弹窗会自动打开设置页）：
>
> **系统设置 → 通用 → 登录项与扩展 → 网络扩展 → 开启 ProxyBridge**
>
> 晚一点再允许也没关系，后台会自动重试，无需重装。

## 使用前提与常见代理端口速查表

- macOS 13（Ventura）或更高
- 一个正在运行的本地代理，HTTP 或 SOCKS5
- 管理员权限一次，用于批准网络扩展

| 代理客户端 | 默认端口 |
|---|---|
| Clash Verge Rev | `7897` |
| ClashX / mihomo | `7890` |
| Surge | `6152` (HTTP) / `6153` (SOCKS5) |
| V2RayN | `10808` |

> ⚠️ **请勿使用香港节点**：Google 会按出口地区拒绝，报
> `User location is not supported for the API use`。请使用美国 / 日本 / 新加坡 / 台湾
> 等 Gemini 支持地区的节点。

## 安装方式二：命令行脚本（进阶用户）

一条命令（自动下载并验签最新官方 ProxyBridge）：

```bash
curl -fsSL https://raw.githubusercontent.com/bass-baritone/gemini-no-tun/main/install.sh | bash
```

注重安全可锁定版本 Tag，并用 `REPO_REF` 让配套卸载脚本也锁定同一版本：

```bash
curl -fsSL https://raw.githubusercontent.com/bass-baritone/gemini-no-tun/v1.3.1/install.sh | REPO_REF=v1.3.1 bash
```

克隆后可传参数：

```bash
git clone https://github.com/bass-baritone/gemini-no-tun.git
cd gemini-no-tun
./install.sh                      # 默认 socks5://127.0.0.1:7897
./install.sh --port 7890          # 换端口
./install.sh --type http --port 8080
./install.sh --pkg ~/Downloads/ProxyBridge.pkg   # 离线 / 固定版本
./install.sh --dns                # 打开 DNS 代理（默认关闭，见下方 FAQ）
./install.sh --process 'com.google.GeminiMacOS'  # 手动指定匹配规则
./install.sh --verbose 2          # 记录每条连接（排查用，级别 1-3）
./install.sh --yes                # 非安全类确认全部自动通过
./install.sh --allow-unsigned     # 仅在签名校验失败时用于放行（--yes 不会放行）
```

> 💡 **更换代理端口或协议，只需重新执行一次安装脚本传入新参数即可平滑覆盖更新，无需手动改 JSON，也不用重启系统。**

## 验证生效、日常管理与彻底卸载

打开 Gemini.app，看日志确认转发已生效（`Redirecting traffic.` 出现即生效）：

```bash
tail -f ~/Library/Logs/gemini-no-tun.log

# 所有 Gemini 连接应指向代理端口，没有卡在 SYN_SENT 的（兼容 /Applications 与 ~/Applications）
lsof -nP -a -p "$(pgrep -f 'Gemini.app/Contents/MacOS/Gemini' | head -1)" -iTCP
```

```bash
# 临时停止（Gemini 恢复直连）
launchctl bootout gui/$(id -u)/com.user.proxybridge.gemini

# 重新启动
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/com.user.proxybridge.gemini.plist
```

卸载：

```bash
~/.config/gemini-no-tun/uninstall.sh         # install.sh 会装好一份
./uninstall.sh                               # git clone 的话
./uninstall.sh --keep-app                    # 保留 ProxyBridge.app

# 远程卸载（无需克隆）：
curl -fsSL https://raw.githubusercontent.com/bass-baritone/gemini-no-tun/main/uninstall.sh | bash
```

## 常见问题（FAQ）

**误打开了 ProxyBridge 图形界面，规则失效了怎么办？**
GUI 和命令行控制同一个系统扩展，GUI 一打开就会用它自己的（空）配置接管，规则全部失效。退出 GUI（Cmd+Q），然后重新加载 LaunchAgent（此时服务仍是已加载状态，直接 `bootstrap` 会报 `Bootstrap failed: 5`，必须先 `bootout`）：

```bash
launchctl bootout gui/$(id -u)/com.user.proxybridge.gemini 2>/dev/null
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/com.user.proxybridge.gemini.plist
```

**每次开机都弹「ProxyBridge 想要添加网络配置」，连续弹好几次？**
这是登录时网络还没就绪、隧道启动失败引起的：ProxyBridge 失败后会删掉已保存的网络配置再重建一份，macOS 每重建一次就问一次。1.3.1 起后台服务会**先等到网络真正可用、系统扩展已启用**再启动隧道，正常开机不会再弹。另外 DNS 代理也已改为**默认关闭**（`dnsEnabled: false`），需要按域名匹配时才用 `--dns` 打开。已经装过旧版的，重跑一次安装脚本覆盖更新即可。

**登录时提示「GeminiNoTun 可在后台运行」/「run.sh 可在后台运行」？**
这是 macOS 15 对登录项的后台活动提示，不是错误。点「允许」即可；也可以在
**系统设置 → 通用 → 登录项与扩展 → 允许在后台** 里管理。只在安装或脚本更新后出现一次。

**切成香港节点后 Gemini 连不上，但「AI 服务」组明明选的是美国？**
Gemini 桌面端有一部分连接是**纯 IP、不带域名**的（DNS 代理没生效时尤其明显）。代理软件匹配不到 `DOMAIN-SUFFIX,googleapis.com` 这类规则，就落到最后的 `MATCH → ⚓️其他流量 → 🔰国外流量`；这时你把「国外流量」切到香港，这部分就走香港，Gemini 必然失败。两种修法：

1. **推荐：按进程分流。** 在 Clash Verge / Clash Neo 的「规则 → 前置规则」里加一条
   `- PROCESS-NAME,Gemini,🤖AI服务`，让整个 Gemini 进程（包括纯 IP 连接）固定走 AI 组，和「国外流量」选什么节点无关。
2. 或者安装时加 `--dns` 打开 DNS 代理，让 ProxyBridge 把域名交给代理，域名规则才能命中；但它会与 Surge/Proxifier 等抢占 DNS 代理，也可能重新出现授权弹窗。

另外，**香港出口本身不被 Gemini 支持**（Google 不在香港提供 Gemini），即使规则命中 AI 组，选香港节点也会报 `User location is not supported`。

**用 HTTP 代理时 UDP / QUIC 怎么办？**
HTTP 代理无法转发 UDP。`--type http` 时规则自动只匹配 TCP，Gemini 会回退到 TCP（QUIC/HTTP3 不可用），正常使用不受影响；需要 UDP 转发请换 SOCKS5 端口。

**`.pkg` 为什么未签名？如何核对？有开发者账号怎么做？**
Apple Developer ID 需要 $99/年，所以包未签名，首次打开按上文两步放行。安全性可以自行核对：每个 Release 附带 `SHA256SUMS.txt`（`shasum -a 256 -c SHA256SUMS.txt`），发布产物带 `gh attestation verify` 可验证的构建溯源，Release 说明里记录了内嵌 ProxyBridge 的版本号与上游 SHA-256，包内 `THIRD_PARTY_LICENSES.txt` 也有一份。有开发者账号时：`productsign` 签名 → `xcrun notarytool submit` 公证 → `xcrun stapler staple` 订合，即可彻底去掉放行步骤。

## 工作原理简述

底层是 [ProxyBridge](https://github.com/InterceptSuite/ProxyBridge) 的 macOS **网络扩展**（`NETransparentProxyProvider`），只把规则命中的进程流量重定向到代理——没有 TUN 网卡，不改默认路由。规则按 Gemini 的 **Bundle ID**（`com.google.GeminiMacOS`）精准匹配，不会误伤 MacPaw 的「Gemini 2」这类同名软件；未装 Gemini.app 时回退 `*Gemini*` 通配，可用 `--process` 覆盖。后台进程由 `launchd` 直接托管（exec 运行），停止信号能干净清空扩展规则，崩溃自动重启；日志超过 10 MB 自动截断。

## 致谢与许可

- 上游项目：[ProxyBridge](https://github.com/InterceptSuite/ProxyBridge)（[MIT 协议](https://github.com/InterceptSuite/ProxyBridge/blob/main/LICENSE)，InterceptSuite 开发）。本项目的两条分发路径均符合协议要求：
  - **脚本安装**：不分发任何二进制，安装时实时下载官方版本并验签；
  - **`.pkg` 安装包**：无修改内嵌官方已公证的 ProxyBridge，版本与上游 SHA-256 记录在包内 `THIRD_PARTY_LICENSES.txt` 及每个 Release 的说明中。

- 项目协作致谢：
  - **策划者**：Gemini Neon
  - **辅助开发者**：DeepSeek V4
  - **执行者**：GLM

- 本项目与 Google LLC 无任何关联；"Gemini" 是 Google LLC 的商标。本项目以 [MIT License](LICENSE) 发布。
