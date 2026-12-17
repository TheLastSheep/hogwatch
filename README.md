# HogWatch — Cross-Platform Native System Monitor (macOS & Windows)

**HogWatch** 是一款跨平台高密度实时系统监视与性能诊断工作台，同时提供 **macOS 原生版（Swift / SwiftUI）** 与 **Windows 10/11 洁净室原生版（Rust / Win32）**，完整共享跨平台契约规格（[`spec/`](spec/README.md)）：

- **macOS (`Sources/`)**：基于 SwiftUI + AppKit + Darwin / Mach / libproc / IOKit 原生底层采集构建，原生适配 Apple Silicon（M1–M5 P/E 核）与 Intel Mac。
- **Windows 10 / 11 (`windows/`)**：基于跨平台规格 [`spec/`](spec/README.md) 与微软官方 Win32/Wdk API 文档采用 **Clean-Room（洁净室）** 方式从零使用 Rust 构建，支持 **32 位 / 64 位 x86** 与 **ARM64 / ARM64EC** 全架构，兼容 Windows 10（1507–22H2）至 Windows 11（21H2–24H2）。

**HogWatch** is a high-density, real-time system monitor and performance diagnostic workbench built natively for **macOS** (Swift 6 + SwiftUI + Darwin/Mach/IOKit) and **Windows 10/11** (clean-room Rust + Win32/Wdk/DXGI/PDH/Restart Manager), backed by a shared cross-platform contract under [`spec/`](spec/README.md).

---

## 支持平台与架构 / Supported Platforms & Architectures

| 平台 / Platform | 目标架构 / Target | 代码目录 | 核心技术栈 / Stack | 渲染与系统适配 / Notes |
|---|---|---|---|---|
| **macOS 14+** (Apple Silicon M1–M5 & Intel) | `arm64`, `x86_64` | [`Sources/`](Sources) | Swift 6 + SwiftUI + AppKit + Mach / IOKit / libproc | P/E 核心拓扑、IOHID 传感器、AGX GPU、`launchd`、`PRIO_DARWIN_BG` |
| **Windows 10 / 11 64-bit (`x64`)** | `x86_64-pc-windows-msvc` | [`windows/`](windows) | Rust + `egui`/`eframe` + Win32 / Wdk / DXGI / PDH | OpenGL `glow` 或 `wgpu-renderer` (DX12)；Win11 22H2+ Mica/Acrylic |
| **Windows 10 / 11 32-bit (`x86` / WOW64)** | `i686-pc-windows-msvc` | [`windows/`](windows) | Rust + Win32 (`GetNativeSystemInfo` + WOW6432 注册表) | 完整兼容原生 32 位与 WOW64 环境 |
| **Windows 10 / 11 64-bit ARM (`ARM64`)** | `aarch64-pc-windows-msvc` | [`windows/`](windows) | Rust + Win32 / DX12 (`--features wgpu-renderer`) | 无 OpenGL ICD 时自动启用 DX12 / WARP 渲染 |
| **Windows 11 `ARM64EC`** | `arm64ec-pc-windows-msvc` | [`windows/`](windows) | Rust (`hogwatch-model`, `hogwatch-win-sys`) | 与 x64 模块互操作的 ARM64EC 原生目标 |
| **Windows 10 32-bit ARM (`ARM32`, 可选)** | `thumbv7a-pc-windows-msvc` | [`windows/`](windows) | Nightly `-Z build-std` | 仅 Windows 10（8 字节对齐 Win32 缓冲区） |

---

## 仓库目录导航 / Repository Structure

- [`Sources/`](Sources) & [`Tests/`](Tests) — macOS SwiftUI / AppKit 客户端源码、Darwin 原生采集器与测试套件
- [`windows/`](windows) — Clean-Room Rust 工作区（5-crate 架构：`hogwatch-model`、`hogwatch-history`、`hogwatch-mcp`、`hogwatch-win-sys`、`hogwatch-app`）
  - 详细验收矩阵见 [`windows/WINDOWS-VERIFICATION.md`](windows/WINDOWS-VERIFICATION.md) 与 [`windows/deny.toml`](windows/deny.toml)
- [`spec/`](spec) — 跨平台统一契约规格（9 页导航、5 种托盘、7 套主题 Token JSON、SQLite WAL DDL、Settings Schema 与 MCP 工具规范）
- [`website/`](website) — HogWatch 双语静态官网源码
- [`scripts/`](scripts) & [`windows/scripts/`](windows/scripts) — macOS（`.app`/DMG）与 Windows 多架构构建脚本
- [`.github/workflows/`](.github/workflows) — Windows 多架构 CI（`x64`/`x86`/`ARM64`/`ARM64EC` + `cargo-deny`）与自动发版工作流
- **预编译下载 / Pre-built Releases**：[GitHub Releases](https://github.com/TheLastSheep/hogwatch/releases)

---

## 核心特性 / Key Features

- **进程管理 (Processes)**
  - 三种视图模式：按应用分组（合并多进程与可见窗口）、进程树、平铺列表；按名称排序时自动按「应用 / 后台进程 / 系统进程」归类。
  - 实时热力图单元格着色（基于 `spec/theme-tokens.json`）、60 秒单进程 CPU/内存曲线、持续句柄/内存增长泄漏检测。
  - 完整进程控制：温和终止 / 强制结束、结束进程树、暂停/恢复、优先级调度（macOS `Nice` + `PRIO_DARWIN_BG`；Windows `SetPriorityClass` + `EcoQoS`）、诊断导出与自动化规则 (`ProcessRule`)。
  - 悬停或按住 `⌥ Option`（macOS）/ `Alt`（Windows）冻结行顺序，防止列表抖动误点。

- **性能监控 (Performance)**
  - 混合大小核拓扑网格（Apple Silicon P/E 核、`GetLogicalProcessorInformationEx` 混合核）、主频/功耗/温度、内存组成条、物理磁盘 I/O 与 NVMe S.M.A.R.T.、TCP/UDP 网络速率（`B/s` / `bps`）、GPU 利用率与显存、电池充放电状态。

- **服务、启动项与文件占用 (Services, Startup & Connections)**
  - macOS 管理 `launchd` 服务与登录项/Crontab；Windows 管理 SCM 服务 (`OpenSCManagerW`)、注册表 Run/Run32 与计划任务启动项，自动检测缺失可执行目标。
  - 实时 TCP/TCPv6/UDP/UDPv6 连接表；支持拖放文件排查占用进程（macOS `libproc` / `lsof`；Windows Restart Manager API）。

- **历史数据库与时间回溯 (History)**
  - SQLite WAL 持久化（默认 5 秒聚合、25 秒休眠间隙标记、30 天自动清理保留），支持双轴阶梯图、30×24 小时热力图、异常峰值检测与任意时刻进程快照回溯。

- **托盘图标、桌面悬浮窗与 7 套设计主题 (Tray, HUD & Themes)**
  - 5 种托盘样式（HogWatch 小猪徽标、实时柱状图、双环仪表、CPU 百分比、CPU 速率驱动奔跑小猫）+ 独立透明桌面 HUD + `--hidden` 后台托盘启动。
  - 7 套完整深浅色主题：`Apple Vibrancy`、`Obsidian Deck`、`Aurora Glass`、`Carbon Precision`、`Material Tonal`、`Swiss Editorial`、`Neo-Brutal`。

- **本地 AI 只读接入 (`--mcp`)**
  - 默认关闭、由本地开关控制的只读 MCP (`2024-11-05`) 服务，严格脱敏（剥离命令行参数、本地用户名、真实 IP/MAC、硬件序列号与打开文件清单）。

---

## 构建与运行 / Build & Run

### 1. macOS（Xcode 16+ / Swift 6 / macOS 14+）

```bash
# 运行全部单元测试与硬件集成测试
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test

# 构建并打包 dist/HogWatch.app
bash scripts/build-app.sh

# 启动应用（或仅在菜单栏后台启动）
open dist/HogWatch.app
dist/HogWatch.app/Contents/MacOS/HogWatch --hidden
```

### 2. Windows 10 / 11（Rust + MSVC Build Tools）

```powershell
cd windows

# 格式、Clippy 与工作区全量测试
cargo fmt --all -- --check
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace

# 编译 Release（OpenGL 默认后端 / ARM 或无 OpenGL 虚拟机推荐 wgpu-renderer）
cargo build --release -p hogwatch-app
cargo build --release -p hogwatch-app --features wgpu-renderer

# 一键编译 x64 + x86 + ARM64 多架构产物（可选 -Wgpu / -IncludeArm64EC / -IncludeArm32）
.\scripts\build-all-windows.ps1

# 第三方许可与禁止 crate 门禁（cargo-deny）
cargo deny check licenses bans sources

# 启动（或仅托盘静默运行）
.\target\release\hogwatch-app.exe
.\target\release\hogwatch-app.exe --hidden
```

---

## 键盘快捷键 / Keyboard Shortcuts

| 功能 / Action | macOS | Windows |
|---|---|---|
| 切换 9 个主功能页面 / Switch 9 Pages | `⌘1` – `⌘9` | `Ctrl+1` – `Ctrl+9` |
| 上一页 / 下一页 / Prev & Next Page | `⌃⇧Tab` / `⌃Tab` | `Ctrl+Shift+Tab` / `Ctrl+Tab` |
| 全局唤醒或隐藏窗口 / Global Toggle | `⌃⌥⎋` | `Ctrl+Shift+H` |
| 聚焦搜索框 / Focus Search | `⌘F` | `Ctrl+F` |
| 运行新任务 / Run New Task | `⌘N` | `Ctrl+N` |
| 温和结束选中进程 / Terminate | `⌘⌫` / `Delete` | `Delete` |
| 强制退出选中进程 / Force Quit | `⇧⌘⌫` | `Shift+Delete` |
| 冻结进程列表排序 / Freeze Order | 按住 `⌥ Option` | 按住 `Alt` / 悬停行 |
| 关闭弹窗或清空搜索 / Dismiss | `Esc` | `Esc` |

---

## AI MCP 集成 / AI MCP Integration (`--mcp`)

1. 在 HogWatch **设置 → AI 访问 (MCP)** 中开启本地只读开关（默认关闭）。
2. 将对应平台的配置加入 Claude Desktop / Cursor / Codex：

**macOS（通过 `0600` 本地 Unix Socket 通信）：**
```json
{
  "mcpServers": {
    "hogwatch": {
      "command": "/Applications/HogWatch.app/Contents/MacOS/HogWatch",
      "args": ["--mcp"]
    }
  }
}
```

**Windows（通过当前用户 SID DACL + `PIPE_REJECT_REMOTE_CLIENTS` Named Pipe `\\.\pipe\HogWatch-MCP-<USER_SID>` 通信）：**
```json
{
  "mcpServers": {
    "hogwatch": {
      "command": "C:\\Program Files\\HogWatch\\hogwatch-app.exe",
      "args": ["--mcp"]
    }
  }
}
```

可用只读工具：`system_overview`, `query_processes`, `inspect_process`, `history_catalog`, `history_timeseries`, `history_anomalies`, `history_top_processes`, `history_snapshot_at`, `launchd_services`（Win 上兼容列出后台服务）, `login_and_startup_items`。

---

## 致谢 / Acknowledgments

HogWatch 的产品定位与部分交互工作流灵感源自优秀的开源社区项目（包括 [Ray-lea/Argus](https://github.com/Ray-lea/Argus) 及经典 Unix `top`/`htop` 诊断工作流）。macOS 端全部 Darwin / Mach / IOKit 原生采集器与 SwiftUI 多主题体系、以及 Windows 端基于 [`spec/`](spec/README.md) 洁净室独立编写的 Rust / Win32 实现均严格遵守各自开源许可重制并回馈社区。

---

## 开源许可与商标 / License & Trademarks

- **源码许可 / Code License**：[GNU Affero General Public License v3.0 (GNU AGPL-3.0)](LICENSE) — Copyright © 2026 HogWatch Authors。
- **Windows 第三方依赖许可门禁**：[`windows/deny.toml`](windows/deny.toml) 严格限制第三方 Rust 依赖仅使用 `MIT`、`Apache-2.0`、`BSD-2-Clause`、`BSD-3-Clause`、`ISC`、`Zlib`、`Unicode-3.0`、`MPL-2.0` 等宽松协议（明确禁止 Slint 等额外 GPL-only 依赖）。
- **品牌与商标 / Trademarks**：**HogWatch** 名称与小猪吉祥物图标商标权保留，修改版或重打包分发请更换独立名称与图标，详情见 [TRADEMARKS.md](TRADEMARKS.md)。
