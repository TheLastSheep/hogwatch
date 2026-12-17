<div align="center">
  <img src="website/assets/app-icon.png" alt="HogWatch Logo" width="88" />
  <h1>HogWatch — Cross-Platform Native System Monitor</h1>
  <p><strong>macOS (Swift) · Windows 10/11 (Rust) · Linux (Rust)</strong></p>
  <p>高密度实时系统监视与性能诊断工作台 · GNU AGPL-3.0 完全免费开源 · 零遥测纯本地</p>
</div>

<p align="center">
  <img src="website/assets/screens/processes-dark.png" alt="HogWatch Processes Dark Preview" width="880" />
</p>

**HogWatch** 是一款基于同一套跨平台契约规格（[`spec/`](spec/README.md)）构建的原生系统监视与性能诊断工作台，全面覆盖三大桌面系统：

- **macOS (`Sources/`)**：Swift 6 + SwiftUI + AppKit + Darwin / Mach / libproc / IOKit 原生采集，适配 Apple Silicon（M1–M5 P/E 核）与 Intel。
- **Windows 10 / 11 (`windows/`)**：依据 [`spec/`](spec/README.md) 与微软官方文档采用 **Clean-Room（洁净室）** Rust 实现，直连 Win32 / Wdk / DXGI / PDH / Restart Manager / SCM，支持 `x64`、`x86` 32 位、`ARM64` 与 `ARM64EC`。
- **Linux (`windows/crates/hogwatch-win-sys/src/linux/`)**：原生直读 `/proc`、`/sys`、`cpu_capacity`、DRM GPU、RAPL 功耗、`libc::statvfs`、`getifaddrs`、`systemd` 与 XDG `.desktop`，支持 `x86_64` 与 `ARM64 (aarch64)`。

- **预编译包 / Pre-built Releases**：[GitHub Releases](https://github.com/TheLastSheep/hogwatch/releases)
- **项目官网源码 / Website**：[`website/`](website)（已配置 GitHub Pages 工作流：[https://thelastsheep.github.io/hogwatch/](https://thelastsheep.github.io/hogwatch/)）

---

## 界面预览与 7 套设计主题 / Screenshots & 7 UI Themes

基于 [`spec/theme-tokens.json`](spec/theme-tokens.json) 统一驱动，所有主题均完整支持深浅色模式（macOS / Windows / Linux 共享同款设计 Token）：

| 曜石控制台 · 浅色 (`Processes Light`) | Apple 原生通透 (`Apple Vibrancy`) |
| :---: | :---: |
| <img src="website/assets/screens/processes-light.png" alt="Processes Light" width="430" /> | <img src="website/assets/screens/theme-apple-vibrancy-dark.png" alt="Apple Vibrancy" width="430" /> |
| **极光玻璃态 (`Aurora Glass`)** | **碳素工业网格 (`Carbon Precision`)** |
| <img src="website/assets/screens/theme-aurora-glass-dark.png" alt="Aurora Glass" width="430" /> | <img src="website/assets/screens/theme-carbon-dark.png" alt="Carbon Precision" width="430" /> |
| **质感莫兰迪 (`Material Tonal`)** | **瑞士极简网格 (`Swiss Editorial`)** |
| <img src="website/assets/screens/theme-material-light.png" alt="Material Tonal" width="430" /> | <img src="website/assets/screens/theme-swiss-light.png" alt="Swiss Editorial" width="430" /> |
| **新粗野主义 (`Neo-Brutalism`)** | **7 套主题设置画廊 (`Settings Gallery`)** |
| <img src="website/assets/screens/theme-neobrutal-light.png" alt="Neo-Brutal" width="430" /> | <img src="website/assets/screens/theme-settings-gallery-dark.png" alt="Settings Gallery" width="430" /> |

---

## 支持平台与架构 / Supported Platforms & Architectures

| 平台 / Platform | 目标架构 / Target | 代码目录 | 核心实现与系统适配 / Stack & Notes |
|---|---|---|---|
| **macOS 14+** (Apple Silicon & Intel) | `arm64`, `x86_64` | [`Sources/`](Sources) | SwiftUI + Mach / IOKit / libproc、P/E 核、`launchd`、`PRIO_DARWIN_BG` |
| **Windows 10/11 64-bit (`x64`)** | `x86_64-pc-windows-msvc` | [`windows/`](windows) | Rust + `egui`/`eframe` + Win32/DXGI/PDH、Mica/Acrylic、`wgpu` DX12 可选 |
| **Windows 10/11 32-bit (`x86`)** | `i686-pc-windows-msvc` | [`windows/`](windows) | 原生 32 位与 WOW64 全兼容（`GetNativeSystemInfo` + WOW6432 注册表） |
| **Windows 10/11 `ARM64` / `ARM64EC`** | `aarch64` / `arm64ec` | [`windows/`](windows) | ARM64 原生可执行；推荐 `--features wgpu-renderer`（DX12 / WARP） |
| **Linux (`x86_64`)** | `x86_64-unknown-linux-gnu` | [`windows/`](windows) | `/proc`、`/sys`、DRM GPU、RAPL、`systemd`、XDG 自启动、`ksni` D-Bus 托盘 |
| **Linux `ARM64`** | `aarch64-unknown-linux-gnu` | [`windows/`](windows) | 树莓派 / ARM 服务器 / 嵌入式板卡大小核 (`cpu_capacity`) 原生适配 |

---

## 仓库目录导航 / Repository Structure

- [`Sources/`](Sources) & [`Tests/`](Tests) — macOS SwiftUI / AppKit 客户端源码、Darwin 采集器与测试套件
- [`windows/`](windows) — Clean-Room Rust 工作区（Windows + Linux 共用 5 个 crate：`hogwatch-model`、`hogwatch-history`、`hogwatch-mcp`、`hogwatch-win-sys`、`hogwatch-app`），详解见 [`windows/WINDOWS-VERIFICATION.md`](windows/WINDOWS-VERIFICATION.md)
- [`spec/`](spec) — 跨平台契约规格（9 页导航、5 种托盘、主题 JSON、SQLite DDL、Settings Schema、MCP 工具契约）
- [`website/`](website) — 纯静态双语官网（无商业化，支持 GitHub Pages 部署）
- [`.github/workflows/`](.github/workflows) — Windows CI、Linux CI、GitHub Pages 与三平台 Release 工作流

---

## 核心特性 / Key Features

- **进程管理 (Processes)**：按应用分组 / 进程树 / 平铺三视图，热力图单元格着色、60 秒单进程曲线、句柄/内存泄漏检测；支持终止 / 暂停恢复 / 优先级与节能规则（macOS `PRIO_DARWIN_BG`、Windows `EcoQoS`、Linux `nice` + `SCHED_BATCH`）。
- **性能与硬件拓扑 (Performance)**：混合大小核 P/E 拓扑与主频功耗温度、内存组成 bar、磁盘 I/O 与卷容量、网络速率（`B/s`/`bps`）与 GPU / 电池指标。
- **服务、启动项与文件占用 (Services, Startup & Connections)**：分别管理 macOS `launchd`、Windows `SCM`/`Run32`/计划任务、Linux `systemd`/`autostart`/`crontab`；实时 TCP/UDP 连接表；拖入文件 1 秒查出占用进程（`libproc` / `Restart Manager` / `/proc/<pid>/fd` & `maps`）。
- **历史回溯、托盘与桌面 HUD (History, Tray & HUD)**：SQLite WAL 5 秒聚合 + 25 秒休眠间隙标记 + 30 天保留 + 30×24 热力图；5 款系统托盘样式（含奔跑小猫）+ 独立桌面透明悬浮 HUD + `--hidden` 后台运行。
- **本地只读 AI MCP (`--mcp`)**：默认严格关闭；开启后脱敏命令行、用户名（`/Users/<user>`、`/home/<user>`、`C:\Users\<user>`）、IP/MAC、SID、序列号与打开文件清单。

---

## 构建与运行 / Build & Run

### 1. macOS（Xcode 16+ / Swift 6 / macOS 14+）

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test
bash scripts/build-app.sh
open dist/HogWatch.app
dist/HogWatch.app/Contents/MacOS/HogWatch --hidden
```

### 2. Windows 10 / 11（Rust + MSVC Build Tools）

```powershell
cd windows
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace
cargo build --release -p hogwatch-app          # 默认后端（OpenGL）
cargo build --release -p hogwatch-app --features wgpu-renderer  # DX12 / Vulkan / WARP
.\scripts\build-all-windows.ps1                 # 一键编译 x64 + x86 + ARM64
```

### 3. Linux（X11 / Wayland，Ubuntu / Debian / Arch 等）

```bash
cd windows
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace
cargo build --release -p hogwatch-app
./target/release/hogwatch-app --hidden
```

---

## 键盘快捷键 / Keyboard Shortcuts

| 功能 / Action | macOS | Windows & Linux |
|---|---|---|
| 切换 9 个主功能页面 / Switch 9 Pages | `⌘1` – `⌘9` | `Ctrl+1` – `Ctrl+9` |
| 上一页 / 下一页 / Prev & Next Page | `⌃⇧Tab` / `⌃Tab` | `Ctrl+Shift+Tab` / `Ctrl+Tab` |
| 全局唤醒或隐藏窗口 / Global Toggle | `⌃⌥⎋` | `Ctrl+Shift+H` |
| 聚焦搜索框 / 运行新任务 | `⌘F` / `⌘N` | `Ctrl+F` / `Ctrl+N` |
| 温和结束 / 强制结束进程 | `⌘⌫` / `⇧⌘⌫` | `Delete` / `Shift+Delete` |
| 冻结进程列表排序 / 关闭弹窗 | `⌥ Option` / `Esc` | `Alt` 悬停 / `Esc` |

---

## AI MCP 集成 / AI MCP Integration (`--mcp`)

在设置页开启 **AI 访问** 后按对应平台加入客户端配置（macOS & Linux 使用 `0600` 本地 Unix Socket；Windows 使用当前用户 SID DACL + `PIPE_REJECT_REMOTE_CLIENTS` Named Pipe）：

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
> macOS 请将 `command` 设为 `/Applications/HogWatch.app/Contents/MacOS/HogWatch`；Windows 请设为 `C:\\Program Files\\HogWatch\\hogwatch-app.exe`。

可用只读工具：`system_overview`, `query_processes`, `inspect_process`, `history_catalog`, `history_timeseries`, `history_anomalies`, `history_top_processes`, `history_snapshot_at`, `launchd_services`, `login_and_startup_items`。

---

## 开源许可与商标 / License & Trademarks

- **源码许可 / Code License**：[GNU Affero General Public License v3.0 (GNU AGPL-3.0)](LICENSE) — Copyright © 2026 HogWatch Authors，全平台完全免费开源、零商业化收费墙、零遥测上报。
- **第三方依赖门禁**：[`windows/deny.toml`](windows/deny.toml) 通过 `cargo-deny` 在 Windows & Linux 全架构上校验所有第三方 crate 仅使用 MIT / Apache-2.0 / BSD 等宽松协议。
- **致谢与商标**：产品灵感源自 [Ray-lea/Argus](https://github.com/Ray-lea/Argus) 与经典 Unix `top`/`htop`；**HogWatch** 名称与吉祥物商标权约定见 [TRADEMARKS.md](TRADEMARKS.md)。
