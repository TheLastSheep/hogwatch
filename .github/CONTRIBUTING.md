# Contributing to HogWatch / 参与贡献

Thank you for helping improve **HogWatch**! Before opening a pull request, please review the project layout and engineering boundaries below.

感谢关注并参与 **HogWatch** 的开源建设！提交 PR 前请了解以下仓库结构与工程规范：

## Repository Structure · 仓库目录结构

- `Sources/` & `Tests/` — Native macOS client written in Swift 6 / SwiftUI / Darwin / Mach / IOKit.
- `windows/` — **Clean-Room** Rust 5-crate workspace serving **Windows 10/11** (`x64`, `x86`, `ARM64`, `ARM64EC`) and **Linux** (`x86_64`, `ARM64`).
- `spec/` — Shared cross-platform contract specifications (theme tokens, SQLite schema, settings schema, MCP tools).
- `website/` — Static bilingual showcase site deployed to GitHub Pages.
- `scripts/` & `.github/workflows/` — Packaging scripts and multi-platform CI/CD pipelines.

## Clean-Room & Licensing Policy · 洁净室与许可红线

1. **License (`AGPL-3.0-only`)**: All contributions are licensed under GNU AGPL-3.0-only.
2. **Clean-Room Boundary (`windows/`)**: Code under `windows/` must rely **only** on `spec/` and official Microsoft/Linux documentation. Never copy code or inspect macOS `Sources/` implementations while working on `windows/`.
3. **Permissive Crates Only (`windows/deny.toml`)**: New Rust dependencies must use permissive OSI / public-domain licenses (`MIT`, `Apache-2.0`, `BSD-2-Clause`, `BSD-3-Clause`, `ISC`, `Zlib`, `Unicode-3.0`, `MPL-2.0`, `CC0-1.0`, `Unlicense`). Do not introduce external GPL/LGPL/AGPL crates.
4. **File Size Limit**: Keep source files modular and concise (`<= 500` lines per file, enforced in Windows CI).

## Local Checks · 本地验证命令

```bash
# macOS (requires Xcode 16+ / Swift 6)
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test

# Windows & Linux Rust workspace
cd windows
cargo fmt --all -- --check
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace
cargo deny check licenses bans sources

# Website scripts
node --check website/scripts/i18n.js website/scripts/interactions.js
```

Please keep PRs focused and include clear reproduction or verification notes.
