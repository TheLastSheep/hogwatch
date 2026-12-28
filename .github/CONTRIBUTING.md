# Contributing to HogWatch / 参与贡献

Thank you for helping improve **HogWatch**! Before opening a pull request, please review the project layout and licensing boundaries below.

感谢关注并参与 **HogWatch** 的开源建设！提交 PR 前请了解以下仓库结构与授权规范：

## Repository Structure · 仓库目录结构

- `Sources/` & `Tests/` — Native macOS client written in Swift 6 / SwiftUI / Darwin / Mach / IOKit (`AGPL-3.0-only`).
- `windows/` — Git submodule pointing to [`TheLastSheep/Argus`](https://github.com/TheLastSheep/Argus), a fork of [Ray-lea/Argus](https://github.com/Ray-lea/Argus) (`© 2026 Argus contributors`, Rust + GPUI Kit, `AGPL-3.0-or-later`) serving **Windows 10/11** (`x64`, `ARM64`).
- `linux/` — 5-crate Rust workspace (`egui`/`eframe`, `/proc`, `/sys`, DRM, RAPL, `systemd`, `ksni`) serving **Linux** (`x86_64`, `ARM64`, `AGPL-3.0-only`).
- `spec/` — Shared contract specifications for macOS and Linux (theme tokens, SQLite schema, settings schema, MCP tools).
- `website/` — Static bilingual showcase site deployed to GitHub Pages.
- `scripts/` & `.github/workflows/` — Packaging scripts and multi-platform CI/CD pipelines.

## AGPL-3.0 & Upstream Attribution Policy · 开源许可与上游署名规范

1. **macOS & Linux (`AGPL-3.0-only`)**: Contributions to `Sources/`, `Tests/`, `linux/`, `spec/`, and docs are licensed under GNU AGPL-3.0-only.
2. **Windows Submodule (`AGPL-3.0-or-later`)**: Changes under `windows/` belong in the [`TheLastSheep/Argus`](https://github.com/TheLastSheep/Argus) fork and must preserve upstream `© 2026 Argus contributors` notices, `windows/LICENSE`, and `windows/THIRD-PARTY-NOTICES.txt`.
3. **Permissive Crates Only (`linux/deny.toml`)**: New Rust dependencies under `linux/` must use permissive OSI / public-domain licenses (`MIT`, `Apache-2.0`, `BSD-2-Clause`, `BSD-3-Clause`, `ISC`, `Zlib`, `Unicode-3.0`, `MPL-2.0`, `CC0-1.0`, `Unlicense`). Do not introduce external GPL/LGPL/AGPL crates into `linux/`.
4. **File Size Limit**: Keep source files under `Sources/` and `linux/` modular and concise (`<= 500` lines per file).

## Local Checks · 本地验证命令

```bash
# macOS (requires Xcode 16+ / Swift 6)
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test

# Linux Rust workspace
cd linux
cargo fmt --all -- --check
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace
cargo deny check licenses bans sources

# Windows (Argus fork submodule, requires Node + pinned Rust toolchain on Windows)
git submodule update --init --recursive
cd windows
node scripts/build.mjs --arch x64

# Website scripts
node --check website/scripts/i18n.js website/scripts/interactions.js
```

Please keep PRs focused and include clear reproduction or verification notes.
