# HogWatch Cross-Platform Contract Specifications

**HogWatch** is a high-density, real-time system monitor and performance diagnostic workbench (GNU AGPL-3.0 licensed; see [../LICENSE](../LICENSE) and [../TRADEMARKS.md](../TRADEMARKS.md)).  
This `spec/` directory defines the platform-neutral data, UI theme, telemetry persistence, settings portability, and read-only local MCP contracts so any desktop target (macOS SwiftUI, Windows Rust, etc.) can implement consistent behavior using native OS APIs.

## Specification Index

| Artifact | Purpose |
|---|---|
| [theme-tokens.json](theme-tokens.json) | 7 visual themes (Dark/Light palettes, geometry rules, shadows, typography, heatmap tint formula) |
| [mcp-tools.json](mcp-tools.json) | JSON-RPC 2.0 / MCP `2024-11-05` contract, 10 read-only tools, redaction rules, local IPC security |
| [history-schema.sql](history-schema.sql) | SQLite WAL schema (`history_frames`, `history_processes`, `history_gaps`), aggregation & heatmap queries |
| [settings-schema.json](settings-schema.json) | JSON Schema (Draft 2020-12) for `SettingsExportEnvelope` v1, bounds, and machine-local exclusions |

---

## 9-Page Navigation Catalog (`AppPage`)

All implementations expose these 9 pages in exact order (`1`–`9`), addressable via `Cmd+1`..`Cmd+9` on macOS and `Ctrl+1`..`Ctrl+9` on Windows, with `Cmd+F` / `Ctrl+F` bound to the page's contextual search bar:

| # | Page ID | Group | Starts on Launch | Search Target (`searchTarget`) | Auto Overview Strip | Inspector Pane | macOS SF Symbol |
|---|---|---|---|---|---|---|---|
| 1 | `processes` | Primary | `true` | `processes` | `true` | `true` | `list.bullet.rectangle` |
| 2 | `performance` | Primary | `false` | `none` | `true` | `false` | `waveform.path.ecg` |
| 3 | `history` | Primary | `false` | `history` | `false` | `true` | `clock.arrow.circlepath` |
| 4 | `network` | Primary | `false` | `connections` | `true` | `true` | `network` |
| 5 | `services` | Primary | `false` | `services` | `true` | `true` | `gearshape.2` |
| 6 | `startup` | Primary | `false` | `startupItems` | `true` | `true` | `bolt.circle` |
| 7 | `components` | Utility | `false` | `none` | `false` | `false` | `square.grid.2x2` |
| 8 | `settings` | Utility | `false` | `none` | `false` | `false` | `slider.horizontal.3` |
| 9 | `about` | Utility | `false` | `none` | `false` | `false` | `info.circle` |

---

## Tray Styles, Desktop HUD & CLI Entrypoints

- **5 Tray Icon Styles (`TrayStyle`)**:
  1. `appIcon` — Static HogWatch emblem (`16×16` / DPI-aware template/monochrome tray icon).
  2. `sparkColumns` (default) — Compact multi-bar CPU / Memory live sparkline columns.
  3. `ringGauge` — Dual circular gauge (CPU outer ring + Memory inner ring).
  4. `percentNumber` — Crisp tabular CPU percentage readout (`tabular-nums`).
  5. `runningCat` — Animated running silhouette whose frame cadence scales monotonically with live CPU load.
- **Desktop HUD (`DesktopHudConfig`)**: Optional floating translucent mini-monitor (`enabled`, `alwaysOnTop`, `compactMode`, `opacity` in `0.2..1.0` default `0.88`, toggles for CPU/Memory/Disk/Network/GPU/Battery, machine-local `originX`/`originY`).
- **Standard CLI Flags**:
  - `--hidden`: Launch minimized directly to the system tray without opening the main window.
  - `--mcp`: Run the newline-delimited JSON-RPC 2.0 MCP server over `stdin`/`stdout`, forwarding `tools/call` to the running GUI instance over the user-scoped local IPC channel.

---

## Linux Rust Workspace Layout (`linux/`)

The Linux edition lives under `linux/` (the Windows edition now uses the [`TheLastSheep/Argus`](https://github.com/TheLastSheep/Argus) fork of [Ray-lea/Argus](https://github.com/Ray-lea/Argus) mounted as a Git submodule under `windows/`, `GNU AGPL-3.0-or-later`):

```text
linux/
├── Cargo.toml                      # Workspace root (resolver = "2", license = "AGPL-3.0-only")
├── deny.toml                       # cargo-deny license & advisory policy
└── crates/
    ├── hogwatch-model/             # Shared cross-platform structs, settings schema, theme token loader
    ├── hogwatch-history/           # SQLite WAL HistoryStore, 5s aggregator, gap tracker, heatmap/anomaly queries
    ├── hogwatch-mcp/               # JSON-RPC 2.0 stdio + AF_UNIX bridge, privacy redactor, 10 MCP tools
    ├── hogwatch-win-sys/           # Platform backend traits + Linux /proc, /sys, DRM, RAPL, systemd collectors
    └── hogwatch-app/               # Desktop UI (9 pages, 7 themes, 5 tray styles, Desktop HUD, i18n)
```

---

## Windows Official API Mapping (Microsoft Learn)

Every collector and control action in `hogwatch-win-sys` MUST be authored from official Microsoft Learn documentation:

| Capability Domain | Official Windows APIs / Facilities |
|---|---|
| Processes & System CPU/Mem | `NtQuerySystemInformation` (`SystemProcessInformation`), `GetSystemTimes`, `GlobalMemoryStatusEx`, `QueryFullProcessImageNameW`, `GetProcessMemoryInfo` (`PROCESS_MEMORY_COUNTERS_EX`), `GetProcessIoCounters`, `GetProcessHandleCount` |
| Hybrid P/E Core Topology | `GetLogicalProcessorInformationEx` (`RelationProcessorCore`, `EfficiencyClass`, `RelationNumaNode`, `RelationProcessorPackage`), `PDH` (`\Processor Information(*)\...`) |
| Process Control | `TerminateProcess` (with elevation/UIA confirmation parity), `NtSuspendProcess` / `NtResumeProcess` (or safe thread-snapshot suspend/resume), `SetPriorityClass`, `SetProcessInformation` (`ProcessPowerThrottling` / `PROCESS_POWER_THROTTLING_EXECUTION_SPEED` EcoQoS Efficiency Mode) |
| Disks & Physical Storage | `DeviceIoControl` (`IOCTL_DISK_PERFORMANCE`, `IOCTL_STORAGE_QUERY_PROPERTY` for SMART/temperature/bus type), `GetDiskFreeSpaceExW`, `GetLogicalDriveStringsW` / `GetVolumeInformationW` |
| Network Interfaces & Sockets | IP Helper API: `GetIfTable2`, `GetIpInterfaceTable`, `GetExtendedTcpTable` (`TCP_TABLE_OWNER_PID_ALL`, IPv4/IPv6), `GetExtendedUdpTable` (`UDP_TABLE_OWNER_PID`, IPv4/IPv6) |
| File Lock Inspector | Windows Restart Manager: `RmStartSession`, `RmRegisterResources`, `RmGetList`, `RmEndSession` |
| GPU & Video Memory | `DXGI` (`IDXGIFactory6::EnumAdapterByGpuPreference`, `IDXGIAdapter3::QueryVideoMemoryInfo`), `PDH` (`GPU Engine`, `GPU Adapter Memory`) |
| Power & Battery | `GetSystemPowerStatus`, `CallNtPowerInformation` (`SystemBatteryState`), `SetupDiGetClassDevsW` + `IOCTL_BATTERY_QUERY_INFORMATION` |
| Services (SCM) | `OpenSCManagerW`, `EnumServicesStatusExW`, `QueryServiceConfigW`, `QueryServiceStatusEx`, `StartServiceW`, `ControlService` (`SERVICE_CONTROL_STOP`) |
| Startup Items | Registry `HKCU`/`HKLM\Software\Microsoft\Windows\CurrentVersion\Run` & `RunOnce` (+ `Explorer\StartupApproved\*`), `%APPDATA%` & `%ProgramData%` Startup folders, Task Scheduler COM (`ITaskService`), AppX startup tasks |
| Window Vibrancy & Framing | Windows 11 DWM: `DwmSetWindowAttribute` (`DWMWA_SYSTEMBACKDROP_TYPE` for Mica / Acrylic, `DWMWA_USE_IMMERSIVE_DARK_MODE`) |

---

## Rust Dependency License Policy & Redlines

HogWatch is distributed under **GNU AGPL-3.0** (`license = "AGPL-3.0-only"`), with brand & mascot rights reserved in [../TRADEMARKS.md](../TRADEMARKS.md). To keep dependency licensing clean and avoid multi-copyleft friction, all third-party Rust crates in `windows/Cargo.lock` SHOULD remain permissively licensed and verified via `cargo deny check licenses`:

- **Allowed Third-Party Crate Licenses**: `MIT`, `Apache-2.0`, `BSD-2-Clause`, `BSD-3-Clause`, `ISC`, `Zlib`, `Unicode-3.0`, `MPL-2.0` (only unmodified or properly disclosed).
- **Forbidden Third-Party Crate Licenses**: `GPL-2.0`, `GPL-3.0`, `AGPL-3.0`, `LGPL-*`, `SSPL-*`, or unverified proprietary crates. (HogWatch's own workspace crates carry `AGPL-3.0-only`, so exclude workspace packages or include `AGPL-3.0-only` only for workspace members in `deny.toml` so `cargo deny check licenses` still rejects third-party copyleft crates.)
  - **UI Toolkit Redline**: Do **NOT** use Slint under GPLv3 licensing. Choose a strictly permissive stack such as `eframe`/`egui` (`MIT`/`Apache-2.0`), `iced` (`MIT`), or `Tauri v2` (`MIT`/`Apache-2.0`, WebView2 on Windows).
- **Recommended MIT/Apache-2.0 Crates**:
  - `windows` / `windows-sys` (`MIT OR Apache-2.0`) — official Microsoft Rust projections
  - `rusqlite` (`MIT`, with `bundled` feature) — SQLite WAL matching `history-schema.sql`
  - `serde` + `serde_json` (`MIT OR Apache-2.0`) — JSON-RPC 2.0 & `settings-schema.json`
  - `tokio` (`MIT`) — async Named Pipe server & timers
  - `tray-icon` + `muda` + `global-hotkey` (`MIT OR Apache-2.0`) — Tauri ecosystem tray/hotkey crates
  - `directories` (`MIT OR Apache-2.0`) — `%LOCALAPPDATA%` discovery
  - `chrono` / `time` (`MIT OR Apache-2.0`) — RFC 3339 / ISO 8601 timestamps
  - `uuid` (`MIT OR Apache-2.0`) — `ProcessRule` UUIDs
