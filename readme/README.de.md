<div align="center">

<img src="../website/assets/app-icon.png" width="104" height="104" alt="HogWatch-Logo">

# HogWatch

**Plattformübergreifender Echtzeit-Systemmonitor · macOS · Windows 10/11 · Linux**

<p align="center">
  <a href="../README.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/languages/en-inactive-dark.svg"><img src="../docs/images/languages/en-inactive-light.svg" alt="English" height="32"></picture></a>
  <a href="README.zh-CN.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/languages/zh-CN-inactive-dark.svg"><img src="../docs/images/languages/zh-CN-inactive-light.svg" alt="简体中文" height="32"></picture></a>
  <a href="README.zh-TW.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/languages/zh-TW-inactive-dark.svg"><img src="../docs/images/languages/zh-TW-inactive-light.svg" alt="繁體中文" height="32"></picture></a>
  <a href="README.ja.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/languages/ja-inactive-dark.svg"><img src="../docs/images/languages/ja-inactive-light.svg" alt="日本語" height="32"></picture></a>
  <br>
  <a href="README.ko.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/languages/ko-inactive-dark.svg"><img src="../docs/images/languages/ko-inactive-light.svg" alt="한국어" height="32"></picture></a>
  <a href="README.es.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/languages/es-inactive-dark.svg"><img src="../docs/images/languages/es-inactive-light.svg" alt="Español" height="32"></picture></a>
  <a href="#hogwatch"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/languages/de-active-dark.svg"><img src="../docs/images/languages/de-active-light.svg" alt="Deutsch" height="32"></picture></a>
  <a href="README.fr.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/languages/fr-inactive-dark.svg"><img src="../docs/images/languages/fr-inactive-light.svg" alt="Français" height="32"></picture></a>
</p>

<a href="https://thelastsheep.github.io/hogwatch/"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/website/de-dark.svg"><img src="../docs/images/website/de-light.svg" alt="Website & Interaktive Demo" height="40"></picture></a>

[![Neuester Release](https://img.shields.io/github/v/release/TheLastSheep/hogwatch?include_prereleases&sort=semver&label=Release&color=2f80ed)](https://github.com/TheLastSheep/hogwatch/releases)
[![Downloads](https://img.shields.io/github/downloads/TheLastSheep/hogwatch/total?label=Downloads&color=2ea44f)](https://github.com/TheLastSheep/hogwatch/releases)
[![Plattformen](https://img.shields.io/badge/Plattformen-macOS%20%C2%B7%20Win%2010%2F11%20%C2%B7%20Linux-0ea5e9)](#download)
[![Lizenz](https://img.shields.io/badge/Lizenz-AGPL--3.0--only-A42E2B?logo=gnu&logoColor=white)](../LICENSE)
[![Windows CI](https://github.com/TheLastSheep/hogwatch/actions/workflows/windows-ci.yml/badge.svg)](https://github.com/TheLastSheep/hogwatch/actions/workflows/windows-ci.yml)
[![Linux CI](https://github.com/TheLastSheep/hogwatch/actions/workflows/linux-ci.yml/badge.svg)](https://github.com/TheLastSheep/hogwatch/actions/workflows/linux-ci.yml)

[Funktionen](#features) · [Vergleich](#comparison) · [7 Themes](#themes) · [Download](#download) · [Kurzbefehle](#shortcuts) · [Bauen](#build) · [AI MCP](#mcp)

</div>

<br>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../website/assets/screens/processes-dark.png">
  <img src="../website/assets/screens/processes-light.png" alt="HogWatch-Prozessansicht mit automatischem Hell/Dunkel-Theme und Live-Heatmap-Färbung">
</picture>

<br>

**HogWatch** ist eine native, plattformübergreifende Systemüberwachungs- und Diagnose-Workbench: Unter macOS ([`Sources/`](../Sources)) nutzt Swift 6 + SwiftUI direkt Darwin / Mach / `libproc` / IOKit (`AGPL-3.0-only`); Windows 10/11 ([`windows/`](../windows), Git-Submodul → [`TheLastSheep/Argus`](https://github.com/TheLastSheep/Argus)) basiert auf [Ray-lea/Argus](https://github.com/Ray-lea/Argus) (`© 2026 Argus contributors`, `GNU AGPL-3.0-or-later`, Rust + GPUI Kit); und Linux ([`linux/`](../linux)) nutzt Rust + `egui`/`eframe` gemäß [`spec/`](../spec/README.md) (`AGPL-3.0-only`) – ganz ohne Telemetrie.

<a id="comparison"></a>

## ⚡ Vergleich mit integrierten Systemmonitoren

| Funktion | HogWatch | Standard-Task-Manager / Aktivitätsanzeige |
| --- | --- | --- |
| **Betriebssysteme** | macOS + Windows 10/11 (`x64`/`ARM64`) + Linux (`x86_64`/`ARM64`) | Nur an ein einziges Betriebssystem gebunden |
| **Verlaufsspeicherung** | SQLite WAL alle 5 s (30 Tage Aufbewahrung, Ruhe-Lücken & 30×24-Heatmap) | Zeigt nur ~60 s Live-Verlauf; beim Neustart gelöscht |
| **Hybrid-Kerne & Sensoren** | P/E-Kern-Aufteilung, Package-Watt, CPU-Temperatur, GPU-VRAM & Volumes | Fehlende P/E-Aufschlüsselung, Watt- oder Datenträger-Werte |
| **Tiefenanalyse** | Drag-and-Drop für Dateisperren, Live-TCP/UDP-Sockets, 60-s-Prozesskurven | Erfordert getrennte Tools (`Ressourcenmonitor`, `lsof`, `netstat`) |
| **Themes & Desktop-HUD** | 7 Hell/Dunkel-Themes, 5 Tray-Stile (inkl. Running Cat), schwebendes HUD | Starre Systemoptik ohne schwebendes HUD oder animiertes Tray |
| **AI-MCP-Schnittstelle** | Opt-in `--mcp`-Server (nur lesend) mit strikter Pfad-/IP-/SID-Schwärzung | Kein integriertes schreibgeschütztes AI-Abfrageprotokoll |

<a id="features"></a>

## ✨ Funktionen

<table>
<tr>
<td width="50%" valign="top">
<b>🧩 Prozesse &amp; Heatmap-Ansichten</b><br>
Wechseln Sie zwischen App-Gruppierung, Prozessbaum und flacher Liste samt Heatmap-Schattierung, 60-Sekunden-Verlaufskurven und Leck-Hinweisen. Unterstützt Beenden, Anhalten/Fortsetzen, Priorität und Eco-Modus (macOS <code>PRIO_DARWIN_BG</code>, Windows <code>EcoQoS</code>, Linux <code>nice</code> + <code>SCHED_BATCH</code>).
</td>
<td width="50%" valign="top">
<b>📊 Leistung &amp; P/E-Kern-Topologie</b><br>
Visualisiert jede einzelne Kernlast getrennt nach Performance- (P) und Efficiency-Kernen (E) samt Taktfrequenz, Package-Leistung, Temperaturen, Speicheraufteilung, Datenträger-I/O, Netzwerkdurchsatz (<code>B/s</code> / <code>bps</code>), GPU und Akkustatus.
</td>
</tr>
<tr>
<td width="50%" valign="top">
<b>🕰️ 30-Tage-SQLite-Historie</b><br>
Speichert 5-Sekunden-Aggregate im SQLite-WAL-Modus mit automatischen 25-s-Schlafphasen-Markierungen über 30 Tage. Klicken Sie auf beliebige Zeitpunkte für Top-Prozesse und 30×24-Aktivitäts-Heatmaps.
</td>
<td width="50%" valign="top">
<b>🔍 Dateisperren &amp; Netzwerk-Sockets</b><br>
Ziehen Sie gesperrte Dateien einfach ins Fenster – <code>libproc</code>, Windows Restart Manager oder <code>/proc/&lt;pid&gt;/fd</code> ermitteln sofort den blockierenden Prozess. Live-TCP/UDP/IPv6-Verbindungen nach Port oder PID filterbar.
</td>
</tr>
<tr>
<td width="50%" valign="top">
<b>🛠️ Dienste &amp; Autostart-Manager</b><br>
Steuert nativ macOS <code>launchd</code>-Dienste, Windows <code>SCM</code> / <code>Run</code>-Registry / Aufgabenplanung sowie Linux <code>systemd</code> / XDG <code>.desktop</code> / <code>crontab</code> an einem Ort.
</td>
<td width="50%" valign="top">
<b>🐱 5 Tray-Stile &amp; Desktop-HUD</b><br>
Prozentanzeige, Mini-Balken oder animierte Running-Cat-Grafik passend zur CPU-Last. Unterstützt stillen Start mit <code>--hidden</code>, schwebendes transparentes HUD und globalen Hotkey <kbd>Ctrl</kbd>+<kbd>Shift</kbd>+<kbd>H</kbd> / <kbd>⌃⌥⎋</kbd>.
</td>
</tr>
</table>

<a id="mcp"></a>

<details>
<summary><b>🤖 HogWatch mit AI-Clients verbinden (Lokaler Nur-Lese-MCP · Ausklappen)</b></summary>

<br>

Aktivieren Sie **AI-Zugriff** in den Einstellungen und tragen Sie `--mcp` in Ihrem MCP-Client ein (macOS & Linux nutzen einen lokalen `0600`-Unix-Socket; Windows eine Named Pipe mit Benutzer-SID-DACL und `PIPE_REJECT_REMOTE_CLIENTS`):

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

- **macOS-Pfad**: `/Applications/HogWatch.app/Contents/MacOS/HogWatch`
- **Windows-Pfad**: `C:\\Program Files\\HogWatch\\hogwatch-app.exe`
- **10 Nur-Lese-Tools**: `system_overview`, `query_processes`, `inspect_process`, `history_catalog`, `history_timeseries`, `history_anomalies`, `history_top_processes`, `history_snapshot_at`, `launchd_services`, `login_and_startup_items`.
- **Datenschutz**: Schwärzt automatisch CLI-Geheimnisse, Benutzernamen (`/Users/<user>`, `/home/<user>`, `C:\Users\<user>`), IP/MAC-Adressen, SIDs, Seriennummern und geöffnete Dateien. Schreibzugriffe sind technisch ausgeschlossen.

</details>

<a id="themes"></a>

## 🎨 7-UI-Themes-Galerie

Gesteuert über [`spec/theme-tokens.json`](../spec/theme-tokens.json) mit einheitlichen Farben, Radien, Schatten und Heatmap-Formeln im Hell- und Dunkelmodus:

<table>
<tr>
<td width="50%" valign="top"><img src="../website/assets/screens/processes-light.png" alt="Obsidian Deck Light"><br><b>Obsidian Deck · Hell</b> — Hoher Kontrast und präzise Tabellendichte</td>
<td width="50%" valign="top"><img src="../website/assets/screens/theme-apple-vibrancy-dark.png" alt="Apple Vibrancy"><br><b>Apple Vibrancy</b> — Native Transparenzschichten mit dezentem Cyan-Schimmer</td>
</tr>
<tr>
<td width="50%" valign="top"><img src="../website/assets/screens/theme-aurora-glass-dark.png" alt="Aurora Glass"><br><b>Aurora Glass</b> — Drei radiale Lichtkugeln unter mattierten Glaskarten</td>
<td width="50%" valign="top"><img src="../website/assets/screens/theme-carbon-dark.png" alt="Carbon Precision"><br><b>Carbon Precision</b> — Blendfreie Anthrazitflächen mit klaren 1px-Konturen</td>
</tr>
<tr>
<td width="50%" valign="top"><img src="../website/assets/screens/theme-material-light.png" alt="Material Tonal"><br><b>Material Tonal</b> — Schattenlose tonale Abstufungen mit Pill-Steuerelementen</td>
<td width="50%" valign="top"><img src="../website/assets/screens/theme-swiss-light.png" alt="Swiss Editorial"><br><b>Swiss Editorial</b> — Reduziertes Rasterdesign mit feinen Haarlinien</td>
</tr>
<tr>
<td width="50%" valign="top"><img src="../website/assets/screens/theme-neobrutal-light.png" alt="Neo-Brutalism"><br><b>Neo-Brutalism</b> — Kräftige Akzentfarben, dicke Rahmen, harte Schlagschatten</td>
<td width="50%" valign="top"><img src="../website/assets/screens/theme-settings-gallery-dark.png" alt="Settings Gallery"><br><b>Einstellungsgalerie</b> — Live-Themewechsel und JSON-Export/-Import</td>
</tr>
</table>

<a id="download"></a>

## 📦 Download & unterstützte Plattformen

Vorkompilierte Binärdateien und `SHA256SUMS.txt` finden Sie unter [GitHub Releases](https://github.com/TheLastSheep/hogwatch/releases/latest) sowie auf der [Offiziellen Website](https://thelastsheep.github.io/hogwatch/).

**Installation über Paketmanager (macOS):**

```bash
# macOS (Apple Silicon & Intel · Homebrew)
brew install --cask thelastsheep/tap/hogwatch
```

> **Windows 10/11 (`x64` & `ARM64`):** Die bisherigen eigenständigen Windows-Builds (`v1.0.0`) wurden eingestellt. Windows nutzt nun unseren Fork von [Ray-lea/Argus](https://github.com/Ray-lea/Argus) unter [`windows/`](../windows) ([`TheLastSheep/Argus`](https://github.com/TheLastSheep/Argus)).

| Plattform | Zielarchitektur | Verzeichnis | Technik & Systemanforderungen |
| --- | --- | --- | --- |
| **macOS 14+** (Apple Silicon & Intel) | `arm64`, `x86_64` | [`Sources/`](../Sources) | SwiftUI + Mach / IOKit / `libproc`, P/E-Kerne, `launchd`, `PRIO_DARWIN_BG` (`AGPL-3.0-only`) |
| **Windows 10/11 64-bit (`x64`)** | `x86_64-pc-windows-msvc` | [`windows/`](../windows) | Abgeleitet von [Ray-lea/Argus](https://github.com/Ray-lea/Argus) (`TheLastSheep/Argus`, Rust + GPUI Kit, `AGPL-3.0-or-later`) |
| **Windows 10/11 `ARM64`** | `aarch64-pc-windows-msvc` | [`windows/`](../windows) | Abgeleitet von [Ray-lea/Argus](https://github.com/Ray-lea/Argus) (`TheLastSheep/Argus`, Rust + GPUI Kit, `AGPL-3.0-or-later`) |
| **Linux (`x86_64`)** | `x86_64-unknown-linux-gnu` | [`linux/`](../linux) | X11 / Wayland, `egui`/`eframe`, `/proc`·`/sys`, DRM GPU, RAPL, `systemd`, `ksni`-Tray (`AGPL-3.0-only`) |
| **Linux `ARM64`** | `aarch64-unknown-linux-gnu` | [`linux/`](../linux) | Raspberry Pi / ARM-Server mit nativer `cpu_capacity`-Erkennung (`AGPL-3.0-only`) |

<a id="shortcuts"></a>

## 🔑 Tastenkürzel

| Aktion | macOS | Windows & Linux |
| --- | --- | --- |
| 9 Seiten wechseln | <kbd>⌘</kbd>+<kbd>1</kbd> … <kbd>⌘</kbd>+<kbd>9</kbd> | <kbd>Ctrl</kbd>+<kbd>1</kbd> … <kbd>Ctrl</kbd>+<kbd>9</kbd> |
| Vorherige / nächste Seite | <kbd>⌃</kbd>+<kbd>⇧</kbd>+<kbd>Tab</kbd> / <kbd>⌃</kbd>+<kbd>Tab</kbd> | <kbd>Ctrl</kbd>+<kbd>Shift</kbd>+<kbd>Tab</kbd> / <kbd>Ctrl</kbd>+<kbd>Tab</kbd> |
| Fenster global ein-/ausblenden | <kbd>⌃</kbd>+<kbd>⌥</kbd>+<kbd>⎋</kbd> | <kbd>Ctrl</kbd>+<kbd>Shift</kbd>+<kbd>H</kbd> |
| Suche fokussieren / neuer Task | <kbd>⌘</kbd>+<kbd>F</kbd> / <kbd>⌘</kbd>+<kbd>N</kbd> | <kbd>Ctrl</kbd>+<kbd>F</kbd> / <kbd>Ctrl</kbd>+<kbd>N</kbd> |
| Prozess beenden / erzwingen | <kbd>⌘</kbd>+<kbd>⌫</kbd> / <kbd>⇧</kbd>+<kbd>⌘</kbd>+<kbd>⌫</kbd> | <kbd>Delete</kbd> / <kbd>Shift</kbd>+<kbd>Delete</kbd> |
| Sortierung pausieren / schließen | <kbd>⌥</kbd> halten / <kbd>Esc</kbd> | <kbd>Alt</kbd> halten / <kbd>Esc</kbd> |

<a id="build"></a>

## 🔧 Aus dem Quellcode bauen

### 1. macOS (Xcode 16+ / Swift 6 / macOS 14+)

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test
bash scripts/build-app.sh
open dist/HogWatch.app
```

### 2. Windows 10 / 11 (Argus-Fork-Submodul · Rust + GPUI Kit)

```powershell
git submodule update --init --recursive
cd windows
node scripts/build.mjs --arch x64       # oder --arch arm64 / --installer
```

### 3. Linux (X11 / Wayland, Ubuntu / Debian / Arch)

```bash
cd linux
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace
cargo build --release -p hogwatch-app
./target/release/hogwatch-app --hidden
```

> Verzeichnisse: [`Sources/`](../Sources) & [`Tests/`](../Tests) (macOS SwiftUI-App), [`windows/`](../windows) (Submodul `TheLastSheep/Argus`, basiert auf [Ray-lea/Argus](https://github.com/Ray-lea/Argus), `AGPL-3.0-or-later`), [`linux/`](../linux) (5-Crate Rust Workspace für Linux, `AGPL-3.0-only`), [`spec/`](../spec) (Verträge), [`website/`](../website) (Website) und [`.github/workflows/`](../.github/workflows) (CI & Releases).

## 🙏 Danksagungen & Stack

| Komponente / Inspiration | Zweck |
| --- | --- |
| [Swift / SwiftUI](https://developer.apple.com/) | Native macOS-Oberfläche & Darwin Mach / IOKit / `libproc` |
| [egui / eframe](https://github.com/emilk/egui) | Schnelle UI für Linux (`linux/`) |
| [windows-rs](https://github.com/microsoft/windows-rs) & [libc](https://github.com/rust-lang/libc) | Native Bindings (`windows/` Argus-Fork & `linux/` `/proc`·`statvfs`·`getifaddrs`) |
| [rusqlite](https://github.com/rusqlite/rusqlite) & [tray-icon](https://github.com/tauri-apps/tray-icon) (`ksni`) | Eingebettetes 30-Tage SQLite-WAL-Archiv & Pure-Rust Linux D-Bus Tray |
| [cargo-deny](https://github.com/EmbarkStudios/cargo-deny) | Lizenzprüfung für Linux gemäß [`linux/deny.toml`](../linux/deny.toml) |
| [Ray-lea/Argus](https://github.com/Ray-lea/Argus) | Upstream Windows-Basis (Submodul `windows/`, `© 2026 Argus contributors`, `AGPL-3.0-or-later`, Rust + GPUI Kit) |

## ⭐ Star-Verlauf

Wenn Ihnen HogWatch im Alltag hilft, freuen wir uns über einen Star ⭐ auf GitHub:

<a href="https://www.star-history.com/#TheLastSheep/hogwatch&Date">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/svg?repos=TheLastSheep/hogwatch&type=Date&theme=dark">
    <img src="https://api.star-history.com/svg?repos=TheLastSheep/hogwatch&type=Date" alt="HogWatch Star History">
  </picture>
</a>

## 📄 Lizenz & Markenrechte

HogWatch macOS (`Sources/`) und Linux (`linux/`) stehen unter der [GNU Affero General Public License v3.0 (`AGPL-3.0-only`)](../LICENSE) – ohne Paywall und ohne Telemetrie. Die Windows-Ausgabe (`windows/`, Submodul → [`TheLastSheep/Argus`](https://github.com/TheLastSheep/Argus)) basiert auf [Ray-lea/Argus](https://github.com/Ray-lea/Argus) (`© 2026 Argus contributors`) und behält die Upstream-Lizenz [`GNU AGPL-3.0-or-later`](../windows/LICENSE) sowie [`THIRD-PARTY-NOTICES.txt`](../windows/THIRD-PARTY-NOTICES.txt) bei. Hinweise zu Name und Maskottchen stehen in [TRADEMARKS.md](../TRADEMARKS.md).

<div align="center">
<br>
<sub>HogWatch · Cross-Platform Native System Monitor · Copyright © 2026 HogWatch Authors</sub>
</div>
