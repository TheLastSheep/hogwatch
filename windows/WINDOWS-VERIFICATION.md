# HogWatch for Windows — Native Windows 10 & Windows 11 Verification Checklist

> **Scope**: Native acceptance & QA checklist for the clean-room Windows Rust workspace under `windows/` (`AGPL-3.0-only`).  
> **Prerequisites**: Windows 10 (1507–22H2, 32-bit or 64-bit) or Windows 11 (21H2–24H2) with MSVC Build Tools, Windows 10/11 SDK, Rust MSVC target(s), and `cargo-deny` (`cargo install cargo-deny`).

---

## 0. Supported OS & Architecture Matrix

| OS & Architecture | Rust Target | Support Tier | Graphics / Fallbacks |
|---|---|---|---|
| **Win10 / Win11 64-bit x86 (`x64`)** | `x86_64-pc-windows-msvc` | Tier 1 (Primary) | OpenGL `glow` or `--features wgpu-renderer` (DX12); Win11 22H2+ Mica/Acrylic, Win10 solid fallback |
| **Win10 / Win11 32-bit x86 (`x86` / WOW64)** | `i686-pc-windows-msvc` | Tier 1 | Native 32-bit OS + WOW64 on x64/ARM64; `GetNativeSystemInfo` + WOW6432 `Run32` registry scan |
| **Win10 / Win11 64-bit ARM (`ARM64`)** | `aarch64-pc-windows-msvc` | Tier 2 | Native ARM64; recommend `--features wgpu-renderer` (DX12) when OpenGL compatibility pack is absent |
| **Win11 ARM64EC** | `arm64ec-pc-windows-msvc` | Tier 2 (Optional) | x64-interoperable ARM64 native target |
| **Win10 32-bit ARM (`ARM32`)** | `thumbv7a-pc-windows-msvc` | Tier 3 (Nightly `-Z build-std`) | Windows 10 only (Microsoft dropped ARM32 app support in Win11 24H2); 8-byte aligned Win32 buffers |

### Build All Targets (`windows/scripts/build-all-windows.ps1`)
```powershell
cd windows
.\scripts\build-all-windows.ps1                  # x64 + x86 + ARM64
.\scripts\build-all-windows.ps1 -Wgpu            # DirectX 12 / WARP renderer for ARM or VMs
.\scripts\build-all-windows.ps1 -IncludeArm64EC  # Also build ARM64EC
.\scripts\build-all-windows.ps1 -IncludeArm32    # Optional nightly -Z build-std for Win10 ARM32
```

### Windows 10 Graceful Feature Fallbacks
- **DWM Framing (`dwm.rs` / `compat.rs`)**: Build `>= 22621` applies official dark attr `20` + Mica/Acrylic; `19041..22620` applies attr `20` without transparent backdrop; `17763..19040` uses legacy dark attr `19`; `< 17763` skips dark titlebar/backdrop attributes cleanly (`Ok(())`).
- **EcoQoS (`process_control.rs`)**: Available on Windows 10 `1709+` (build `16299+`) and Windows 11; older Win10 builds return `WinSysError::Unsupported` cleanly instead of crashing.
- **DXGI GPU (`hardware.rs`)**: Tries `IDXGIFactory6::EnumAdapterByGpuPreference` (Win10 `1803+`) and falls back to `IDXGIFactory1::EnumAdapters1` on Win10 `1507–1709` and legacy drivers.

---

## 1. Release Build, Workspace Tests & License Gate

Run from `windows/` in a Developer PowerShell for VS / MSVC shell:

```powershell
rustup target add x86_64-pc-windows-msvc i686-pc-windows-msvc aarch64-pc-windows-msvc
cargo fmt --all -- --check
cargo clippy --workspace --all-targets --target x86_64-pc-windows-msvc -- -D warnings
cargo test --workspace --target x86_64-pc-windows-msvc
cargo build --release --workspace --target x86_64-pc-windows-msvc
cargo deny check licenses
```

### Pass Criteria
- [ ] `cargo check --workspace --target x86_64-pc-windows-msvc` compiles all `#[cfg(windows)]` modules in `hogwatch-win-sys/src/win32/`, `hogwatch-mcp/src/win_pipe*.rs`, and `hogwatch-app/src/` with zero warnings.
- [ ] `cargo build --release --workspace --target x86_64-pc-windows-msvc` produces `windows\target\x86_64-pc-windows-msvc\release\hogwatch-app.exe`.
- [ ] `cargo deny check licenses` passes against `windows/deny.toml` (only permissive OSI third-party licenses; no GPL/Slint/unverified copyleft crates).
- [ ] `windows\crates\hogwatch-app\tests\` unit tests (`cli_and_navigation`, `tray_and_theme`, `runtime_integration`) pass on Windows.

---

## 2. CLI Entrypoints, Single Instance, Tray, Global Hotkey & Desktop HUD

1. **Normal GUI Launch & Single-Instance Mutex**:
   - Launch `hogwatch-app.exe`. Verify main window opens on page `1` (`Processes`).
   - Launch a second `hogwatch-app.exe` in the same user session.
   - Verify second process exits immediately (`HogWatch is already running for this user session.`) via `Local\HogWatch-SingleInstance-<USER_SID>` (`hogwatch_mcp::try_acquire_single_instance`) without spawning a duplicate window or tray icon.
2. **`--hidden` Tray-Only Startup**:
   - Exit HogWatch completely, then run `hogwatch-app.exe --hidden`.
   - Verify no main window appears on launch, while the system tray icon is active and background sampling continues (`background_sample_interval_seconds`).
   - Click tray icon (or select **Show / Hide HogWatch**) and confirm the main window becomes visible and focused.
3. **5 System Tray Styles (`TrayStyle`)**:
   - In **Settings -> Tray Icon Style**, switch through all 5 styles and observe the live notification area icon:
     - [ ] `AppIcon`: Clean-room geometric cyber-hog emblem renders crisply at 100%, 150%, and 200% DPI.
     - [ ] `SparkColumns`: Live 8-bar CPU sparkline + bottom Memory bar updates dynamically.
     - [ ] `RingGauge`: Concentric dual outer (CPU) / inner (Memory) gauge rings track load.
     - [ ] `PercentNumber`: Crisp tabular CPU percentage readout (`0%`–`100`).
     - [ ] `RunningCat`: Animated silhouette advances frames smoothly and visibly speeds up under synthetic CPU load (verify cadence scales monotonically from idle to 100%).
4. **Close-to-Tray, Click Mode & Global Hotkey**:
   - With **Keep in Tray on Close** enabled, click the window `×` button: window hides to tray (`keep_in_menu_bar_on_close`), process keeps running.
   - Switch **Tray Click Mode** (`Popover` vs `Menu`) and verify left-click toggles the window (`Popover`) or opens the tray menu (`Menu`).
   - Press `Ctrl+Shift+H`: toggles main window visibility.
   - Select **Quit HogWatch** from the tray context menu: process exits cleanly (`AppRuntime::shutdown()` stops sampler and Named Pipe server).
5. **Floating Desktop HUD (`hud.rs`)**:
   - Toggle **Desktop Floating HUD** from the top bar or tray **Toggle Desktop HUD**.
   - Verify translucent borderless HUD viewport appears with `always_on_top`, obeys **HUD Opacity** (`0.2..=1.0`), switches between **Compact Mode** and full rows, toggles individual metric rows (`CPU`/`Memory`/`Disk`/`Network`/`GPU`/`Battery`/`Temp & Power`), tints high load using `warning_threshold` / `critical_threshold`, and restores dragged `origin_x`/`origin_y` coordinates across app restart.

---

## 3. Windows 11 DWM Mica/Acrylic & 7 Theme Styles

1. **DWM Attributes (`hogwatch-win-sys/src/win32/dwm.rs`)**:
   - Verify `WindowBackdropController::apply_backdrop` applies `DWMWA_USE_IMMERSIVE_DARK_MODE` and `DWMWA_SYSTEMBACKDROP_TYPE` without error on Windows 11.
   - Switch **Appearance Mode** (`System` / `Dark` / `Light`) and confirm Windows OS Dark/Light toggle propagates when set to `System`.
2. **All 7 Themes (`spec/theme-tokens.json`)**:
   - Switch across `AppleVibrancy`, `ObsidianDeck`, `AuroraGlass`, `CarbonPrecision`, `MaterialTonal`, `SwissEditorial`, and `NeoBrutal` in **Settings** in both Dark and Light modes:
     - [ ] `AppleVibrancy`: top-leading `cpuCyan` wash + translucent card surfaces + `>= 11px` radius + top specular rim.
     - [ ] `AuroraGlass`: 3 radial ambient orbs visible behind translucent cards.
     - [ ] `NeoBrutal`: crisp `2px` high-contrast borders + hard `[3, 3]` zero-blur offset shadows.
     - [ ] `SwissEditorial`: strict `0px` square geometry and zero shadow.
     - [ ] `MaterialTonal`: `>= 15px` tonal cards and zero shadow.
     - [ ] System CJK (`Microsoft YaHei` / `msyh.ttc`, `Segoe UI`) and monospace (`CascadiaMono.ttf`) glyphs render without tofu boxes (`□`).

---

## 4. Telemetry Accuracy & Control Actions (`hogwatch-win-sys`)

1. **Processes & Control (`Processes` page, `Ctrl+1`, `Ctrl+F`)**:
   - Verify live process list, category filter (`Application`/`Background`/`System`), column sort, and `heat_color` tinted CPU/Memory cells.
   - Launch a benign test target (`notepad.exe`):
     - [ ] **Efficiency Mode (EcoQoS)**: Toggle EcoQoS on `notepad.exe`. Confirm `SetProcessInformation(ProcessPowerThrottling)` succeeds and verify EcoQoS leaf icon appears in Windows Task Manager **Details/Processes**.
     - [ ] **Priority Class (`SetPriorityClass`)**: Change Nice band (`Idle (15)` / `Below (5)` / `Normal (0)` / `Above (-5)` / `High (-15)`) and verify matching Windows Base Priority in Task Manager / Process Explorer.
     - [ ] **Suspend / Resume (`NtSuspendProcess` / `NtResumeProcess`)**: Suspend `notepad.exe`, verify UI becomes unresponsive and state shows `Suspended`, then Resume and verify responsiveness returns.
     - [ ] **Terminate (`TerminateProcess`)**: Click **End Process**, confirm modal guard (`confirm_process_termination`), and verify `notepad.exe` terminates cleanly.
   - Verify protected kernel PIDs (`0` / `4`) cleanly surface `AccessDenied` banner rather than crashing.
2. **Hybrid P/E Core Topology, GPU, SMART Disks, Network & Battery (`Performance` page, `Ctrl+2`)**:
   - On hybrid Intel/AMD/ARM64 hardware, verify P-Core vs E-Core counts and per-logical-core utilization grid (`GetLogicalProcessorInformationEx` + PDH), plus optional **Show Kernel CPU Overlay** curve.
   - Verify **DXGI / PDH GPU**: discrete/integrated adapter names, dedicated & shared VRAM (`IDXGIAdapter3::QueryVideoMemoryInfo`), and GPU Engine utilization% match Windows Task Manager Performance tab.
   - Verify **Storage & NVMe SMART (`DeviceIoControl`)**: run an elevated shell if needed for raw physical drive SMART queries; verify `IOCTL_DISK_PERFORMANCE` throughput/IOPS/latency and `IOCTL_STORAGE_QUERY_PROPERTY` model, bus type (`NVMe`), temperature, health%, power-on hours, and mounted NTFS volumes (`GetDiskFreeSpaceExW`).
   - Verify **Network & Battery**: Ethernet/Wi-Fi link speed, Rx/Tx counters (`GetIfTable2`), IP/MAC metadata, and laptop battery status/charge%/power draw (`GetSystemPowerStatus` / `CallNtPowerInformation` / `IOCTL_BATTERY_QUERY_INFORMATION`).
3. **History Persistence (`History` page, `Ctrl+3`)**:
   - Confirm `%LOCALAPPDATA%\HogWatch\history.sqlite` + `-wal` / `-shm` files exist.
   - Let HogWatch run > 30s, put PC to sleep (or pause sampling > 25s if debugging), wake, and verify a recording gap (`>= 25s`) appears shaded on the timeseries plot and in `snapshot_at` gap indicator.
   - Test all 19 `HistoryMetricKind` metrics, 30×24 hourly heatmap tooltips, top historical processes, anomaly list click-to-jump, **Prune Expired Now**, and **Clear History**.
4. **Network Sockets (`Ctrl+4`), SCM Services (`Ctrl+5`), Startup (`Ctrl+6`)**:
   - **Network**: Verify `TCP`/`TCP6`/`UDP`/`UDP6` sockets (`GetExtendedTcpTable` / `GetExtendedUdpTable`) and all 12 `SocketState` filters.
   - **Services**: Filter Running/Stopped/Disabled/Error SCM services; test **Start Service** / **Stop Service** on a safe user-controllable test service (e.g., `Spooler` in elevated session) and verify non-elevated permission errors surface gracefully in the banner.
   - **Startup**: Inspect entries across `HKCU\Run`, `HKLM\Run`, Startup Folders, Scheduled Tasks (`ITaskService`), and AppX Startup Tasks. Create a temporary `HKCU\...\Run` entry pointing to a non-existent `.exe` and verify HogWatch marks `Missing Binary` (`targetExists == false`). Toggle Enable/Disable and verify `StartupApproved\Run` persistence.
5. **Restart Manager File Lock Inspector & Process Rules (`Components` page, `Ctrl+7`)**:
   - Open an exclusive file handle in PowerShell/Word/Notepad++ on a temporary file (e.g., `$env:TEMP\locktest.txt`), enter or drag-and-drop that path into **File Lock Inspector**, click **Check File Locks**, verify `RmStartSession` / `RmGetList` identifies the locking PID/app, and test **Terminate** + re-check clears the lock.
   - Add an automation rule (`Name` = `notepad.exe`, `Target Nice` = `10`, `EcoQoS` = `On`), click **Apply Enabled Rules Now** (or launch a new `notepad.exe`), and verify rule auto-application updates priority & EcoQoS within one sample interval.
6. **Settings Persistence & Corrupt Recovery (`Settings` page, `Ctrl+8`)**:
   - Corrupt `%LOCALAPPDATA%\HogWatch\settings.json` intentionally (`"{broken"`), launch `hogwatch-app.exe`, and confirm UI banner reports backup at `settings.json.corrupt` with defaults restored.
   - Export `SettingsExportEnvelope` v1 JSON, modify portable fields, import back, and confirm all 6 machine-local fields (`historyFolder`, `launchAtLogin`, `aiAccessEnabled`, `windowFrame`, `desktopHud.originX`, `desktopHud.originY`) remain preserved.

---

## 5. Named Pipe Security (DACL / Non-Admin Isolation) & MCP Stdio Bridge

1. **Enable Local MCP AI Access**:
   - In **Settings**, toggle **Allow Local MCP Read-Only Access** (`aiAccessEnabled = true`).
   - Verify IPC badge switches to **IPC Active** showing `\\.\pipe\HogWatch-MCP-<YOUR_USER_SID>`.
2. **Verify User-Only DACL & Remote Client Rejection**:
   - Confirm pipe exists and inspect its security descriptor with Sysinternals `accesschk.exe` (or PowerShell `.GetAccessControl()`):
     ```powershell
     $sid = [System.Security.Principal.WindowsIdentity]::GetCurrent().User.Value
     $pipePath = "\\.\pipe\HogWatch-MCP-$sid"
     # Sysinternals AccessChk (run as current user):
     accesschk.exe -v $pipePath
     # Or via .NET ACL inspection on pipe handle:
     [System.IO.Pipes.NamedPipeClientStream]::new(".", "HogWatch-MCP-$sid", [System.IO.Pipes.PipeDirection]::InOut).Dispose()
     ```
   - Expected ACL (`D:P(A;;GRGW;;;<USER_SID>)`):
     - [ ] ONLY `<YOUR_USER_SID>` has `GENERIC_READ | GENERIC_WRITE`.
     - [ ] `Everyone`, `BUILTIN\Users`, and `NT AUTHORITY\Authenticated Users` have **NO** ACEs.
   - **Cross-User Isolation Test**:
     - Create or log into a second standard (non-admin) Windows user account (`TestUser2`) on the same machine while HogWatch runs under User 1.
     - Under `TestUser2`, attempt to connect to User 1's pipe `\\.\pipe\HogWatch-MCP-<USER1_SID>` (or run `hogwatch-app.exe --mcp` as `TestUser2`).
     - [ ] Connection MUST fail with `Access Denied` (`ERROR_ACCESS_DENIED`) or `Not Running` (`ERROR_FILE_NOT_FOUND` for `TestUser2`'s own SID).
3. **MCP Stdio JSON-RPC 2.0 End-to-End Check (`hogwatch-app.exe --mcp`)**:
   - Toggle `aiAccessEnabled = false` first, pipe a `tools/call` (`system_overview`), and verify error matches `Local MCP bridge is disabled in HogWatch Settings (AI Access).`
   - Re-enable `aiAccessEnabled = true` and test newline-delimited JSON-RPC 2.0 calls over stdin/stdout:
     ```powershell
     @"
     {"jsonrpc":"2.0","id":1,"method":"initialize","params":{"protocolVersion":"2024-11-05","clientInfo":{"name":"win-qa"}}}
     {"jsonrpc":"2.0","id":2,"method":"notifications/initialized"}
     {"jsonrpc":"2.0","id":3,"method":"tools/list"}
     {"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"system_overview","arguments":{}}}
     {"jsonrpc":"2.0","id":5,"method":"tools/call","params":{"name":"query_processes","arguments":{"limit":10}}}
     {"jsonrpc":"2.0","id":6,"method":"tools/call","params":{"name":"windows_services","arguments":{"onlyRunning":true,"limit":10}}}
     {"jsonrpc":"2.0","id":7,"method":"tools/call","params":{"name":"login_and_startup_items","arguments":{"limit":10}}}
     {"jsonrpc":"2.0","id":8,"method":"tools/call","params":{"name":"history_catalog","arguments":{}}}
     "@ | .\windows\target\x86_64-pc-windows-msvc\release\hogwatch-app.exe --mcp
     ```
   - Verify:
     - [ ] `initialize` returns `protocolVersion: "2024-11-05"`, `tools/list` returns 10 tools (`windows_services` alias present on Windows).
     - [ ] `tools/call` responses redact `%USERPROFILE%` -> `~` / `~\...`, omit command lines, usernames/SIDs, IP/MAC addresses, and hardware serial numbers (`spec/mcp-tools.json`).
     - [ ] Oversized JSON line (`> 2 MiB`) returns `-32600 Request exceeds maximum line size`.
