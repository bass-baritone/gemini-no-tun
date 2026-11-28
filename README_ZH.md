# gemini-no-tun

[![shellcheck](https://github.com/bass-baritone/gemini-no-tun/actions/workflows/shellcheck.yml/badge.svg)](https://github.com/bass-baritone/gemini-no-tun/actions/workflows/shellcheck.yml)
[![Latest release](https://img.shields.io/github/v/release/bass-baritone/gemini-no-tun)](https://github.com/bass-baritone/gemini-no-tun/releases)
[![License: MIT](https://img.shields.io/badge/License-MIT-blue.svg)](LICENSE)

[English](README.md) | [中文](README_ZH.md)

只把 **Gemini 桌面版**（`/Applications/Gemini.app`）的流量转发到你本机已有的
HTTP/SOCKS5 代理——**不需要开启 TUN / 全局 VPN 模式**。

基于 `Network.framework` 的 macOS 应用（Gemini 就是其中之一）不读系统代理设置，
会直连 Google 的 IP，结果就是一直连不上。常见解法是开 TUN 或者用网页版；这个项目
两种都不用：它只劫持单个应用的流量，送到你已经在跑的代理（Clash、Surge、sing-box、
mihomo 等）。

Mac 上其他所有应用都走原来的网络路径，完全不受影响。

## 工作原理

它封装了 [ProxyBridge](https://github.com/InterceptSuite/ProxyBridge)（MIT 协议），
后者安装一个 macOS **网络扩展**，把你指定的进程的 TCP/UDP 流量重定向到代理——
没有 TUN 网卡，不改默认路由。

`install.sh` 会：

1. 测试代理连通性，下载也走这个代理（目标用户没开 TUN，终端也常常没有代理环境变量）；
2. 安装官方 ProxyBridge `.pkg`（自动下载，或用 `--pkg` 指定本地文件 / URL；已装新版则跳过。
   安装前会校验包和应用的签名）；
3. 生成规则：优先用 Gemini 的 **Bundle ID**（`com.google.GeminiMacOS`）精确匹配；
   未装 Gemini.app 时回退到 `*Gemini*` 通配（避免误伤 MacPaw 的「Gemini 2」这类同名软件）；
4. 安装 `LaunchAgent`，直接 exec 运行 ProxyBridge CLI（launchd 掌管真实 PID，
   停止时能干净清理扩展规则；日志超过 10 MB 自动清空）；
5. 等你批准系统扩展——后台会自动重试，晚一点点允许也能生效，无需重装。

## 环境要求

- macOS 13（Ventura）或更高
- 一个正在运行的本地代理，HTTP 或 SOCKS5（默认 `socks5://127.0.0.1:7897`）
- 代理出口必须在 Gemini 支持的地区（美国 / 日本 / 新加坡 / 台湾 等）。**香港出口会被
  Google 拒绝**，报 `User location is not supported for the API use`。
- 管理员权限一次，用于批准系统扩展

常见客户端默认端口：Clash Verge Rev **7897**、ClashX / mihomo **7890**、
Surge **6152（HTTP）/ 6153（SOCKS5）**、V2RayN **10808**。`.pkg` 安装器会自动探测
这些端口，且必须通过真实的代理握手（不是只看端口开着）。

## 安装（推荐给不熟命令行的用户）

从 [Releases 页面](https://github.com/bass-baritone/gemini-no-tun/releases) 下载
`.pkg`，双击安装即可。安装包会：

- 内嵌**官方签名公证的 ProxyBridge**（未做任何修改；每个 Release 的说明里都列有
  版本号与上游 SHA256），无需另外下载；
- 自动探测本机代理端口（7897 / 7890 / 6152 / 6153 / 1080 等）；
- 安装规则和开机自启；
- 自动打开系统设置，提醒你允许网络扩展（只需一次）。

`.pkg` **未签名**（Apple Developer ID 证书要 $99/年）。macOS 15（Sequoia）起已经
没有「右键 → 打开」这条路了，改为：

1. 双击 `.pkg`，macOS 拦截时点 **完成**；
2. 打开 **系统设置 → 隐私与安全性**，拉到底部点 **仍要打开**，再点 **打开**。

终端备选方案：`xattr -d com.apple.quarantine gemini-no-tun-<版本号>.pkg`，然后照常
双击。如果你有自己的 Developer ID，用 `productsign` 签名、`xcrun notarytool` 公证
并 `xcrun stapler staple` 订合后即可彻底去掉这一步。

### 脚本安装

一条命令（自动下载安装最新官方 ProxyBridge）：

```bash
curl -fsSL https://raw.githubusercontent.com/bass-baritone/gemini-no-tun/main/install.sh | bash
```

注重安全可以锁定版本，不跟随 `main`；用 `REPO_REF` 让回退下载的卸载脚本也锁定同一
版本：

```bash
curl -fsSL https://raw.githubusercontent.com/bass-baritone/gemini-no-tun/v1.1.1/install.sh | REPO_REF=v1.1.1 bash
```

或者克隆下来传参数：

```bash
git clone https://github.com/bass-baritone/gemini-no-tun.git
cd gemini-no-tun
./install.sh                      # 默认 socks5://127.0.0.1:7897
./install.sh --port 7890          # 指定端口
./install.sh --type http --port 8080
./install.sh --pkg ~/Downloads/ProxyBridge.pkg   # 离线 / 固定版本
./install.sh --no-dns             # 本机已有别的软件占用 DNS 代理时用
./install.sh --process 'com.google.GeminiMacOS'  # 手动指定匹配规则
./install.sh --verbose 2          # 记录每条连接（排查用）
./install.sh --yes                # 非安全类确认全部自动通过
```

环境变量也支持，比如 `PROXY_PORT=7890 bash <(curl -fsSL <上面的url>)`。

注意：

- **改配置不需要手改 JSON**：直接带着新的 `--port` / `--type` / `--host` 重跑
  `install.sh`，它会覆盖规则并平滑重启后台进程，不用重启系统。
- 如果代理不通且没有终端可交互（纯 `curl | bash`），安装器会**直接中止**；
  要强行继续请加 `--yes`；交互式终端会通过 `/dev/tty` 询问。
- `--type http` 时规则只有 TCP：HTTP 代理不能转发 UDP，Gemini 会自动回退到 TCP
  （QUIC/HTTP3 不可用）。
- DNS 代理和 Surge 增强模式、Proxifier、公司 VPN 等互斥（macOS 只允许一个
  DNS 代理提供者）。`--no-dns` 可以关掉它；按进程匹配的规则不受影响，
  但按域名匹配的规则会失效。
- 签名校验失败（下载损坏或被篡改）不会被 `--yes` 绕过；只有显式的
  `--allow-unsigned` 才能覆盖。

安装过程中 macOS 会要求允许网络扩展（**只需一次**）：

> 系统设置 → 通用 → 登录项与扩展 → 网络扩展 → 打开 **ProxyBridge**

（或：系统设置 → 隐私与安全性 → *允许* 来自 InterceptSuite 的系统软件。）

然后打开 Gemini.app。日志在 `~/Library/Logs/gemini-no-tun.log`，看到
`Redirecting traffic.` 就说明转发已生效。默认日志级别 1 只记错误；想看每条连接
的转发情况，用 `--verbose 2` 重装一次：

```
[18:34:14] TCP Gemini -> 172.217.118.4:443 via SOCKS5 127.0.0.1:7897
[18:34:15] UDP Gemini -> 10.211.14.112:53 via SOCKS5
```

## 验证

```bash
# 所有 Gemini 连接都应指向代理端口，没有卡在 SYN_SENT 的
lsof -nP -a -p "$(pgrep -f '/Applications/Gemini.app/Contents/MacOS/Gemini' | head -1)" -iTCP
```

## 管理

```bash
# 停止（Gemini 恢复直连）
launchctl bootout gui/$(id -u)/com.user.proxybridge.gemini

# 再次启动
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/com.user.proxybridge.gemini.plist
```

LaunchAgent 的 `RunAtLoad = true`，崩溃后会自动重启（launchd 限速每 10 秒一次），
所以系统扩展批准晚了也没关系，不用重装。扩展授权重启后依然有效；只有 macOS 大版本
升级后可能需要重新允许一次。

## 卸载

```bash
~/.config/gemini-no-tun/uninstall.sh         # install.sh 会装好一份
./uninstall.sh                               # git clone 的话
./uninstall.sh --keep-app                    # 保留 ProxyBridge.app

# 远程卸载（无需克隆）：
curl -fsSL https://raw.githubusercontent.com/bass-baritone/gemini-no-tun/main/uninstall.sh | bash
```

## 说明与限制

- **本设置生效期间不要打开 ProxyBridge 图形界面。** GUI 和命令行控制同一个系统
  扩展，GUI 一打开就会用它自己的（空）配置接管扩展，规则全部失效。误开了就退出
  GUI，再执行一次 `launchctl bootstrap ...`。
- 后台进程默认 `--verbose 1`（只记录错误），日志超过 10 MB 自动清空；排查时可以临时
  用 `--verbose 2` 或 `3` 记录每条连接。
- 只有匹配到的 Gemini 进程/Bundle 的流量被转发，没有任何全局路由。
- 本项目与 Google 无关。"Gemini" 是 Google LLC 的商标。

## 致谢

- [ProxyBridge](https://github.com/InterceptSuite/ProxyBridge) — MIT，InterceptSuite 出品。
  两条分发路径，均符合协议要求：
  - **脚本安装**不分发任何二进制：安装时实时下载当前官方 macOS 版本并验签后使用；
  - **`.pkg` 安装包**内嵌官方签名公证的 ProxyBridge（未做修改）；内嵌版本与上游
    SHA256 记录在包内 `THIRD_PARTY_LICENSES.txt` 和每个 Release 的说明里。
- MIT 协议，见 [LICENSE](LICENSE)。
