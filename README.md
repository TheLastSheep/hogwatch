<div align="center">

<img src="website/assets/app-icon.png" width="104" height="104" alt="HogWatch Logo">

# HogWatch

**Zero-Electron Native System Monitor &amp; Task Manager Alternative · macOS · Windows 10/11 · Linux**

<p align="center">
  <a href="#hogwatch"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/languages/en-active-dark.svg"><img src="docs/images/languages/en-active-light.svg" alt="English" height="32"></picture></a>
  <a href="readme/README.zh-CN.md"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/languages/zh-CN-inactive-dark.svg"><img src="docs/images/languages/zh-CN-inactive-light.svg" alt="简体中文" height="32"></picture></a>
  <a href="readme/README.zh-TW.md"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/languages/zh-TW-inactive-dark.svg"><img src="docs/images/languages/zh-TW-inactive-light.svg" alt="繁體中文" height="32"></picture></a>
  <a href="readme/README.ja.md"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/languages/ja-inactive-dark.svg"><img src="docs/images/languages/ja-inactive-light.svg" alt="日本語" height="32"></picture></a>
  <br>
  <a href="readme/README.ko.md"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/languages/ko-inactive-dark.svg"><img src="docs/images/languages/ko-inactive-light.svg" alt="한국어" height="32"></picture></a>
  <a href="readme/README.es.md"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/languages/es-inactive-dark.svg"><img src="docs/images/languages/es-inactive-light.svg" alt="Español" height="32"></picture></a>
  <a href="readme/README.de.md"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/languages/de-inactive-dark.svg"><img src="docs/images/languages/de-inactive-light.svg" alt="Deutsch" height="32"></picture></a>
  <a href="readme/README.fr.md"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/languages/fr-inactive-dark.svg"><img src="docs/images/languages/fr-inactive-light.svg" alt="Français" height="32"></picture></a>
</p>

<a href="https://thelastsheep.github.io/hogwatch/"><picture><source media="(prefers-color-scheme: dark)" srcset="docs/images/website/en-dark.svg"><img src="docs/images/website/en-light.svg" alt="Website & Interactive Demo" height="40"></picture></a>

[![Latest Release](https://img.shields.io/github/v/release/TheLastSheep/hogwatch?include_prereleases&sort=semver&label=Release&color=2f80ed)](https://github.com/TheLastSheep/hogwatch/releases)
[![Downloads](https://img.shields.io/github/downloads/TheLastSheep/hogwatch/total?label=Downloads&color=2ea44f)](https://github.com/TheLastSheep/hogwatch/releases)
[![Platforms](https://img.shields.io/badge/Platforms-macOS%20%C2%B7%20Win%2010%2F11%20%C2%B7%20Linux-0ea5e9)](#download)
[![License](https://img.shields.io/badge/License-AGPL--3.0--only-A42E2B?logo=gnu&logoColor=white)](LICENSE)
[![Windows CI](https://github.com/TheLastSheep/hogwatch/actions/workflows/windows-ci.yml/badge.svg)](https://github.com/TheLastSheep/hogwatch/actions/workflows/windows-ci.yml)
[![Linux CI](https://github.com/TheLastSheep/hogwatch/actions/workflows/linux-ci.yml/badge.svg)](https://github.com/TheLastSheep/hogwatch/actions/workflows/linux-ci.yml)

[Features](#features) · [Comparison](#comparison) · [7 Themes](#themes) · [Download](#download) · [Shortcuts](#shortcuts) · [Build](#build) · [AI MCP](#mcp) · [Privacy](PRIVACY.md)

</div>

<br>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="website/assets/screens/processes-dark.png">
  <img src="website/assets/screens/processes-light.png" alt="HogWatch Processes view featuring dark/light auto adaptation and real-time heatmap shading">
</picture>

<br>

**HogWatch** is a free, open-source, zero-Electron **Activity Monitor, Windows Task Manager, and desktop `htop`/`btop` alternative**: macOS ([`Sources/`](Sources)) uses Swift 6 + SwiftUI talking directly to Darwin / Mach / `libproc` / IOKit (`AGPL-3.0-only`); Windows 10/11 ([`windows/`](windows), Git submodule → [`TheLastSheep/Argus`](https://github.com/TheLastSheep/Argus)) is derived from [Ray-lea/Argus](https://github.com/Ray-lea/Argus) (`© 2026 Argus contributors`, `GNU AGPL-3.0-or-later`, Rust + GPUI Kit); and Linux ([`linux/`](linux)) is a native Rust + `egui`/`eframe` workspace built against [`spec/`](spec/README.md) (`AGPL-3.0-only`). All three share zero telemetry ([Privacy Policy](PRIVACY.md)).

<a id="comparison"></a>

## ⚡ Compared with Built-in Task Managers

| Capability | HogWatch | Built-in Task Manager / Activity Monitor |
| --- | --- | --- |
| **OS Coverage** | macOS + Windows 10/11 (`x64`/`ARM64`) + Linux (`x86_64`/`ARM64`) | Tied to a single operating system |
| **Telemetry History** | SQLite WAL 5s rollups, 30-day retention, sleep-gap markers & 30×24 heatmaps | Only shows ~60s live sparklines; history disappears on restart |
| **Hybrid Core & Sensors** | P/E core breakdowns, package watts, CPU thermals, GPU VRAM & volume stats | Limited per-core efficiency grouping, power, or disk health metrics |
| **Diagnostics & Locks** | Drag-and-drop file-lock inspector, live TCP/UDP sockets, 60s per-process curves | Requires separate tools (`Resource Monitor`, `lsof`, `netstat`) |
| **Themes & Ambient HUD** | 7 dark/light themes, 5 tray styles (incl. Running Cat), floating translucent HUD | Fixed OS chrome without customizable HUDs or animated tray modes |
| **AI MCP Integration** | Opt-in local read-only `--mcp` server with strict path/IP/SID redaction | No native read-only AI inspection protocol |

<a id="features"></a>

## ✨ Features

<table>
<tr>
<td width="50%" valign="top">
<b>🧩 Processes &amp; Heatmap Views</b><br>
Switch cleanly between Grouped-by-App, Process Tree, and Flat lists with heatmap cell shading, 60-second per-process sparklines, and leak flags. Supports Terminate, Suspend/Resume, Priority, and Eco Mode (macOS <code>PRIO_DARWIN_BG</code>, Windows <code>EcoQoS</code>, Linux <code>nice</code> + <code>SCHED_BATCH</code>).
</td>
<td width="50%" valign="top">
<b>📊 Performance &amp; Hybrid P/E Topology</b><br>
Visualizes per-core loads split into Performance (P-Core) and Efficiency (E-Core) clusters alongside clock speed, package wattage, core thermals, memory composition bars, disk throughput &amp; volumes, network rates (<code>B/s</code> / <code>bps</code>), GPUs, and battery health.
</td>
</tr>
<tr>
<td width="50%" valign="top">
<b>🕰️ 30-Day SQLite History &amp; Heatmaps</b><br>
Records 5-second aggregated snapshots in SQLite WAL mode with automatic 25-second sleep-gap markers and 30-day retention. Click any historical timestamp to inspect peak resource consumers and 30×24 activity heatmaps.
</td>
<td width="50%" valign="top">
<b>🔍 File Lock Inspector &amp; Sockets</b><br>
Drop any locked file or folder into the window to identify holding processes in seconds via <code>libproc</code>, Windows Restart Manager, or <code>/proc/&lt;pid&gt;/fd</code> &amp; <code>maps</code>. Inspect live TCP/UDP/IPv6 sockets filtered by port or PID.
</td>
</tr>
<tr>
<td width="50%" valign="top">
<b>🛠️ System Services &amp; Startup</b><br>
Manages native macOS <code>launchd</code> agents, Windows <code>SCM</code> services / <code>Run</code> registry / Scheduled Tasks, and Linux <code>systemd</code> / XDG <code>.desktop</code> / <code>crontab</code> startup items inside one unified workflow.
</td>
<td width="50%" valign="top">
<b>🐱 5 Tray Styles &amp; Desktop HUD</b><br>
Choose from numeric percentage, mini bar charts, animated Running Cat (speed scales with CPU%), and more, with <code>--hidden</code> background startup, floating translucent desktop HUD, and global <kbd>Ctrl</kbd>+<kbd>Shift</kbd>+<kbd>H</kbd> / <kbd>⌃⌥⎋</kbd> toggle.
</td>
</tr>
</table>

<a id="mcp"></a>

<details>
<summary><b>🤖 Connect HogWatch to AI Clients (Local Read-Only AI MCP · Expand)</b></summary>

<br>

Toggle **AI Access** in Settings, then register `--mcp` with your MCP client (macOS & Linux bind `0600` local Unix sockets; Windows creates a current-user SID DACL Named Pipe with `PIPE_REJECT_REMOTE_CLIENTS`):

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

- **macOS binary path**: `/Applications/HogWatch.app/Contents/MacOS/HogWatch`
- **Windows binary path**: `C:\\Program Files\\HogWatch\\hogwatch-app.exe`
- **10 Read-Only Tools**: `system_overview`, `query_processes`, `inspect_process`, `history_catalog`, `history_timeseries`, `history_anomalies`, `history_top_processes`, `history_snapshot_at`, `launchd_services`, `login_and_startup_items`.
- **Privacy Redaction Contract**: Redacts CLI secrets, usernames (`/Users/<user>`, `/home/<user>`, `C:\Users\<user>`), IP/MAC addresses, SIDs, hardware serials, and open file lists. Read-only by design—AI clients can never kill processes or modify settings.

</details>

<a id="themes"></a>

## 🎨 7 UI Themes Gallery

Driven by [`spec/theme-tokens.json`](spec/theme-tokens.json) for consistent palettes, corner radii, elevation, and heatmap scales in both Light and Dark appearances:

<table>
<tr>
<td width="50%" valign="top"><img src="website/assets/screens/processes-light.png" alt="Obsidian Deck Light"><br><b>Obsidian Deck · Light</b> — Crisp contrast, compact numeric tables, balanced breathing room</td>
<td width="50%" valign="top"><img src="website/assets/screens/theme-apple-vibrancy-dark.png" alt="Apple Vibrancy"><br><b>Apple Vibrancy</b> — Native translucent depth with a subtle cyan corner wash</td>
</tr>
<tr>
<td width="50%" valign="top"><img src="website/assets/screens/theme-aurora-glass-dark.png" alt="Aurora Glass"><br><b>Aurora Glass</b> — Three radial ambient orbs layered beneath frosted cards</td>
<td width="50%" valign="top"><img src="website/assets/screens/theme-carbon-dark.png" alt="Carbon Precision"><br><b>Carbon Precision</b> — Warm charcoal low-glare surfaces with sharp 1px borders</td>
</tr>
<tr>
<td width="50%" valign="top"><img src="website/assets/screens/theme-material-light.png" alt="Material Tonal"><br><b>Material Tonal</b> — Shadowless tonal surface elevation with pill controls</td>
<td width="50%" valign="top"><img src="website/assets/screens/theme-swiss-light.png" alt="Swiss Editorial"><br><b>Swiss Editorial</b> — Paper-like flatness, hairline grids, and restrained accents</td>
</tr>
<tr>
<td width="50%" valign="top"><img src="website/assets/screens/theme-neobrutal-light.png" alt="Neo-Brutalism"><br><b>Neo-Brutalism</b> — High-saturation contrast, thick ink borders, hard drop shadows</td>
<td width="50%" valign="top"><img src="website/assets/screens/theme-settings-gallery-dark.png" alt="Settings Gallery"><br><b>Settings Gallery</b> — Live 7-theme preview cards plus JSON export/import</td>
</tr>
</table>

<a id="download"></a>

## 📦 Download & Supported Platforms

Download pre-built binaries and `SHA256SUMS.txt` from [GitHub Releases](https://github.com/TheLastSheep/hogwatch/releases/latest), or explore interactive demos on the [Official Website](https://thelastsheep.github.io/hogwatch/).

**Package Manager (macOS):**

```bash
# macOS (Apple Silicon & Intel via Homebrew)
brew install --cask thelastsheep/tap/hogwatch
```

> **Windows 10/11 (`x64` & `ARM64`):** Legacy standalone Windows builds (`v1.0.0`) have been retired. Windows now tracks our fork of [Ray-lea/Argus](https://github.com/Ray-lea/Argus) at [`windows/`](windows) ([`TheLastSheep/Argus`](https://github.com/TheLastSheep/Argus)).

| Platform | Target | Source Dir | Stack & OS Support |
| --- | --- | --- | --- |
| **macOS 14+** (Apple Silicon & Intel) | `arm64`, `x86_64` | [`Sources/`](Sources) | SwiftUI + Mach / IOKit / `libproc`, P/E cores, `launchd`, `PRIO_DARWIN_BG` (`AGPL-3.0-only`) |
| **Windows 10/11 64-bit (`x64`)** | `x86_64-pc-windows-msvc` | [`windows/`](windows) | Derived from [Ray-lea/Argus](https://github.com/Ray-lea/Argus) (`TheLastSheep/Argus`, Rust + GPUI Kit, `AGPL-3.0-or-later`) |
| **Windows 10/11 `ARM64`** | `aarch64-pc-windows-msvc` | [`windows/`](windows) | Derived from [Ray-lea/Argus](https://github.com/Ray-lea/Argus) (`TheLastSheep/Argus`, Rust + GPUI Kit, `AGPL-3.0-or-later`) |
| **Linux (`x86_64`)** | `x86_64-unknown-linux-gnu` | [`linux/`](linux) | X11 / Wayland, `egui`/`eframe`, `/proc` & `/sys`, DRM GPU, RAPL, `systemd`, `ksni` tray (`AGPL-3.0-only`) |
| **Linux `ARM64`** | `aarch64-unknown-linux-gnu` | [`linux/`](linux) | Raspberry Pi / ARM servers with native `cpu_capacity` big.LITTLE detection (`AGPL-3.0-only`) |

<a id="shortcuts"></a>

## 🔑 Keyboard Shortcuts

| Action | macOS | Windows & Linux |
| --- | --- | --- |
| Switch 9 Pages | <kbd>⌘</kbd>+<kbd>1</kbd> … <kbd>⌘</kbd>+<kbd>9</kbd> | <kbd>Ctrl</kbd>+<kbd>1</kbd> … <kbd>Ctrl</kbd>+<kbd>9</kbd> |
| Previous / Next Page | <kbd>⌃</kbd>+<kbd>⇧</kbd>+<kbd>Tab</kbd> / <kbd>⌃</kbd>+<kbd>Tab</kbd> | <kbd>Ctrl</kbd>+<kbd>Shift</kbd>+<kbd>Tab</kbd> / <kbd>Ctrl</kbd>+<kbd>Tab</kbd> |
| Global Show / Hide Window | <kbd>⌃</kbd>+<kbd>⌥</kbd>+<kbd>⎋</kbd> | <kbd>Ctrl</kbd>+<kbd>Shift</kbd>+<kbd>H</kbd> |
| Focus Search / Run New Task | <kbd>⌘</kbd>+<kbd>F</kbd> / <kbd>⌘</kbd>+<kbd>N</kbd> | <kbd>Ctrl</kbd>+<kbd>F</kbd> / <kbd>Ctrl</kbd>+<kbd>N</kbd> |
| Gentle / Force Quit Process | <kbd>⌘</kbd>+<kbd>⌫</kbd> / <kbd>⇧</kbd>+<kbd>⌘</kbd>+<kbd>⌫</kbd> | <kbd>Delete</kbd> / <kbd>Shift</kbd>+<kbd>Delete</kbd> |
| Freeze Sort / Dismiss Sheet | Hold <kbd>⌥</kbd> / <kbd>Esc</kbd> | Hold <kbd>Alt</kbd> / <kbd>Esc</kbd> |

<a id="build"></a>

## 🔧 Build from Source

### 1. macOS (Xcode 16+ / Swift 6 / macOS 14+)

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test
bash scripts/build-app.sh
open dist/HogWatch.app
```

### 2. Windows 10 / 11 (Argus Fork Submodule · Rust + GPUI Kit)

```powershell
git submodule update --init --recursive
cd windows
node scripts/build.mjs --arch x64       # or --arch arm64 / --installer
```

### 3. Linux (X11 / Wayland, Ubuntu / Debian / Arch)

```bash
cd linux
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace
cargo build --release -p hogwatch-app
./target/release/hogwatch-app --hidden
```

> Repository map: [`Sources/`](Sources) & [`Tests/`](Tests) (macOS SwiftUI app), [`windows/`](windows) (`TheLastSheep/Argus` Git submodule derived from [Ray-lea/Argus](https://github.com/Ray-lea/Argus), `AGPL-3.0-or-later`), [`linux/`](linux) (5-crate Rust workspace for Linux, `AGPL-3.0-only`), [`spec/`](spec) (shared macOS/Linux contracts), [`website/`](website) (static showcase), [`.github/workflows/`](.github/workflows) (CI & releases), [`CHANGELOG.md`](CHANGELOG.md), and [`PRIVACY.md`](PRIVACY.md).

## 🙏 Acknowledgements & Stack

| Component / Inspiration | Role |
| --- | --- |
| [Swift / SwiftUI](https://developer.apple.com/) | Native macOS UI plus Darwin Mach / IOKit / `libproc` collectors |
| [egui / eframe](https://github.com/emilk/egui) | High-FPS immediate-mode GUI for Linux (`linux/`) |
| [windows-rs](https://github.com/microsoft/windows-rs) & [libc](https://github.com/rust-lang/libc) | Native OS bindings (`windows/` Argus fork & `linux/` `/proc`·`statvfs`·`getifaddrs`) |
| [rusqlite](https://github.com/rusqlite/rusqlite) & [tray-icon](https://github.com/tauri-apps/tray-icon) (`ksni`) | Embedded 30-day SQLite WAL history engine & pure-Rust Linux D-Bus tray |
| [cargo-deny](https://github.com/EmbarkStudios/cargo-deny) | Automated Linux license policy gate via [`linux/deny.toml`](linux/deny.toml) |
| [Ray-lea/Argus](https://github.com/Ray-lea/Argus) | Upstream Windows implementation (`windows/` submodule, `© 2026 Argus contributors`, `AGPL-3.0-or-later`, Rust + GPUI Kit) |

## ⭐ Star History

If HogWatch helps keep your systems fast and transparent, consider giving it a Star ⭐:

<a href="https://www.star-history.com/#TheLastSheep/hogwatch&Date">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/svg?repos=TheLastSheep/hogwatch&type=Date&theme=dark">
    <img src="https://api.star-history.com/svg?repos=TheLastSheep/hogwatch&type=Date" alt="HogWatch Star History">
  </picture>
</a>

## 📄 License & Trademarks

HogWatch macOS (`Sources/`) and Linux (`linux/`) are free and open-source software licensed under [GNU Affero General Public License v3.0 (`AGPL-3.0-only`)](LICENSE)—zero paywalls, zero telemetry ([`PRIVACY.md`](PRIVACY.md)). The Windows edition (`windows/`, submodule → [`TheLastSheep/Argus`](https://github.com/TheLastSheep/Argus)) is derived from [Ray-lea/Argus](https://github.com/Ray-lea/Argus) (`© 2026 Argus contributors`) and retains its upstream [`GNU AGPL-3.0-or-later`](windows/LICENSE) license and [`THIRD-PARTY-NOTICES.txt`](windows/THIRD-PARTY-NOTICES.txt). Release notes are in [`CHANGELOG.md`](CHANGELOG.md); name and mascot guidelines are documented in [TRADEMARKS.md](TRADEMARKS.md).

<div align="center">
<br>
<sub>HogWatch · Cross-Platform Native System Monitor · Copyright © 2026 HogWatch Authors</sub>
</div>
