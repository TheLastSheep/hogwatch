# HogWatch for Windows — Clean-Room Rust Starter Prompt

在一个**全新、独立的对话**中复制下方提示词，用于以「洁净室（Clean-Room）」方式在工作区 `windows/` 目录从零构建 **HogWatch for Windows (GNU AGPL-3.0 License)**。

---

## 可直接复制的启动提示词

```text
请从零采用「洁净室（Clean-Room）」工程方式，在当前仓库的 `windows/` 目录使用 Rust 构建 **HogWatch for Windows（GNU AGPL-3.0 协议）**。

### 一、唯一规格依据与合规红线（务必严格遵守）
1. **唯一设计输入**：仅阅读仓库 `spec/` 目录下的跨平台契约规格作为产品行为、UI 视觉、持久化、配置与 MCP 协议的唯一依据：
   - `spec/README.md`（9 页导航目录、5 种托盘样式、5-crate 架构与 Windows 原生 API 映射、依赖许可白名单）
   - `spec/theme-tokens.json`（7 套视觉主题 × 深浅色完整色板、几何圆角、阴影、字体与进程热力表公式）
   - `spec/mcp-tools.json`（JSON-RPC 2.0 / MCP `2024-11-05` 10 个只读工具、脱敏规则与 Windows Named Pipe 安全契约）
   - `spec/history-schema.sql`（SQLite WAL 建表 DDL、5 秒聚合、25 秒休眠间隙与 30×24 热力图查询）
   - `spec/settings-schema.json`（`SettingsExportEnvelope` v1 JSON Schema、23 个导出字段、边界钳位与本机保留字段）
2. **协议与商标规范**：本项目源码遵循 **GNU AGPL-3.0**（`Cargo.toml` 设为 `license = "AGPL-3.0-only"`），同时遵守 `TRADEMARKS.md` 对 HogWatch 品牌及小猪图标的约定；一切 Windows 底层实现必须基于 `spec/` 与 **Microsoft Learn 官方 Windows API 文档**独立完成，不直接读取 `Sources/` Swift 源码。
3. **第三方依赖白名单**：为保持整仓授权清晰、避免多份不同 copyleft 协议冲突，所有第三方 Rust crate 仅允许 `MIT`、`Apache-2.0`、`BSD-2-Clause`、`BSD-3-Clause`、`ISC`、`Zlib`、`Unicode-3.0`、`MPL-2.0`（禁止引入 GPL-only 或不兼容第三方 UI 套件如 GPL 授权的 Slint）；在 `windows/deny.toml` 中配置 `cargo-deny` 强门禁。

### 二、第一步先向我确认 UI 技术栈
在初始化 `windows/Cargo.toml` 之前，请先结合我的目标给出推荐并让我确认 UI 方案（二选一）：
- **方案 A：纯 Rust 原生 GUI（`egui`/`eframe` 或 `iced`，MIT/Apache-2.0）** — 单文件可执行、极低内存占用、可直接配合 `DwmSetWindowAttribute` 实现 Windows 11 Mica/Acrylic。
- **方案 B：`Tauri v2`（Rust 后端 + Windows WebView2 前端，MIT/Apache-2.0）** — 最快像素级复刻 `theme-tokens.json` 7 套主题（含 Aurora Glass 径向氛围光斑与透明磨砂）、高密度表格与图表交互。

### 三、架构与分阶段交付路线
确认 UI 方案后，按以下 5-crate Workspace 推进，且**单文件代码严格不超过 500 行**：
- `windows/crates/hogwatch-model`：跨平台核心数据模型、9 页枚举 (`AppPage`)、`SettingsStore`（原子写 + `settings.json.corrupt` 备份 + 4 MiB 导入限制）、`ThemeTokens` 解析与双语 i18n（`zh-Hans` / `en`）。
- `windows/crates/hogwatch-history`：基于 `rusqlite`（`bundled`）与 `spec/history-schema.sql` 的 `HistoryStore`（5s 聚合、25s 间隙记录、30 天保留、`UInt64` 钳位至 `i64::MAX`、WAL checkpoint）。
- `windows/crates/hogwatch-mcp`：`--mcp` stdio JSON-RPC 2.0 服务端、Named Pipe `\\.\pipe\HogWatch-MCP-<USER_SID>`（仅当前用户 SID DACL + `PIPE_REJECT_REMOTE_CLIENTS` + 最大 8 并发 + 5s 超时 + 2 MiB 行上限）、Windows 路径大小写不敏感脱敏器、10 个只读工具。
- `windows/crates/hogwatch-win-sys`：在特征 Trait（`TelemetryProvider` / `ServiceController` / `StartupScanner` / `FileLockInspector` / `ProcessController`）之后实现 Windows 原生采集（`NtQuerySystemInformation`、`GetLogicalProcessorInformationEx` 混合 P/E 核、`GetProcessIoCounters`、`GetProcessHandleCount`、`SetProcessInformation` EcoQoS、DXGI + PDH GPU、IP Helper TCP/UDP、`DeviceIoControl` SMART、Restart Manager 文件占用检测、SCM 服务、注册表/计划任务启动项），并提供跨平台 Mock Provider 以便单元测试可在 macOS/Linux 上离线运行。
- `windows/crates/hogwatch-app`：9 页面主窗口、实时概览条与可折叠右栏 Inspector、5 种系统托盘样式（`tray-icon`）与 `--hidden`、桌面悬浮窗 HUD、全局快捷键与主题切换（默认 `appleVibrancy` + 系统深浅色跟随）。

### 四、验证与交付标准
1. 在开发机先跑通核心 crates：`cargo test -p hogwatch-model -p hogwatch-history -p hogwatch-mcp`（以及 `hogwatch-win-sys` mock tests）全部通过，并在 `cargo check` 与 `cargo clippy --all-targets -- -D warnings` 零警告。
2. 编写测试覆盖：SQLite WAL 建表与 5s 聚合/间隙/热力图查询、`settings-schema.json` 导入导出与边界钳位、MCP 路径脱敏与 2 MiB 超限防护、`heatColor` 分段阈值、9 页导航与快捷键映射。
3. 补充 Windows 11 原生验证清单（`windows` crate 目标 `x86_64-pc-windows-msvc` 编译、`cargo deny check licenses` 验证、真机托盘/EcoQoS/Restart Manager/Named Pipe DACL 验收）。
```
