<div align="center">

<img src="../website/assets/app-icon.png" width="104" height="104" alt="HogWatch 标志">

# HogWatch

**高密度实时跨平台系统监视与性能诊断工作台 · macOS · Windows 10/11 · Linux**

<p align="center">
  <a href="../README.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/languages/en-inactive-dark.svg"><img src="../docs/images/languages/en-inactive-light.svg" alt="English" height="32"></picture></a>
  <a href="#hogwatch"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/languages/zh-CN-active-dark.svg"><img src="../docs/images/languages/zh-CN-active-light.svg" alt="简体中文" height="32"></picture></a>
  <a href="README.zh-TW.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/languages/zh-TW-inactive-dark.svg"><img src="../docs/images/languages/zh-TW-inactive-light.svg" alt="繁體中文" height="32"></picture></a>
  <a href="README.ja.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/languages/ja-inactive-dark.svg"><img src="../docs/images/languages/ja-inactive-light.svg" alt="日本語" height="32"></picture></a>
  <br>
  <a href="README.ko.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/languages/ko-inactive-dark.svg"><img src="../docs/images/languages/ko-inactive-light.svg" alt="한국어" height="32"></picture></a>
  <a href="README.es.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/languages/es-inactive-dark.svg"><img src="../docs/images/languages/es-inactive-light.svg" alt="Español" height="32"></picture></a>
  <a href="README.de.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/languages/de-inactive-dark.svg"><img src="../docs/images/languages/de-inactive-light.svg" alt="Deutsch" height="32"></picture></a>
  <a href="README.fr.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/languages/fr-inactive-dark.svg"><img src="../docs/images/languages/fr-inactive-light.svg" alt="Français" height="32"></picture></a>
</p>

<a href="https://thelastsheep.github.io/hogwatch/zh-CN/"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/website/zh-CN-dark.svg"><img src="../docs/images/website/zh-CN-light.svg" alt="访问官网 & 在线交互体验" height="40"></picture></a>

[![最新版本](https://img.shields.io/github/v/release/TheLastSheep/hogwatch?include_prereleases&sort=semver&label=%E6%9C%80%E6%96%B0%E7%89%88%E6%9C%AC&color=2f80ed)](https://github.com/TheLastSheep/hogwatch/releases)
[![下载量](https://img.shields.io/github/downloads/TheLastSheep/hogwatch/total?label=%E4%B8%8B%E8%BD%BD%E9%87%8F&color=2ea44f)](https://github.com/TheLastSheep/hogwatch/releases)
[![平台](https://img.shields.io/badge/%E5%B9%B3%E5%8F%B0-macOS%20%C2%B7%20Win%2010%2F11%20%C2%B7%20Linux-0ea5e9)](#download)
[![许可证](https://img.shields.io/badge/%E8%AE%B8%E5%8F%AF%E8%AF%81-AGPL--3.0--only-A42E2B?logo=gnu&logoColor=white)](../LICENSE)
[![Windows CI](https://github.com/TheLastSheep/hogwatch/actions/workflows/windows-ci.yml/badge.svg)](https://github.com/TheLastSheep/hogwatch/actions/workflows/windows-ci.yml)
[![Linux CI](https://github.com/TheLastSheep/hogwatch/actions/workflows/linux-ci.yml/badge.svg)](https://github.com/TheLastSheep/hogwatch/actions/workflows/linux-ci.yml)

[特性](#features) · [对比](#comparison) · [7 套主题](#themes) · [下载](#download) · [快捷键](#shortcuts) · [从源码构建](#build) · [AI MCP](#mcp) · [隐私策略](../PRIVACY.md)

</div>

<br>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../website/assets/screens/processes-dark.png">
  <img src="../website/assets/screens/processes-light.png" alt="HogWatch 主进程监控界面，支持深浅色自适应与实时热力图着色">
</picture>

<br>

**HogWatch** 是面向 macOS、Windows 与 Linux 的零 Electron 原生系统监视与任务管理器替代方案：macOS 端（[`Sources/`](../Sources)）采用 Swift 6 + SwiftUI 直连 Darwin / Mach / `libproc` / IOKit（`AGPL-3.0-only`）；Windows 10/11 端（[`windows/`](../windows)，Git 子模块 → [`TheLastSheep/Argus`](https://github.com/TheLastSheep/Argus)）基于 [Ray-lea/Argus](https://github.com/Ray-lea/Argus)（`© 2026 Argus contributors`，`GNU AGPL-3.0-or-later`，Rust + GPUI Kit）衍生集成；Linux 端（[`linux/`](../linux)）依据 [`spec/`](../spec/README.md) 使用 Rust + `egui`/`eframe` 构建（`AGPL-3.0-only`）。三端均坚持零遥测（[隐私声明](../PRIVACY.md)）。

<a id="comparison"></a>

## ⚡ 与自带任务管理器对比

| 能力维度 | HogWatch | 系统自带任务管理器 / 活动监视器 |
| --- | --- | --- |
| **跨平台覆盖** | macOS + Windows 10/11 (`x64`/`ARM64`) + Linux (`x86_64`/`ARM64`) | 仅绑定单一操作系统 |
| **历史回溯** | 本地 SQLite WAL 每 5 秒聚合存储，保留 30 天与休眠间隙及 30×24 热力图 | 仅显示最近数十秒实时曲线，重启或关闭即清空 |
| **混合核与硬件遥测** | 自动识别 Apple / Intel / ARM 大小核（P/E）、封装功耗、温度、GPU 与磁盘卷 | 部分平台缺失 P/E 核细粒度分组、功耗或单盘队列指标 |
| **深度排查工具** | 拖入文件 1 秒查出占用进程、TCP/UDP 连接表、多视图切换与 60 秒单进程曲线 | 需额外启动资源监视器或第三方命令行工具（`lsof` / `netstat`） |
| **界面与后台形态** | 7 套主题 × 深浅色实时切换、5 款托盘样式（含奔跑小猫）、透明桌面悬浮 HUD | 样式固定，缺少桌面常驻悬浮条与多风格动画托盘 |
| **AI MCP 接入** | 内置默认关闭的本地只读 `--mcp` 服务端，自动脱敏命令行、用户名、IP/MAC 与 SID | 无原生 AI 只读诊断接口 |

<a id="features"></a>

## ✨ 特性

<table>
<tr>
<td width="50%" valign="top">
<b>🧩 进程管理与热力图视图</b><br>
提供「按应用分组 / 进程树 / 平铺列表」三种视图与实时热力图着色；点选即可查看 60 秒 CPU/内存趋势曲线、句柄数与泄漏提示，支持一键结束、暂停恢复、优先级调整与节能模式（macOS <code>PRIO_DARWIN_BG</code>、Windows <code>EcoQoS</code>、Linux <code>nice</code> + <code>SCHED_BATCH</code>）。
</td>
<td width="50%" valign="top">
<b>📊 性能与混合核心拓扑</b><br>
完整绘制每一颗物理与逻辑核心实时负载并区分性能核（P-Core）与能效核（E-Core），同步展示主频、封装功耗、核心温度、内存组成分布、磁盘吞吐与卷容量、网络速率（<code>B/s</code> / <code>bps</code>）及 GPU / 电池健康度。
</td>
</tr>
<tr>
<td width="50%" valign="top">
<b>🕰️ 30 天历史回溯与异常热力图</b><br>
依托 SQLite WAL 引擎以 5 秒粒度持续记录全局曲线与 Top 进程快照（含 25 秒休眠间隙自动标记与 30 天自动滚动清理），支持按时间轴回看任一历史时刻最消耗资源的进程以及 30×24 时段热力分布。
</td>
<td width="50%" valign="top">
<b>🔍 文件占用排查与连接审计</b><br>
删不掉的文件直接拖入窗口，立即通过 <code>libproc</code> / Windows Restart Manager / <code>/proc/&lt;pid&gt;/fd</code> 定位锁定进程并安全解除；连接页实时列出 TCP/UDP/IPv6 本地与远端端口及所属进程，支持按端口或进程名秒查。
</td>
</tr>
<tr>
<td width="50%" valign="top">
<b>🛠️ 系统服务与开机启动项</b><br>
分平台原生接入 macOS <code>launchd</code>、Windows <code>SCM</code> 服务与 <code>Run</code>/计划任务启动项、Linux <code>systemd</code> 与 XDG <code>.desktop</code>/<code>crontab</code>，可在同一界面内快速启停服务或开关开机自启项。
</td>
<td width="50%" valign="top">
<b>🐱 5 款托盘样式与桌面 HUD</b><br>
支持百分比文字、迷你柱状图、奔跑小猫动画（随 CPU 占用动态变速）等 5 种状态栏托盘样式，可配合 <code>--hidden</code> 静默驻留后台；内置独立桌面透明悬浮 HUD 与 <kbd>Ctrl</kbd>+<kbd>Shift</kbd>+<kbd>H</kbd> / <kbd>⌃⌥⎋</kbd> 全局呼出。
</td>
</tr>
</table>

<a id="mcp"></a>

<details>
<summary><b>🤖 在 AI 客户端中添加 HogWatch（本地只读 AI MCP · 点击展开）</b></summary>

<br>

在软件 **设置 → AI 访问** 中开启授权开关后，即可通过 `--mcp` 标准输入输出或本机安全 IPC（macOS / Linux 使用 `0600` 本地 Unix Socket；Windows 使用当前用户 SID DACL + `PIPE_REJECT_REMOTE_CLIENTS` Named Pipe）连接 Claude Desktop、Cursor 或任意 MCP 客户端：

```json
{
  "mcpServers": {
    "hogwatch": {
      "command": "/usr/local/bin/hogwatch-app",
      "args": ["--mcp"]
    }
  }
}
```

- **macOS 路径**：`/Applications/HogWatch.app/Contents/MacOS/HogWatch`
- **Windows 路径**：`C:\\Program Files\\HogWatch\\hogwatch-app.exe`
- **10 个内置只读工具**：`system_overview`、`query_processes`、`inspect_process`、`history_catalog`、`history_timeseries`、`history_anomalies`、`history_top_processes`、`history_snapshot_at`、`launchd_services`、`login_and_startup_items`。
- **隐私脱敏契约**：所有返回默认自动屏蔽命令行参数敏感凭据、用户名路径（`/Users/<user>`、`/home/<user>`、`C:\Users\<user>`）、IP / MAC、Windows SID、设备序列号与打开文件清单；MCP 全程仅提供只读查询，不能结束进程或改动系统配置。

</details>

<a id="themes"></a>

## 🎨 7 套设计主题画廊

由 [`spec/theme-tokens.json`](../spec/theme-tokens.json) 统一驱动色板、圆角、阴影与热力图公式，7 套风格均支持自动跟随系统深浅色切换：

<table>
<tr>
<td width="50%" valign="top"><img src="../website/assets/screens/processes-light.png" alt="Obsidian Deck Light"><br><b>曜石控制台 · 浅色 (Obsidian Deck Light)</b> — 高对比度精密表格与清透留白</td>
<td width="50%" valign="top"><img src="../website/assets/screens/theme-apple-vibrancy-dark.png" alt="Apple Vibrancy"><br><b>Apple 原生通透 (Apple Vibrancy)</b> — 原生半透明层次与左上角青色氛围光晕</td>
</tr>
<tr>
<td width="50%" valign="top"><img src="../website/assets/screens/theme-aurora-glass-dark.png" alt="Aurora Glass"><br><b>极光玻璃态 (Aurora Glass)</b> — 3 组径向氛围光斑与通透玻璃卡片</td>
<td width="50%" valign="top"><img src="../website/assets/screens/theme-carbon-dark.png" alt="Carbon Precision"><br><b>碳素工业网格 (Carbon Precision)</b> — 低眩光暖炭灰界面与 1px 硬朗边界</td>
</tr>
<tr>
<td width="50%" valign="top"><img src="../website/assets/screens/theme-material-light.png" alt="Material Tonal"><br><b>质感莫兰迪 (Material Tonal)</b> — 无投影多层色彩深度与胶囊控件</td>
<td width="50%" valign="top"><img src="../website/assets/screens/theme-swiss-light.png" alt="Swiss Editorial"><br><b>瑞士极简网格 (Swiss Editorial)</b> — 直角纸张质感、纯黑细线与克制用色</td>
</tr>
<tr>
<td width="50%" valign="top"><img src="../website/assets/screens/theme-neobrutal-light.png" alt="Neo-Brutalism"><br><b>新粗野主义 (Neo-Brutalism)</b> — 高饱和撞色、加粗黑框与硬偏移投影</td>
<td width="50%" valign="top"><img src="../website/assets/screens/theme-settings-gallery-dark.png" alt="Settings Gallery"><br><b>7 套主题设置画廊 (Settings Gallery)</b> — 支持单步预览、热切换与导出/导入配置</td>
</tr>
</table>

<a id="download"></a>

## 📦 下载与支持平台

前往 [GitHub Releases](https://github.com/TheLastSheep/hogwatch/releases/latest) 获取各架构预编译产物与 `SHA256SUMS.txt` 校验摘要，或在 [官方交互展示页](https://thelastsheep.github.io/hogwatch/zh-CN/) 预览界面风格与构建说明。

**包管理器一键安装（macOS）：**

```bash
# macOS (Apple Silicon & Intel · Homebrew)
brew install --cask thelastsheep/tap/hogwatch
```

> **Windows 10/11（`x64` & `ARM64`）：** 旧版自研独立 Windows 包（`v1.0.0`）已下线归档，Windows 端现切换至基于 [Ray-lea/Argus](https://github.com/Ray-lea/Argus) 的 [`windows/`](../windows) 子模块（[`TheLastSheep/Argus`](https://github.com/TheLastSheep/Argus)）。

| 平台 | 目标架构 | 源码目录 | 运行后端与系统要求 |
| --- | --- | --- | --- |
| **macOS 14+** (Apple Silicon & Intel) | `arm64`, `x86_64` | [`Sources/`](../Sources) | SwiftUI + Mach / IOKit / `libproc`、`launchd`、`PRIO_DARWIN_BG`（`AGPL-3.0-only`） |
| **Windows 10/11 64-bit (`x64`)** | `x86_64-pc-windows-msvc` | [`windows/`](../windows) | 基于 [Ray-lea/Argus](https://github.com/Ray-lea/Argus)（`TheLastSheep/Argus`，Rust + GPUI Kit，`AGPL-3.0-or-later`） |
| **Windows 10/11 `ARM64`** | `aarch64-pc-windows-msvc` | [`windows/`](../windows) | 基于 [Ray-lea/Argus](https://github.com/Ray-lea/Argus)（`TheLastSheep/Argus`，Rust + GPUI Kit，`AGPL-3.0-or-later`） |
| **Linux (`x86_64`)** | `x86_64-unknown-linux-gnu` | [`linux/`](../linux) | X11 / Wayland、`egui`/`eframe`、`/proc` & `/sys`、DRM GPU、RAPL、`systemd`、`ksni` 托盘（`AGPL-3.0-only`） |
| **Linux `ARM64`** | `aarch64-unknown-linux-gnu` | [`linux/`](../linux) | Raspberry Pi / ARM 服务器与大小核（`cpu_capacity`）原生适配（`AGPL-3.0-only`） |

<a id="shortcuts"></a>

## 🔑 快捷键

| 操作 | macOS | Windows & Linux |
| --- | --- | --- |
| 切换 9 个功能页面 | <kbd>⌘</kbd>+<kbd>1</kbd> … <kbd>⌘</kbd>+<kbd>9</kbd> | <kbd>Ctrl</kbd>+<kbd>1</kbd> … <kbd>Ctrl</kbd>+<kbd>9</kbd> |
| 上一页 / 下一页 | <kbd>⌃</kbd>+<kbd>⇧</kbd>+<kbd>Tab</kbd> / <kbd>⌃</kbd>+<kbd>Tab</kbd> | <kbd>Ctrl</kbd>+<kbd>Shift</kbd>+<kbd>Tab</kbd> / <kbd>Ctrl</kbd>+<kbd>Tab</kbd> |
| 全局呼出或隐藏窗口 | <kbd>⌃</kbd>+<kbd>⌥</kbd>+<kbd>⎋</kbd> | <kbd>Ctrl</kbd>+<kbd>Shift</kbd>+<kbd>H</kbd> |
| 聚焦搜索框 / 运行新任务 | <kbd>⌘</kbd>+<kbd>F</kbd> / <kbd>⌘</kbd>+<kbd>N</kbd> | <kbd>Ctrl</kbd>+<kbd>F</kbd> / <kbd>Ctrl</kbd>+<kbd>N</kbd> |
| 温和结束 / 强制结束进程 | <kbd>⌘</kbd>+<kbd>⌫</kbd> / <kbd>⇧</kbd>+<kbd>⌘</kbd>+<kbd>⌫</kbd> | <kbd>Delete</kbd> / <kbd>Shift</kbd>+<kbd>Delete</kbd> |
| 冻结排序 / 关闭抽屉弹窗 | 按住 <kbd>⌥</kbd> / <kbd>Esc</kbd> | 按住 <kbd>Alt</kbd> / <kbd>Esc</kbd> |

<a id="build"></a>

## 🔧 从源码构建

### 1. macOS（Xcode 16+ / Swift 6 / macOS 14+）

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test
bash scripts/build-app.sh
open dist/HogWatch.app
```

### 2. Windows 10 / 11（Argus Fork 子模块 · Rust + GPUI Kit）

```powershell
git submodule update --init --recursive
cd windows
node scripts/build.mjs --arch x64       # 或 --arch arm64 / --installer
```

### 3. Linux（X11 / Wayland，Ubuntu / Debian / Arch 等）

```bash
cd linux
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace
cargo build --release -p hogwatch-app
./target/release/hogwatch-app --hidden
```

> 仓库结构：[`Sources/`](../Sources) & [`Tests/`](../Tests)（macOS SwiftUI 客户端与测试）、[`windows/`](../windows)（`TheLastSheep/Argus` 子模块，源自 [Ray-lea/Argus](https://github.com/Ray-lea/Argus)，`AGPL-3.0-or-later`）、[`linux/`](../linux)（Linux 5-crate Rust 工作区，`AGPL-3.0-only`）、[`spec/`](../spec)（macOS / Linux 统一契约）、[`website/`](../website)（静态双语官网）、[`.github/workflows/`](../.github/workflows)（CI 与自动发版）、[`CHANGELOG.md`](../CHANGELOG.md) 与 [`PRIVACY.md`](../PRIVACY.md)。

## 🙏 致谢与技术栈

| 技术组件 / 参考项目 | 用途与致谢 |
| --- | --- |
| [Swift / SwiftUI](https://developer.apple.com/) | macOS 原生界面渲染、Darwin Mach / IOKit 与 `libproc` 采集 |
| [egui / eframe](https://github.com/emilk/egui) | Linux 端（`linux/`）高帧率即时模式 UI 引擎 |
| [windows-rs](https://github.com/microsoft/windows-rs) & [libc](https://github.com/rust-lang/libc) | 原生系统调用绑定（`windows/` Argus 分支与 `linux/` `/proc`·`statvfs`·`getifaddrs`） |
| [rusqlite](https://github.com/rusqlite/rusqlite) & [tray-icon](https://github.com/tauri-apps/tray-icon) (`ksni`) | 内嵌 SQLite WAL 30 天历史引擎与纯 Rust Linux D-Bus 托盘 |
| [cargo-deny](https://github.com/EmbarkStudios/cargo-deny) | 通过 [`linux/deny.toml`](../linux/deny.toml) 强校验 Linux 端第三方依赖许可合规 |
| [Ray-lea/Argus](https://github.com/Ray-lea/Argus) | Windows 端上游实现（`windows/` 子模块，`© 2026 Argus contributors`，`AGPL-3.0-or-later`，Rust + GPUI Kit） |

## ⭐ Star 趋势

如果 HogWatch 对你的日常开发与系统排查有所帮助，欢迎点亮右上角 Star ⭐ 支持项目持续迭代：

<a href="https://www.star-history.com/#TheLastSheep/hogwatch&Date">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/svg?repos=TheLastSheep/hogwatch&type=Date&theme=dark">
    <img src="https://api.star-history.com/svg?repos=TheLastSheep/hogwatch&type=Date" alt="HogWatch Star 数量变化趋势">
  </picture>
</a>

## 📄 许可证与商标

HogWatch macOS 端（`Sources/`）与 Linux 端（`linux/`）依据 [GNU Affero General Public License v3.0 (`AGPL-3.0-only`)](../LICENSE) 免费开源，零商业付费墙、零遥测上报（见 [`PRIVACY.md`](../PRIVACY.md)）。Windows 端（`windows/` 子模块 → [`TheLastSheep/Argus`](https://github.com/TheLastSheep/Argus)）基于 [Ray-lea/Argus](https://github.com/Ray-lea/Argus)（`© 2026 Argus contributors`）衍生集成，保留上游 [`GNU AGPL-3.0-or-later`](../windows/LICENSE) 协议与 [`THIRD-PARTY-NOTICES.txt`](../windows/THIRD-PARTY-NOTICES.txt)。版本变更见 [`CHANGELOG.md`](../CHANGELOG.md)，名称与小猪吉祥物商标规范请查阅 [TRADEMARKS.md](../TRADEMARKS.md)。

<div align="center">
<br>
<sub>HogWatch · Cross-Platform Native System Monitor · Copyright © 2026 HogWatch Authors</sub>
</div>
