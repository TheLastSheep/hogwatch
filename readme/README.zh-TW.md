<div align="center">

<img src="../website/assets/app-icon.png" width="104" height="104" alt="HogWatch 標誌">

# HogWatch

**高密度即時跨平台系統監視與效能診斷工作台 · macOS · Windows 10/11 · Linux**

<p align="center">
  <a href="../README.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/languages/en-inactive-dark.svg"><img src="../docs/images/languages/en-inactive-light.svg" alt="English" height="32"></picture></a>
  <a href="README.zh-CN.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/languages/zh-CN-inactive-dark.svg"><img src="../docs/images/languages/zh-CN-inactive-light.svg" alt="简体中文" height="32"></picture></a>
  <a href="#hogwatch"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/languages/zh-TW-active-dark.svg"><img src="../docs/images/languages/zh-TW-active-light.svg" alt="繁體中文" height="32"></picture></a>
  <a href="README.ja.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/languages/ja-inactive-dark.svg"><img src="../docs/images/languages/ja-inactive-light.svg" alt="日本語" height="32"></picture></a>
  <br>
  <a href="README.ko.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/languages/ko-inactive-dark.svg"><img src="../docs/images/languages/ko-inactive-light.svg" alt="한국어" height="32"></picture></a>
  <a href="README.es.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/languages/es-inactive-dark.svg"><img src="../docs/images/languages/es-inactive-light.svg" alt="Español" height="32"></picture></a>
  <a href="README.de.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/languages/de-inactive-dark.svg"><img src="../docs/images/languages/de-inactive-light.svg" alt="Deutsch" height="32"></picture></a>
  <a href="README.fr.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/languages/fr-inactive-dark.svg"><img src="../docs/images/languages/fr-inactive-light.svg" alt="Français" height="32"></picture></a>
</p>

<a href="https://thelastsheep.github.io/hogwatch/"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/website/zh-TW-dark.svg"><img src="../docs/images/website/zh-TW-light.svg" alt="造訪官網 & 線上互動體驗" height="40"></picture></a>

[![最新版本](https://img.shields.io/github/v/release/TheLastSheep/hogwatch?include_prereleases&sort=semver&label=%E6%9C%80%E6%96%B0%E7%89%88%E6%9C%AC&color=2f80ed)](https://github.com/TheLastSheep/hogwatch/releases)
[![下載次數](https://img.shields.io/github/downloads/TheLastSheep/hogwatch/total?label=%E4%B8%8B%E8%BC%89%E6%AC%A1%E6%95%B8&color=2ea44f)](https://github.com/TheLastSheep/hogwatch/releases)
[![平台](https://img.shields.io/badge/%E5%B9%B3%E5%8F%B0-macOS%20%C2%B7%20Win%2010%2F11%20%C2%B7%20Linux-0ea5e9)](#download)
[![授權條款](https://img.shields.io/badge/%E6%8E%88%E6%AC%8A%E6%A2%9D%E6%AC%BE-AGPL--3.0--only-A42E2B?logo=gnu&logoColor=white)](../LICENSE)
[![Windows CI](https://github.com/TheLastSheep/hogwatch/actions/workflows/windows-ci.yml/badge.svg)](https://github.com/TheLastSheep/hogwatch/actions/workflows/windows-ci.yml)
[![Linux CI](https://github.com/TheLastSheep/hogwatch/actions/workflows/linux-ci.yml/badge.svg)](https://github.com/TheLastSheep/hogwatch/actions/workflows/linux-ci.yml)

[特色](#features) · [對比](#comparison) · [7 套主題](#themes) · [下載](#download) · [快捷鍵](#shortcuts) · [從原始碼建置](#build) · [AI MCP](#mcp)

</div>

<br>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../website/assets/screens/processes-dark.png">
  <img src="../website/assets/screens/processes-light.png" alt="HogWatch 處理程序主畫面，支援深淺色自動適配與即時熱圖著色">
</picture>

<br>

**HogWatch** 是面向 macOS、Windows 與 Linux 的零 Electron 原生系統監視與效能診斷工作台：macOS 端（[`Sources/`](../Sources)）以 Swift 6 + SwiftUI 直連 Darwin / Mach / `libproc` / IOKit（`AGPL-3.0-only`）；Windows 10/11 端（[`windows/`](../windows)，Git 子模組 → [`TheLastSheep/Argus`](https://github.com/TheLastSheep/Argus)）基於 [Ray-lea/Argus](https://github.com/Ray-lea/Argus)（`© 2026 Argus contributors`，`GNU AGPL-3.0-or-later`，Rust + GPUI Kit）衍生整合；Linux 端（[`linux/`](../linux)）依據 [`spec/`](../spec/README.md) 使用 Rust + `egui`/`eframe` 建置（`AGPL-3.0-only`）。三端皆零遙測回傳。

<a id="comparison"></a>

## ⚡ 與內建工作管理員對比

| 能力維度 | HogWatch | 系統內建工作管理員 / 活動監視器 |
| --- | --- | --- |
| **跨平台覆蓋** | macOS + Windows 10/11 (`x64`/`ARM64`) + Linux (`x86_64`/`ARM64`) | 僅綁定單一作業系統 |
| **歷史回溯** | 本機 SQLite WAL 每 5 秒彙總儲存，保留 30 天與休眠間隙及 30×24 熱圖 | 僅顯示最近數十秒即時曲線，重啟即清空 |
| **混合核心與硬體遙測** | 自動辨識 Apple / Intel / ARM 大小核（P/E）、封裝功耗、溫度、GPU 與磁碟區 | 部分平台缺乏 P/E 核心細粒度分組、功耗或磁碟區詳細指標 |
| **深度排查工具** | 拖入檔案 1 秒查出佔用處理程序、TCP/UDP 連線表、60 秒單一處理程序曲線 | 需另開資源監視器或命令列工具（`lsof` / `netstat`） |
| **介面與常駐型態** | 7 套主題 × 深淺色即時切換、5 款系統匣樣式（含奔跑小貓）、透明浮動 HUD | 樣式固定，缺少可自訂桌面懸浮條與動畫系統匣 |
| **AI MCP 存取** | 內建預設關閉之本機唯讀 `--mcp` 伺服器，自動遮罩命令列、帳號與 IP/MAC/SID | 無原生 AI 唯讀診斷介面 |

<a id="features"></a>

## ✨ 特色

<table>
<tr>
<td width="50%" valign="top">
<b>🧩 處理程序管理與熱圖檢視</b><br>
提供「依應用程式分組 / 樹狀 / 平鋪列表」三種檢視與熱圖儲存格著色；點選即可檢視 60 秒 CPU/記憶體曲線與控制代碼洩漏提示，支援結束、暫停與恢復、優先權調整及節能模式（macOS <code>PRIO_DARWIN_BG</code>、Windows <code>EcoQoS</code>、Linux <code>nice</code> + <code>SCHED_BATCH</code>）。
</td>
<td width="50%" valign="top">
<b>📊 效能與混合核心拓撲</b><br>
繪製每顆實體與邏輯核心即時負載並區分效能核（P-Core）與節能核（E-Core），同步顯示時脈、封裝功耗、核心溫度、記憶體組成列、磁碟吞吐與磁碟區容量、網路速率（<code>B/s</code> / <code>bps</code>）及 GPU / 電池健康度。
</td>
</tr>
<tr>
<td width="50%" valign="top">
<b>🕰️ 30 天歷史回溯與異常熱圖</b><br>
透過 SQLite WAL 引擎以 5 秒粒度持續記錄系統曲線與 Top 處理程序快照（含 25 秒休眠間隙標記與 30 天滾動清理），可在時間軸上點選任一時刻查閱當時最耗資源的處理程序與 30×24 時段熱圖。
</td>
<td width="50%" valign="top">
<b>🔍 檔案佔用排查與連線審計</b><br>
無法刪除的檔案拖入視窗即可透過 <code>libproc</code> / Windows Restart Manager / <code>/proc/&lt;pid&gt;/fd</code> 秒速定位鎖定處理程序並安全解除；連線頁即時列出 TCP/UDP/IPv6 通訊埠與所屬處理程序。
</td>
</tr>
<tr>
<td width="50%" valign="top">
<b>🛠️ 系統服務與開機啟動項</b><br>
依平台原生串接 macOS <code>launchd</code>、Windows <code>SCM</code> 服務與工作排程器、Linux <code>systemd</code> 與 XDG <code>.desktop</code>/<code>crontab</code>，於單一介面統一啟停服務與管理開機啟動項。
</td>
<td width="50%" valign="top">
<b>🐱 5 款系統匣樣式與桌面 HUD</b><br>
內建百分比文字、迷你長條圖、奔跑小貓動畫（隨 CPU 佔用變速）等 5 種系統匣樣式，可搭配 <code>--hidden</code> 靜默常駐；另有透明浮動桌面 HUD 與 <kbd>Ctrl</kbd>+<kbd>Shift</kbd>+<kbd>H</kbd> / <kbd>⌃⌥⎋</kbd> 全域快速呼出。
</td>
</tr>
</table>

<a id="mcp"></a>

<details>
<summary><b>🤖 在 AI 用戶端中加入 HogWatch（本機唯讀 AI MCP · 點擊展開）</b></summary>

<br>

於設定頁開啟 **AI 存取** 開關後，即可透過 `--mcp` 標準輸入輸出或本機安全 IPC（macOS / Linux 使用 `0600` Unix Socket；Windows 使用目前使用者 SID DACL + `PIPE_REJECT_REMOTE_CLIENTS` Named Pipe）整合至任意 MCP 用戶端：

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

- **macOS 路徑**：`/Applications/HogWatch.app/Contents/MacOS/HogWatch`
- **Windows 路徑**：`C:\\Program Files\\HogWatch\\hogwatch-app.exe`
- **10 個唯讀工具**：`system_overview`、`query_processes`、`inspect_process`、`history_catalog`、`history_timeseries`、`history_anomalies`、`history_top_processes`、`history_snapshot_at`、`launchd_services`、`login_and_startup_items`。
- **隱私遮罩保障**：自動遮罩命令列機密參數、使用者目錄（`/Users/<user>`、`/home/<user>`、`C:\Users\<user>`）、IP / MAC、Windows SID、裝置序號與開啟檔案清單；MCP 全程唯讀，無法終止處理程序或變更設定。

</details>

<a id="themes"></a>

## 🎨 7 套設計主題藝廊

由 [`spec/theme-tokens.json`](../spec/theme-tokens.json) 統一驅動色票、圓角、陰影與熱圖公式，7 套風格均完整支援深淺色切換：

<table>
<tr>
<td width="50%" valign="top"><img src="../website/assets/screens/processes-light.png" alt="Obsidian Deck Light"><br><b>曜石控制台 · 淺色 (Obsidian Deck Light)</b> — 高對比度精密表格與清透留白</td>
<td width="50%" valign="top"><img src="../website/assets/screens/theme-apple-vibrancy-dark.png" alt="Apple Vibrancy"><br><b>Apple 原生通透 (Apple Vibrancy)</b> — 原生半透明層次與左上角青色氛圍光暈</td>
</tr>
<tr>
<td width="50%" valign="top"><img src="../website/assets/screens/theme-aurora-glass-dark.png" alt="Aurora Glass"><br><b>極光玻璃態 (Aurora Glass)</b> — 3 組徑向氛圍光斑與通透毛玻璃卡片</td>
<td width="50%" valign="top"><img src="../website/assets/screens/theme-carbon-dark.png" alt="Carbon Precision"><br><b>碳素工業網格 (Carbon Precision)</b> — 低眩光暖炭灰介面與 1px 銳利邊界</td>
</tr>
<tr>
<td width="50%" valign="top"><img src="../website/assets/screens/theme-material-light.png" alt="Material Tonal"><br><b>質感莫蘭迪 (Material Tonal)</b> — 無投影多層色階深度與膠囊元件</td>
<td width="50%" valign="top"><img src="../website/assets/screens/theme-swiss-light.png" alt="Swiss Editorial"><br><b>瑞士極簡網格 (Swiss Editorial)</b> — 直角紙張質感、純黑細線與克制用色</td>
</tr>
<tr>
<td width="50%" valign="top"><img src="../website/assets/screens/theme-neobrutal-light.png" alt="Neo-Brutalism"><br><b>新粗野主義 (Neo-Brutalism)</b> — 高飽和撞色、加粗黑框與硬偏移投影</td>
<td width="50%" valign="top"><img src="../website/assets/screens/theme-settings-gallery-dark.png" alt="Settings Gallery"><br><b>7 套主題設定藝廊 (Settings Gallery)</b> — 支援即時預覽卡片與 JSON 匯出/匯入</td>
</tr>
</table>

<a id="download"></a>

## 📦 下載與支援平台

前往 [GitHub Releases](https://github.com/TheLastSheep/hogwatch/releases/latest) 下載各平台預編譯執行檔與 `SHA256SUMS.txt` 校驗檔，或於 [官方網站](https://thelastsheep.github.io/hogwatch/) 線上互動預覽。

**套件管理器一鍵安裝（macOS）：**

```bash
# macOS (Apple Silicon & Intel · Homebrew)
brew install --cask thelastsheep/tap/hogwatch
```

> **Windows 10/11（`x64` & `ARM64`）：** 舊版自研獨立 Windows 套件（`v1.0.0`）已下線封存，Windows 端現已切換至基於 [Ray-lea/Argus](https://github.com/Ray-lea/Argus) 的 [`windows/`](../windows) 子模組（[`TheLastSheep/Argus`](https://github.com/TheLastSheep/Argus)）。

| 平台 | 目標架構 | 原始碼目錄 | 執行後端與系統需求 |
| --- | --- | --- | --- |
| **macOS 14+** (Apple Silicon & Intel) | `arm64`, `x86_64` | [`Sources/`](../Sources) | SwiftUI + Mach / IOKit / `libproc`、`launchd`、`PRIO_DARWIN_BG`（`AGPL-3.0-only`） |
| **Windows 10/11 64-bit (`x64`)** | `x86_64-pc-windows-msvc` | [`windows/`](../windows) | 基於 [Ray-lea/Argus](https://github.com/Ray-lea/Argus)（`TheLastSheep/Argus`，Rust + GPUI Kit，`AGPL-3.0-or-later`） |
| **Windows 10/11 `ARM64`** | `aarch64-pc-windows-msvc` | [`windows/`](../windows) | 基於 [Ray-lea/Argus](https://github.com/Ray-lea/Argus)（`TheLastSheep/Argus`，Rust + GPUI Kit，`AGPL-3.0-or-later`） |
| **Linux (`x86_64`)** | `x86_64-unknown-linux-gnu` | [`linux/`](../linux) | X11 / Wayland、`egui`/`eframe`、`/proc` & `/sys`、DRM GPU、RAPL、`systemd`、`ksni` 系統匣（`AGPL-3.0-only`） |
| **Linux `ARM64`** | `aarch64-unknown-linux-gnu` | [`linux/`](../linux) | Raspberry Pi / ARM 伺服器與大小核（`cpu_capacity`）原生適配（`AGPL-3.0-only`） |

<a id="shortcuts"></a>

## 🔑 快捷鍵

| 操作 | macOS | Windows & Linux |
| --- | --- | --- |
| 切換 9 個功能頁面 | <kbd>⌘</kbd>+<kbd>1</kbd> … <kbd>⌘</kbd>+<kbd>9</kbd> | <kbd>Ctrl</kbd>+<kbd>1</kbd> … <kbd>Ctrl</kbd>+<kbd>9</kbd> |
| 上一頁 / 下一頁 | <kbd>⌃</kbd>+<kbd>⇧</kbd>+<kbd>Tab</kbd> / <kbd>⌃</kbd>+<kbd>Tab</kbd> | <kbd>Ctrl</kbd>+<kbd>Shift</kbd>+<kbd>Tab</kbd> / <kbd>Ctrl</kbd>+<kbd>Tab</kbd> |
| 全域呼出或隱藏視窗 | <kbd>⌃</kbd>+<kbd>⌥</kbd>+<kbd>⎋</kbd> | <kbd>Ctrl</kbd>+<kbd>Shift</kbd>+<kbd>H</kbd> |
| 聚焦搜尋列 / 執行新工作 | <kbd>⌘</kbd>+<kbd>F</kbd> / <kbd>⌘</kbd>+<kbd>N</kbd> | <kbd>Ctrl</kbd>+<kbd>F</kbd> / <kbd>Ctrl</kbd>+<kbd>N</kbd> |
| 溫和結束 / 強制結束處理程序 | <kbd>⌘</kbd>+<kbd>⌫</kbd> / <kbd>⇧</kbd>+<kbd>⌘</kbd>+<kbd>⌫</kbd> | <kbd>Delete</kbd> / <kbd>Shift</kbd>+<kbd>Delete</kbd> |
| 凍結排序 / 關閉彈窗 | 按住 <kbd>⌥</kbd> / <kbd>Esc</kbd> | 按住 <kbd>Alt</kbd> / <kbd>Esc</kbd> |

<a id="build"></a>

## 🔧 從原始碼建置

### 1. macOS（Xcode 16+ / Swift 6 / macOS 14+）

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test
bash scripts/build-app.sh
open dist/HogWatch.app
```

### 2. Windows 10 / 11（Argus Fork 子模組 · Rust + GPUI Kit）

```powershell
git submodule update --init --recursive
cd windows
node scripts/build.mjs --arch x64       # 或 --arch arm64 / --installer
```

### 3. Linux（X11 / Wayland，Ubuntu / Debian / Arch 等）

```bash
cd linux
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace
cargo build --release -p hogwatch-app
./target/release/hogwatch-app --hidden
```

> 儲存庫導覽：[`Sources/`](../Sources) & [`Tests/`](../Tests)（macOS SwiftUI 用戶端）、[`windows/`](../windows)（`TheLastSheep/Argus` 子模組，源自 [Ray-lea/Argus](https://github.com/Ray-lea/Argus)，`AGPL-3.0-or-later`）、[`linux/`](../linux)（Linux 5-crate Rust 工作區，`AGPL-3.0-only`）、[`spec/`](../spec)（macOS / Linux 規格）、[`website/`](../website)（靜態官網）與 [`.github/workflows/`](../.github/workflows)（CI 與自動發版）。

## 🙏 致謝與技術棧

| 技術元件 / 參考專案 | 用途與致謝 |
| --- | --- |
| [Swift / SwiftUI](https://developer.apple.com/) | macOS 原生介面渲染、Darwin Mach / IOKit 與 `libproc` 擷取 |
| [egui / eframe](https://github.com/emilk/egui) | Linux 端（`linux/`）高幀率即時模式 UI 引擎 |
| [windows-rs](https://github.com/microsoft/windows-rs) & [libc](https://github.com/rust-lang/libc) | 原生系統呼叫綁定（`windows/` Argus 分支與 `linux/` `/proc`·`statvfs`·`getifaddrs`） |
| [rusqlite](https://github.com/rusqlite/rusqlite) & [tray-icon](https://github.com/tauri-apps/tray-icon) (`ksni`) | 內嵌 SQLite WAL 30 天歷史引擎與純 Rust Linux D-Bus 系統匣 |
| [cargo-deny](https://github.com/EmbarkStudios/cargo-deny) | 透過 [`linux/deny.toml`](../linux/deny.toml) 嚴格校驗 Linux 端第三方套件授權合規 |
| [Ray-lea/Argus](https://github.com/Ray-lea/Argus) | Windows 端上游實作（`windows/` 子模組，`© 2026 Argus contributors`，`AGPL-3.0-or-later`，Rust + GPUI Kit） |

## ⭐ Star 趨勢

如果 HogWatch 對你的日常開發與系統診斷有所幫助，歡迎點亮 Star ⭐ 支持專案持續更新：

<a href="https://www.star-history.com/#TheLastSheep/hogwatch&Date">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/svg?repos=TheLastSheep/hogwatch&type=Date&theme=dark">
    <img src="https://api.star-history.com/svg?repos=TheLastSheep/hogwatch&type=Date" alt="HogWatch Star 歷史趨勢">
  </picture>
</a>

## 📄 授權條款與商標

HogWatch macOS 端（`Sources/`）與 Linux 端（`linux/`）依據 [GNU Affero General Public License v3.0 (`AGPL-3.0-only`)](../LICENSE) 釋出，無付費牆、無遙測回傳；Windows 端（`windows/` 子模組 → [`TheLastSheep/Argus`](https://github.com/TheLastSheep/Argus)）基於 [Ray-lea/Argus](https://github.com/Ray-lea/Argus)（`© 2026 Argus contributors`）衍生整合，保留上游 [`GNU AGPL-3.0-or-later`](../windows/LICENSE) 授權與 [`THIRD-PARTY-NOTICES.txt`](../windows/THIRD-PARTY-NOTICES.txt)。品牌名稱與吉祥物商標規範請參閱 [TRADEMARKS.md](../TRADEMARKS.md)。

<div align="center">
<br>
<sub>HogWatch · Cross-Platform Native System Monitor · Copyright © 2026 HogWatch Authors</sub>
</div>
