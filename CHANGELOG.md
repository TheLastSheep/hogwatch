# Changelog

All notable changes to **HogWatch** are documented in this file.

The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

---

## [Unreleased]

### Added
- **Automated Homebrew Tap sync**: Added `update-homebrew-tap` job to [`.github/workflows/release.yml`](.github/workflows/release.yml) using a scoped write Deploy Key (`HOMEBREW_TAP_DEPLOY_KEY`) to verify release URLs and update `TheLastSheep/homebrew-tap` (`Casks/hogwatch.rb`) automatically on stable releases.
- **Automated macOS Developer ID signing & Apple notarization**: Updated [`.github/workflows/release.yml`](.github/workflows/release.yml) (`build-macos`) to import the Developer ID Application certificate into an ephemeral keychain, sign with hardened runtime + timestamp, submit to Apple Notary Service (`notarytool`), staple the ticket, verify via `spctl`, and archive after stapling (with graceful ad-hoc fallback when signing secrets are absent).

### Changed
- **Windows backend switched to [`TheLastSheep/Argus`](https://github.com/TheLastSheep/Argus) fork submodule (`windows/`)**: Derived from [Ray-lea/Argus](https://github.com/Ray-lea/Argus) (`© 2026 Argus contributors`, `GNU AGPL-3.0-or-later`, Rust + GPUI Kit, `x64` & `ARM64`). Removed Windows `x86` (32-bit) CI/release matrix entry and `spec/windows-cleanroom-prompt.md`.
- **Relocated Linux Rust workspace to `linux/`**: Moved the existing 5-crate `egui`/`eframe` workspace from `windows/` to `linux/` (`AGPL-3.0-only`) and updated `linux-ci.yml`, `release.yml`, READMEs, website, and docs accordingly.

### Removed
- **Retired legacy self-built Windows distribution**: Deleted `hogwatch-windows-x86_64.exe`, `hogwatch-windows-i686.exe`, and `hogwatch-windows-aarch64.exe` from `v1.0.0` and `v0.1.0` releases (regenerated `SHA256SUMS.txt` with macOS & Linux checksums), withdrew Winget PR `microsoft/winget-pkgs#512759`, and removed/archived `TheLastSheep/scoop-bucket`.
- **Stripped unused Win32/Named Pipe code from `linux/`**: Deleted `win32/`, `win_pipe*.rs`, `win32_live_tests.rs`, `win_pipe_tests.rs`, `build.rs`, and `hogwatch.exe.manifest`, along with `windows` and `raw-window-handle` Cargo dependencies and `#[cfg(windows)]` branches.

---

## [1.0.0] - 2026-12-16

### Added
- **Unified `v1.0.0` GA Release across 7 desktop targets**:
  - `macOS 14+` Apple Silicon (`HogWatch-macos-arm64.zip`) and Intel x64 (`HogWatch-macos-x86_64.zip`).
  - `Windows 10/11` x64 (`hogwatch-windows-x86_64.exe`), 32-bit / WOW64 (`hogwatch-windows-i686.exe`), and ARM64 (`hogwatch-windows-aarch64.exe`).
  - `Linux` x86_64 (`hogwatch-linux-x86_64.tar.gz`) and ARM64 (`hogwatch-linux-aarch64.tar.gz`).
- **`--arch` matrix flag** in [`scripts/build-app.sh`](scripts/build-app.sh) (`arm64`, `x86_64`, `universal`) and automated 7-target GitHub Releases workflow ([`.github/workflows/release.yml`](.github/workflows/release.yml)).
- **8-Language README showcase** (`English`, `简体中文`, `繁體中文`, `日本語`, `한국어`, `Español`, `Deutsch`, `Français`) with dark/light-adaptive SVG badges.
- **Spatial Aurora showcase website** hosted on GitHub Pages (`https://thelastsheep.github.io/hogwatch/`), complete with `robots.txt`, `sitemap.xml`, `llms.txt`, bilingual static pages, JSON-LD structured data, and OpenGraph social card.
- **Community & Governance docs**: `CONTRIBUTING.md`, `SECURITY.md`, `PRIVACY.md`, and GitHub Issue Forms.

### Changed
- Aligned `SERVER_VERSION` in `hogwatch-mcp`, `spec/mcp-tools.json`, Windows manifest, DMG/App scripts, and Sparkle `appcast.xml` to `1.0.0`.

---

## [0.1.0] - 2026-12-16

### Added
- **macOS Native App (`Sources/`)**: Swift 6 + SwiftUI + Darwin / Mach / `libproc` / IOKit telemetry, P/E core pulse, IOHID thermals, AGX GPU, `launchd` governance, 5 tray styles (including Running Cat), desktop HUD, and 7 UI themes.
- **Windows Clean-Room Rust Workspace (`windows/`)**: Ground-up implementation from `spec/` using `egui`/`eframe`, `NtQuerySystemInformation`, hybrid P/E core topology, DXGI + PDH, Restart Manager file-lock lookup, SCM services, `EcoQoS`, optional `wgpu-renderer`, and `cargo-deny` license policy gate (`x64`, `x86`, `ARM64`, `ARM64EC`).
- **Linux Native Rust Backend (`windows/crates/hogwatch-win-sys/src/linux/`)**: `/proc`, `/sys`, `cpu_capacity`, DRM GPU, RAPL package power, `libc::statvfs`, `getifaddrs`, `systemd` services, XDG `.desktop` / `crontab` startup items, `/proc/<pid>/fd` & `maps` lock lookup, and pure-Rust `ksni` D-Bus tray.
- **30-Day SQLite WAL History (`hogwatch-history`)**: 5-second rollups, 25-second sleep-gap detection, and 30×24 activity heatmaps.
- **Local Read-Only AI MCP (`hogwatch-mcp`)**: 10 read-only JSON-RPC 2.0 / MCP `2024-11-05` tools over `0600` Unix socket (macOS/Linux) or user-SID DACL Named Pipe (Windows) with automatic redaction.
