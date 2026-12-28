<div align="center">

<img src="../website/assets/app-icon.png" width="104" height="104" alt="HogWatch ロゴ">

# HogWatch

**高密度リアルタイム・クロスプラットフォームシステムモニター · macOS · Windows 10/11 · Linux**

<p align="center">
  <a href="../README.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/languages/en-inactive-dark.svg"><img src="../docs/images/languages/en-inactive-light.svg" alt="English" height="32"></picture></a>
  <a href="README.zh-CN.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/languages/zh-CN-inactive-dark.svg"><img src="../docs/images/languages/zh-CN-inactive-light.svg" alt="简体中文" height="32"></picture></a>
  <a href="README.zh-TW.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/languages/zh-TW-inactive-dark.svg"><img src="../docs/images/languages/zh-TW-inactive-light.svg" alt="繁體中文" height="32"></picture></a>
  <a href="#hogwatch"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/languages/ja-active-dark.svg"><img src="../docs/images/languages/ja-active-light.svg" alt="日本語" height="32"></picture></a>
  <br>
  <a href="README.ko.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/languages/ko-inactive-dark.svg"><img src="../docs/images/languages/ko-inactive-light.svg" alt="한국어" height="32"></picture></a>
  <a href="README.es.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/languages/es-inactive-dark.svg"><img src="../docs/images/languages/es-inactive-light.svg" alt="Español" height="32"></picture></a>
  <a href="README.de.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/languages/de-inactive-dark.svg"><img src="../docs/images/languages/de-inactive-light.svg" alt="Deutsch" height="32"></picture></a>
  <a href="README.fr.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/languages/fr-inactive-dark.svg"><img src="../docs/images/languages/fr-inactive-light.svg" alt="Français" height="32"></picture></a>
</p>

<a href="https://thelastsheep.github.io/hogwatch/"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/website/ja-dark.svg"><img src="../docs/images/website/ja-light.svg" alt="公式サイト＆インタラクティブ体験" height="40"></picture></a>

[![最新リリース](https://img.shields.io/github/v/release/TheLastSheep/hogwatch?include_prereleases&sort=semver&label=%E3%83%AA%E3%83%AA%E3%83%BC%E3%82%B9&color=2f80ed)](https://github.com/TheLastSheep/hogwatch/releases)
[![ダウンロード数](https://img.shields.io/github/downloads/TheLastSheep/hogwatch/total?label=%E3%83%80%E3%82%A6%E3%83%B3%E3%83%AD%E3%83%BC%E3%83%89&color=2ea44f)](https://github.com/TheLastSheep/hogwatch/releases)
[![対応OS](https://img.shields.io/badge/%E5%AF%BE%E5%BF%9COS-macOS%20%C2%B7%20Win%2010%2F11%20%C2%B7%20Linux-0ea5e9)](#download)
[![ライセンス](https://img.shields.io/badge/%E3%83%A9%E3%82%A4%E3%82%BB%E3%83%B3%E3%82%B9-AGPL--3.0--only-A42E2B?logo=gnu&logoColor=white)](../LICENSE)
[![Windows CI](https://github.com/TheLastSheep/hogwatch/actions/workflows/windows-ci.yml/badge.svg)](https://github.com/TheLastSheep/hogwatch/actions/workflows/windows-ci.yml)
[![Linux CI](https://github.com/TheLastSheep/hogwatch/actions/workflows/linux-ci.yml/badge.svg)](https://github.com/TheLastSheep/hogwatch/actions/workflows/linux-ci.yml)

[主な機能](#features) · [比較](#comparison) · [7 テーマ](#themes) · [ダウンロード](#download) · [ショートカット](#shortcuts) · [ビルド方法](#build) · [AI MCP](#mcp)

</div>

<br>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../website/assets/screens/processes-dark.png">
  <img src="../website/assets/screens/processes-light.png" alt="HogWatch プロセス監視画面（ライト/ダーク自動追従＆リアルタイムヒートマップ配色）">
</picture>

<br>

**HogWatch** は、macOS・Windows・Linux 向けのネイティブシステム監視＆診断ワークベンチです。macOS 版（[`Sources/`](../Sources)）は Swift 6 + SwiftUI で Darwin / Mach / `libproc` / IOKit を直接呼び出し（`AGPL-3.0-only`）、Windows 10/11 版（[`windows/`](../windows)、Git サブモジュール → [`TheLastSheep/Argus`](https://github.com/TheLastSheep/Argus)）は [Ray-lea/Argus](https://github.com/Ray-lea/Argus)（`© 2026 Argus contributors`、`GNU AGPL-3.0-or-later`、Rust + GPUI Kit）をベースに統合、Linux 版（[`linux/`](../linux)）は [`spec/`](../spec/README.md) に基づき Rust + `egui`/`eframe` で実装しています（`AGPL-3.0-only`）。すべてテレメトリーゼロです。

<a id="comparison"></a>

## ⚡ 標準タスクマネージャーとの比較

| 比較項目 | HogWatch | OS 標準タスクマネージャー / アクティビティモニタ |
| --- | --- | --- |
| **対応 OS** | macOS + Windows 10/11 (`x64`/`ARM64`) + Linux (`x86_64`/`ARM64`) | 単一 OS 専用 |
| **履歴記録** | SQLite WAL により 5 秒ごとに集計保存（30 日保持・スリープギャップ・30×24 ヒートマップ） | 直近数十秒のグラフのみ表示、終了で消去 |
| **ハイブリッドコア＆センサー** | P/E コア識別、パッケージ消費電力、CPU 温度、GPU VRAM、ディスクボリューム | OS によっては P/E コア区別や温度・消費電力を非表示 |
| **高度な診断ツール** | ファイルドロップによるロック検出、TCP/UDP ソケット一覧、60 秒プロセス別グラフ | リソースモニターや `lsof` / `netstat` 等の別ツールが必要 |
| **テーマ＆常駐 UI** | ライト/ダーク対応 7 テーマ、5 種のシステムトレイ（走る猫含む）、透過 HUD | 外観固定でフローティング HUD やアニメ付きトレイは非搭載 |
| **AI MCP 連携** | 初期オフのローカル読み取り専用 `--mcp`（パス/IP/MAC/SID を自動マスク） | ネイティブ AI 読み取り専用インターフェースなし |

<a id="features"></a>

## ✨ 主な機能

<table>
<tr>
<td width="50%" valign="top">
<b>🧩 プロセス管理＆ヒートマップ</b><br>
アプリ別グループ / ツリー / フラットの 3 ビューとヒートマップセル配色を搭載。60 秒スパークラインやハンドル・メモリリーク兆候を確認でき、終了 / 一時停止＆再開 / 優先度変更 / 省電力モード（macOS <code>PRIO_DARWIN_BG</code>、Windows <code>EcoQoS</code>、Linux <code>nice</code> + <code>SCHED_BATCH</code>）に対応します。
</td>
<td width="50%" valign="top">
<b>📊 パフォーマンス＆P/E コアトポロジ</b><br>
Performance (P) / Efficiency (E) コアごとの負荷、動作周波数、消費電力、温度、メモリ構成バー、ディスク I/O とボリューム容量、ネットワーク帯域（<code>B/s</code> / <code>bps</code>）、GPU、バッテリー健全度をリアルタイム描画します。
</td>
</tr>
<tr>
<td width="50%" valign="top">
<b>🕰️ 30 日間 SQLite 履歴分析</b><br>
SQLite WAL エンジンで 5 秒間隔のスナップショットと 25 秒以上のスリープギャップを 30 日分保持。過去の任意の時点をクリックして当時もっとも負荷の高かったプロセスと 30×24 時間帯ヒートマップを振り返れます。
</td>
<td width="50%" valign="top">
<b>🔍 ファイルロック検出＆接続監査</b><br>
削除できないファイルをウィンドウへドロップすると、<code>libproc</code> / Windows Restart Manager / <code>/proc/&lt;pid&gt;/fd</code> 経由でロック元プロセスを即座に特定。TCP/UDP/IPv6 接続一覧もポート・PID で絞り込めます。
</td>
</tr>
<tr>
<td width="50%" valign="top">
<b>🛠️ サービス＆スタートアップ管理</b><br>
macOS <code>launchd</code>、Windows <code>SCM</code> サービス＆タスクスケジューラ、Linux <code>systemd</code>・XDG <code>.desktop</code>・<code>crontab</code> を単一画面から安全に起動・停止・有効化・無効化できます。
</td>
<td width="50%" valign="top">
<b>🐱 5 種のトレイ＆デスクトップ HUD</b><br>
数値バッジ、ミニ棒グラフ、CPU 使用率に応じて走る猫アニメーションなど 5 種類のトレイ表示を選択可能。<code>--hidden</code> 常駐起動、透過フローティング HUD、<kbd>Ctrl</kbd>+<kbd>Shift</kbd>+<kbd>H</kbd> / <kbd>⌃⌥⎋</kbd> グローバル呼び出しに対応します。
</td>
</tr>
</table>

<a id="mcp"></a>

<details>
<summary><b>🤖 AI クライアントへの HogWatch 追加（ローカル読み取り専用 AI MCP · 展開する）</b></summary>

<br>

設定画面の **AI アクセス** を有効化すると、`--mcp`（標準入出力またはローカル専用 IPC：macOS/Linux は `0600` Unix ソケット、Windows は現ユーザー SID DACL + `PIPE_REJECT_REMOTE_CLIENTS` 名前付きパイプ）経由で MCP クライアントと接続できます：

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

- **macOS パス**：`/Applications/HogWatch.app/Contents/MacOS/HogWatch`
- **Windows パス**：`C:\\Program Files\\HogWatch\\hogwatch-app.exe`
- **10 個の読み取り専用ツール**：`system_overview`, `query_processes`, `inspect_process`, `history_catalog`, `history_timeseries`, `history_anomalies`, `history_top_processes`, `history_snapshot_at`, `launchd_services`, `login_and_startup_items`。
- **プライバシー保護**：CLI 引数の機密値、ユーザーパス（`/Users/<user>`, `/home/<user>`, `C:\Users\<user>`）、IP/MAC、SID、シリアル番号、開いているファイル一覧を自動マスクします。MCP は完全に読み取り専用であり、プロセス終了や設定変更は行えません。

</details>

<a id="themes"></a>

## 🎨 7 つの UI テーマギャラリー

[`spec/theme-tokens.json`](../spec/theme-tokens.json) により配色・角丸・影・ヒートマップ階調を一元管理し、全 7 テーマがライト / ダークに完全対応しています：

<table>
<tr>
<td width="50%" valign="top"><img src="../website/assets/screens/processes-light.png" alt="Obsidian Deck Light"><br><b>Obsidian Deck · ライト</b> — 高コントラストな精密テーブルと洗練された余白</td>
<td width="50%" valign="top"><img src="../website/assets/screens/theme-apple-vibrancy-dark.png" alt="Apple Vibrancy"><br><b>Apple Vibrancy</b> — ネイティブな半透明レイヤーとシアン系アンビエントグロウ</td>
</tr>
<tr>
<td width="50%" valign="top"><img src="../website/assets/screens/theme-aurora-glass-dark.png" alt="Aurora Glass"><br><b>Aurora Glass</b> — 3 層の放射オーブを背面に配したガラスモーフィズム</td>
<td width="50%" valign="top"><img src="../website/assets/screens/theme-carbon-dark.png" alt="Carbon Precision"><br><b>Carbon Precision</b> — 低グレアなチャコール調とシャープな 1px 境界線</td>
</tr>
<tr>
<td width="50%" valign="top"><img src="../website/assets/screens/theme-material-light.png" alt="Material Tonal"><br><b>Material Tonal</b> — ドロップシャドウに頼らない階層表現とピル型操作部</td>
<td width="50%" valign="top"><img src="../website/assets/screens/theme-swiss-light.png" alt="Swiss Editorial"><br><b>Swiss Editorial</b> — 直角の紙面グリッド、ヘアライン罫線、抑制された配色</td>
</tr>
<tr>
<td width="50%" valign="top"><img src="../website/assets/screens/theme-neobrutal-light.png" alt="Neo-Brutalism"><br><b>Neo-Brutalism</b> — 高彩度カラー、太黒枠、ハードオフセットシャドウ</td>
<td width="50%" valign="top"><img src="../website/assets/screens/theme-settings-gallery-dark.png" alt="Settings Gallery"><br><b>設定テーマギャラリー</b> — 7 テーマの即時切替と JSON エクスポート / インポート</td>
</tr>
</table>

<a id="download"></a>

## 📦 ダウンロード＆対応プラットフォーム

[GitHub Releases](https://github.com/TheLastSheep/hogwatch/releases/latest) から各 OS 向けビルド済みバイナリと `SHA256SUMS.txt` を入手できるほか、[公式ウェブサイト](https://thelastsheep.github.io/hogwatch/) でもインタラクティブデモを体験できます。

**パッケージマネージャーでインストール（macOS）：**

```bash
# macOS (Apple Silicon & Intel · Homebrew)
brew install --cask thelastsheep/tap/hogwatch
```

> **Windows 10/11（`x64` & `ARM64`）：** 旧版の独自 Windows ビルド（`v1.0.0`）は廃止・アーカイブされました。Windows 版は [Ray-lea/Argus](https://github.com/Ray-lea/Argus) のフォークである [`windows/`](../windows) サブモジュール（[`TheLastSheep/Argus`](https://github.com/TheLastSheep/Argus)）をご利用ください。

| プラットフォーム | ターゲット | ソースディレクトリ | スタック＆対応詳細 |
| --- | --- | --- | --- |
| **macOS 14+** (Apple Silicon & Intel) | `arm64`, `x86_64` | [`Sources/`](../Sources) | SwiftUI + Mach / IOKit / `libproc`、P/E コア、`launchd`、`PRIO_DARWIN_BG`（`AGPL-3.0-only`） |
| **Windows 10/11 64-bit (`x64`)** | `x86_64-pc-windows-msvc` | [`windows/`](../windows) | [Ray-lea/Argus](https://github.com/Ray-lea/Argus) 派生（`TheLastSheep/Argus`、Rust + GPUI Kit、`AGPL-3.0-or-later`） |
| **Windows 10/11 `ARM64`** | `aarch64-pc-windows-msvc` | [`windows/`](../windows) | [Ray-lea/Argus](https://github.com/Ray-lea/Argus) 派生（`TheLastSheep/Argus`、Rust + GPUI Kit、`AGPL-3.0-or-later`） |
| **Linux (`x86_64`)** | `x86_64-unknown-linux-gnu` | [`linux/`](../linux) | X11 / Wayland、`egui`/`eframe`、`/proc`・`/sys`、DRM GPU、RAPL、`systemd`、`ksni` トレイ（`AGPL-3.0-only`） |
| **Linux `ARM64`** | `aarch64-unknown-linux-gnu` | [`linux/`](../linux) | Raspberry Pi / ARM サーバーの `cpu_capacity` big.LITTLE ネイティブ対応（`AGPL-3.0-only`） |

<a id="shortcuts"></a>

## 🔑 ショートカット

| 操作 | macOS | Windows & Linux |
| --- | --- | --- |
| 9 ページ切り替え | <kbd>⌘</kbd>+<kbd>1</kbd> … <kbd>⌘</kbd>+<kbd>9</kbd> | <kbd>Ctrl</kbd>+<kbd>1</kbd> … <kbd>Ctrl</kbd>+<kbd>9</kbd> |
| 前 / 次のページ | <kbd>⌃</kbd>+<kbd>⇧</kbd>+<kbd>Tab</kbd> / <kbd>⌃</kbd>+<kbd>Tab</kbd> | <kbd>Ctrl</kbd>+<kbd>Shift</kbd>+<kbd>Tab</kbd> / <kbd>Ctrl</kbd>+<kbd>Tab</kbd> |
| グローバル表示 / 非表示 | <kbd>⌃</kbd>+<kbd>⌥</kbd>+<kbd>⎋</kbd> | <kbd>Ctrl</kbd>+<kbd>Shift</kbd>+<kbd>H</kbd> |
| 検索フォーカス / 新規タスク実行 | <kbd>⌘</kbd>+<kbd>F</kbd> / <kbd>⌘</kbd>+<kbd>N</kbd> | <kbd>Ctrl</kbd>+<kbd>F</kbd> / <kbd>Ctrl</kbd>+<kbd>N</kbd> |
| 通常終了 / 強制終了 | <kbd>⌘</kbd>+<kbd>⌫</kbd> / <kbd>⇧</kbd>+<kbd>⌘</kbd>+<kbd>⌫</kbd> | <kbd>Delete</kbd> / <kbd>Shift</kbd>+<kbd>Delete</kbd> |
| ソート停止 / シートを閉じる | 長押し <kbd>⌥</kbd> / <kbd>Esc</kbd> | 長押し <kbd>Alt</kbd> / <kbd>Esc</kbd> |

<a id="build"></a>

## 🔧 ソースからのビルド方法

### 1. macOS（Xcode 16+ / Swift 6 / macOS 14+）

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test
bash scripts/build-app.sh
open dist/HogWatch.app
```

### 2. Windows 10 / 11（Argus フォーク・サブモジュール · Rust + GPUI Kit）

```powershell
git submodule update --init --recursive
cd windows
node scripts/build.mjs --arch x64       # または --arch arm64 / --installer
```

### 3. Linux（X11 / Wayland、Ubuntu / Debian / Arch 等）

```bash
cd linux
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace
cargo build --release -p hogwatch-app
./target/release/hogwatch-app --hidden
```

> リポジトリ構成：[`Sources/`](../Sources) & [`Tests/`](../Tests)（macOS SwiftUI アプリ）、[`windows/`](../windows)（`TheLastSheep/Argus` サブモジュール、[Ray-lea/Argus](https://github.com/Ray-lea/Argus) 派生、`AGPL-3.0-or-later`）、[`linux/`](../linux)（Linux 用 5 クレート Rust ワークスペース、`AGPL-3.0-only`）、[`spec/`](../spec)（macOS / Linux 共通仕様）、[`website/`](../website)（静的紹介サイト）、[`.github/workflows/`](../.github/workflows)（CI & リリース）。

## 🙏 謝辞と使用技術

| 技術スタック / 参考プロジェクト | 役割 |
| --- | --- |
| [Swift / SwiftUI](https://developer.apple.com/) | macOS ネイティブ UI および Darwin Mach / IOKit / `libproc` 収集 |
| [egui / eframe](https://github.com/emilk/egui) | Linux 版（`linux/`）高フレームレート IMGUI 描画エンジン |
| [windows-rs](https://github.com/microsoft/windows-rs) & [libc](https://github.com/rust-lang/libc) | ネイティブ OS バインディング（`windows/` Argus フォーク・`linux/` `/proc`） |
| [rusqlite](https://github.com/rusqlite/rusqlite) & [tray-icon](https://github.com/tauri-apps/tray-icon) (`ksni`) | 組込み SQLite WAL 30 日履歴エンジン＆ピュア Rust Linux D-Bus トレイ |
| [cargo-deny](https://github.com/EmbarkStudios/cargo-deny) | [`linux/deny.toml`](../linux/deny.toml) による Linux 依存クレートライセンス検査 |
| [Ray-lea/Argus](https://github.com/Ray-lea/Argus) | Windows 版上流実装（`windows/` サブモジュール、`© 2026 Argus contributors`、`AGPL-3.0-or-later`、Rust + GPUI Kit） |

## ⭐ Star トレンド

HogWatch が日々のシステム監視に役立ちましたら、GitHub で Star ⭐ をお付けいただけますと幸いです：

<a href="https://www.star-history.com/#TheLastSheep/hogwatch&Date">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/svg?repos=TheLastSheep/hogwatch&type=Date&theme=dark">
    <img src="https://api.star-history.com/svg?repos=TheLastSheep/hogwatch&type=Date" alt="HogWatch Star History">
  </picture>
</a>

## 📄 ライセンスと商標

HogWatch の macOS 版（`Sources/`）と Linux 版（`linux/`）は [GNU Affero General Public License v3.0 (`AGPL-3.0-only`)](../LICENSE) で無料公開されており、テレメトリーはゼロです。Windows 版（`windows/` サブモジュール → [`TheLastSheep/Argus`](https://github.com/TheLastSheep/Argus)）は [Ray-lea/Argus](https://github.com/Ray-lea/Argus)（`© 2026 Argus contributors`）をベースにしており、上流の [`GNU AGPL-3.0-or-later`](../windows/LICENSE) および [`THIRD-PARTY-NOTICES.txt`](../windows/THIRD-PARTY-NOTICES.txt) を継承します。ブランド名とマスコットに関する規約は [TRADEMARKS.md](../TRADEMARKS.md) をご覧ください。

<div align="center">
<br>
<sub>HogWatch · Cross-Platform Native System Monitor · Copyright © 2026 HogWatch Authors</sub>
</div>
