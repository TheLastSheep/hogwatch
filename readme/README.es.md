<div align="center">

<img src="../website/assets/app-icon.png" width="104" height="104" alt="Logotipo de HogWatch">

# HogWatch

**Monitor de sistema nativo multiplataforma en tiempo real · macOS · Windows 10/11 · Linux**

<p align="center">
  <a href="../README.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/languages/en-inactive-dark.svg"><img src="../docs/images/languages/en-inactive-light.svg" alt="English" height="32"></picture></a>
  <a href="README.zh-CN.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/languages/zh-CN-inactive-dark.svg"><img src="../docs/images/languages/zh-CN-inactive-light.svg" alt="简体中文" height="32"></picture></a>
  <a href="README.zh-TW.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/languages/zh-TW-inactive-dark.svg"><img src="../docs/images/languages/zh-TW-inactive-light.svg" alt="繁體中文" height="32"></picture></a>
  <a href="README.ja.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/languages/ja-inactive-dark.svg"><img src="../docs/images/languages/ja-inactive-light.svg" alt="日本語" height="32"></picture></a>
  <br>
  <a href="README.ko.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/languages/ko-inactive-dark.svg"><img src="../docs/images/languages/ko-inactive-light.svg" alt="한국어" height="32"></picture></a>
  <a href="#hogwatch"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/languages/es-active-dark.svg"><img src="../docs/images/languages/es-active-light.svg" alt="Español" height="32"></picture></a>
  <a href="README.de.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/languages/de-inactive-dark.svg"><img src="../docs/images/languages/de-inactive-light.svg" alt="Deutsch" height="32"></picture></a>
  <a href="README.fr.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/languages/fr-inactive-dark.svg"><img src="../docs/images/languages/fr-inactive-light.svg" alt="Français" height="32"></picture></a>
</p>

<a href="https://thelastsheep.github.io/hogwatch/"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/website/es-dark.svg"><img src="../docs/images/website/es-light.svg" alt="Sitio web y demo interactiva" height="40"></picture></a>

[![Última versión](https://img.shields.io/github/v/release/TheLastSheep/hogwatch?include_prereleases&sort=semver&label=Versi%C3%B3n&color=2f80ed)](https://github.com/TheLastSheep/hogwatch/releases)
[![Descargas](https://img.shields.io/github/downloads/TheLastSheep/hogwatch/total?label=Descargas&color=2ea44f)](https://github.com/TheLastSheep/hogwatch/releases)
[![Plataformas](https://img.shields.io/badge/Plataformas-macOS%20%C2%B7%20Win%2010%2F11%20%C2%B7%20Linux-0ea5e9)](#download)
[![Licencia](https://img.shields.io/badge/Licencia-AGPL--3.0--only-A42E2B?logo=gnu&logoColor=white)](../LICENSE)
[![Windows CI](https://github.com/TheLastSheep/hogwatch/actions/workflows/windows-ci.yml/badge.svg)](https://github.com/TheLastSheep/hogwatch/actions/workflows/windows-ci.yml)
[![Linux CI](https://github.com/TheLastSheep/hogwatch/actions/workflows/linux-ci.yml/badge.svg)](https://github.com/TheLastSheep/hogwatch/actions/workflows/linux-ci.yml)

[Funciones](#features) · [Comparativa](#comparison) · [7 Temas](#themes) · [Descargas](#download) · [Atajos](#shortcuts) · [Compilar](#build) · [AI MCP](#mcp)

</div>

<br>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../website/assets/screens/processes-dark.png">
  <img src="../website/assets/screens/processes-light.png" alt="Vista de procesos de HogWatch con adaptación automática claro/oscuro y sombreado tipo mapa de calor">
</picture>

<br>

**HogWatch** es un monitor de sistema y banco de diagnóstico nativo multiplataforma: macOS ([`Sources/`](../Sources)) utiliza Swift 6 + SwiftUI conectado directamente a Darwin / Mach / `libproc` / IOKit (`AGPL-3.0-only`); Windows 10/11 ([`windows/`](../windows), submódulo Git → [`TheLastSheep/Argus`](https://github.com/TheLastSheep/Argus)) deriva de [Ray-lea/Argus](https://github.com/Ray-lea/Argus) (`© 2026 Argus contributors`, `GNU AGPL-3.0-or-later`, Rust + GPUI Kit); y Linux ([`linux/`](../linux)) está implementado en Rust + `egui`/`eframe` según [`spec/`](../spec/README.md) (`AGPL-3.0-only`). Cero telemetría en las tres plataformas.

<a id="comparison"></a>

## ⚡ Comparado con el Administrador de tareas del sistema

| Capacidad | HogWatch | Administrador / Monitor integrado del SO |
| --- | --- | --- |
| **Cobertura de SO** | macOS + Windows 10/11 (`x64`/`ARM64`) + Linux (`x86_64`/`ARM64`) | Limitado a un solo sistema operativo |
| **Historial de recursos** | SQLite WAL cada 5 s con retención de 30 días, huecos de suspensión y mapa 30×24 | Solo gráficas en vivo de ~60 s que se pierden al cerrar |
| **Núcleos híbridos y sensores** | Núcleos P/E, consumo del paquete, temperatura, VRAM de GPU y volúmenes | Sin desglose P/E, vatios o salud de discos en varios sistemas |
| **Diagnóstico avanzado** | Detección de archivos bloqueados al arrastrar, sockets TCP/UDP y curvas de 60 s | Requiere herramientas externas (`Monitor de recursos`, `lsof`, `netstat`) |
| **Temas y HUD flotante** | 7 temas claro/oscuro, 5 estilos de bandeja (incluido Running Cat) y HUD flotante | Interfaz fija sin HUD flotante ni iconos animados |
| **Integración AI MCP** | Servidor local `--mcp` de solo lectura desactivado por defecto con censura estricta | Sin interfaz nativa de consulta para clientes de IA |

<a id="features"></a>

## ✨ Funciones principales

<table>
<tr>
<td width="50%" valign="top">
<b>🧩 Procesos y mapas de calor</b><br>
Alterna entre vista por aplicación, árbol o lista plana con sombreado de mapa de calor, gráficas de 60 s y alertas de fugas de memoria/descriptores. Soporta terminar, suspender/reanudar, prioridad y modo Eco (<code>PRIO_DARWIN_BG</code>, <code>EcoQoS</code>, Linux <code>nice</code> + <code>SCHED_BATCH</code>).
</td>
<td width="50%" valign="top">
<b>📊 Rendimiento y topología P/E</b><br>
Muestra la carga por núcleo separada en núcleos de rendimiento (P-Core) y eficiencia (E-Core), frecuencia, consumo en vatios, temperatura, desglose de memoria, E/S de disco, redes (<code>B/s</code> / <code>bps</code>), GPU y salud de batería.
</td>
</tr>
<tr>
<td width="50%" valign="top">
<b>🕰️ Historial SQLite de 30 días</b><br>
Registra métricas agregadas cada 5 s en SQLite WAL con marcas automáticas para reposos de más de 25 s y retención de 30 días. Haz clic en cualquier instante del pasado para ver los procesos más exigentes y mapas 30×24.
</td>
<td width="50%" valign="top">
<b>🔍 Inspector de archivos bloqueados</b><br>
Arrastra cualquier archivo o carpeta bloqueada para identificar al instante el proceso responsable mediante <code>libproc</code>, Windows Restart Manager o <code>/proc/&lt;pid&gt;/fd</code>, además de auditar conexiones TCP/UDP/IPv6 activas.
</td>
</tr>
<tr>
<td width="50%" valign="top">
<b>🛠️ Servicios y arranque del sistema</b><br>
Administra de forma unificada agentes <code>launchd</code> en macOS, servicios <code>SCM</code> y tareas programadas en Windows, y unidades <code>systemd</code> / XDG <code>.desktop</code> / <code>crontab</code> en Linux.
</td>
<td width="50%" valign="top">
<b>🐱 5 estilos de bandeja y HUD</b><br>
Elige entre porcentaje numérico, barras mini o el gato corredor animado según el % de CPU. Incluye inicio silencioso <code>--hidden</code>, HUD transparente y atajo global <kbd>Ctrl</kbd>+<kbd>Shift</kbd>+<kbd>H</kbd> / <kbd>⌃⌥⎋</kbd>.
</td>
</tr>
</table>

<a id="mcp"></a>

<details>
<summary><b>🤖 Conectar HogWatch con clientes de IA (AI MCP local de solo lectura · Expandir)</b></summary>

<br>

Activa **Acceso AI** en Ajustes y registra `--mcp` en tu cliente MCP (macOS y Linux usan socket Unix local `0600`; Windows crea un Named Pipe con DACL del SID del usuario y `PIPE_REJECT_REMOTE_CLIENTS`):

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

- **Ruta en macOS**: `/Applications/HogWatch.app/Contents/MacOS/HogWatch`
- **Ruta en Windows**: `C:\\Program Files\\HogWatch\\hogwatch-app.exe`
- **10 herramientas de solo lectura**: `system_overview`, `query_processes`, `inspect_process`, `history_catalog`, `history_timeseries`, `history_anomalies`, `history_top_processes`, `history_snapshot_at`, `launchd_services`, `login_and_startup_items`.
- **Censura de privacidad**: oculta secretos de línea de comandos, nombres de usuario (`/Users/<user>`, `/home/<user>`, `C:\Users\<user>`), direcciones IP/MAC, SID, números de serie y archivos abiertos. Nunca permite cerrar procesos ni modificar ajustes.

</details>

<a id="themes"></a>

## 🎨 Galería de 7 temas de interfaz

Controlados desde [`spec/theme-tokens.json`](../spec/theme-tokens.json) con paletas consistentes claro/oscuro en los tres sistemas:

<table>
<tr>
<td width="50%" valign="top"><img src="../website/assets/screens/processes-light.png" alt="Obsidian Deck Light"><br><b>Obsidian Deck · Claro</b> — Alto contraste y tablas numéricas compactas</td>
<td width="50%" valign="top"><img src="../website/assets/screens/theme-apple-vibrancy-dark.png" alt="Apple Vibrancy"><br><b>Apple Vibrancy</b> — Capas translúcidas nativas con brillo ambiental cian</td>
</tr>
<tr>
<td width="50%" valign="top"><img src="../website/assets/screens/theme-aurora-glass-dark.png" alt="Aurora Glass"><br><b>Aurora Glass</b> — Tres orbes radiales bajo tarjetas de cristal esmerilado</td>
<td width="50%" valign="top"><img src="../website/assets/screens/theme-carbon-dark.png" alt="Carbon Precision"><br><b>Carbon Precision</b> — Superficies carbón de bajo reflejo y bordes de 1px</td>
</tr>
<tr>
<td width="50%" valign="top"><img src="../website/assets/screens/theme-material-light.png" alt="Material Tonal"><br><b>Material Tonal</b> — Elevación tonal sin sombras y controles tipo píldora</td>
<td width="50%" valign="top"><img src="../website/assets/screens/theme-swiss-light.png" alt="Swiss Editorial"><br><b>Swiss Editorial</b> — Estética editorial limpia con rejillas finas</td>
</tr>
<tr>
<td width="50%" valign="top"><img src="../website/assets/screens/theme-neobrutal-light.png" alt="Neo-Brutalism"><br><b>Neo-Brutalism</b> — Colores saturados, bordes gruesos y sombra dura</td>
<td width="50%" valign="top"><img src="../website/assets/screens/theme-settings-gallery-dark.png" alt="Settings Gallery"><br><b>Galería de ajustes</b> — Cambio en vivo y exportación/importación JSON</td>
</tr>
</table>

<a id="download"></a>

## 📦 Descargas y plataformas compatibles

Descarga los binarios compilados y `SHA256SUMS.txt` desde [GitHub Releases](https://github.com/TheLastSheep/hogwatch/releases/latest) o prueba la demo en el [Sitio web oficial](https://thelastsheep.github.io/hogwatch/).

**Instalación rápida con gestor de paquetes (macOS):**

```bash
# macOS (Apple Silicon & Intel · Homebrew)
brew install --cask thelastsheep/tap/hogwatch
```

> **Windows 10/11 (`x64` y `ARM64`):** Los binarios independientes anteriores de Windows (`v1.0.0`) fueron retirados. Windows ahora sigue nuestro fork de [Ray-lea/Argus](https://github.com/Ray-lea/Argus) en [`windows/`](../windows) ([`TheLastSheep/Argus`](https://github.com/TheLastSheep/Argus)).

| Plataforma | Arquitectura | Código | Detalles de implementación |
| --- | --- | --- | --- |
| **macOS 14+** (Apple Silicon e Intel) | `arm64`, `x86_64` | [`Sources/`](../Sources) | SwiftUI + Mach / IOKit / `libproc`, núcleos P/E, `launchd`, `PRIO_DARWIN_BG` (`AGPL-3.0-only`) |
| **Windows 10/11 64-bit (`x64`)** | `x86_64-pc-windows-msvc` | [`windows/`](../windows) | Derivado de [Ray-lea/Argus](https://github.com/Ray-lea/Argus) (`TheLastSheep/Argus`, Rust + GPUI Kit, `AGPL-3.0-or-later`) |
| **Windows 10/11 `ARM64`** | `aarch64-pc-windows-msvc` | [`windows/`](../windows) | Derivado de [Ray-lea/Argus](https://github.com/Ray-lea/Argus) (`TheLastSheep/Argus`, Rust + GPUI Kit, `AGPL-3.0-or-later`) |
| **Linux (`x86_64`)** | `x86_64-unknown-linux-gnu` | [`linux/`](../linux) | X11 / Wayland, `egui`/`eframe`, `/proc`·`/sys`, DRM GPU, RAPL, `systemd`, bandeja `ksni` (`AGPL-3.0-only`) |
| **Linux `ARM64`** | `aarch64-unknown-linux-gnu` | [`linux/`](../linux) | Detección nativa big.LITTLE (`cpu_capacity`) para Raspberry Pi y servidores ARM (`AGPL-3.0-only`) |

<a id="shortcuts"></a>

## 🔑 Atajos de teclado

| Acción | macOS | Windows y Linux |
| --- | --- | --- |
| Cambiar entre las 9 vistas | <kbd>⌘</kbd>+<kbd>1</kbd> … <kbd>⌘</kbd>+<kbd>9</kbd> | <kbd>Ctrl</kbd>+<kbd>1</kbd> … <kbd>Ctrl</kbd>+<kbd>9</kbd> |
| Página anterior / siguiente | <kbd>⌃</kbd>+<kbd>⇧</kbd>+<kbd>Tab</kbd> / <kbd>⌃</kbd>+<kbd>Tab</kbd> | <kbd>Ctrl</kbd>+<kbd>Shift</kbd>+<kbd>Tab</kbd> / <kbd>Ctrl</kbd>+<kbd>Tab</kbd> |
| Mostrar / ocultar ventana global | <kbd>⌃</kbd>+<kbd>⌥</kbd>+<kbd>⎋</kbd> | <kbd>Ctrl</kbd>+<kbd>Shift</kbd>+<kbd>H</kbd> |
| Buscar / ejecutar nueva tarea | <kbd>⌘</kbd>+<kbd>F</kbd> / <kbd>⌘</kbd>+<kbd>N</kbd> | <kbd>Ctrl</kbd>+<kbd>F</kbd> / <kbd>Ctrl</kbd>+<kbd>N</kbd> |
| Terminar / forzar cierre | <kbd>⌘</kbd>+<kbd>⌫</kbd> / <kbd>⇧</kbd>+<kbd>⌘</kbd>+<kbd>⌫</kbd> | <kbd>Delete</kbd> / <kbd>Shift</kbd>+<kbd>Delete</kbd> |
| Congelar orden / cerrar panel | Mantener <kbd>⌥</kbd> / <kbd>Esc</kbd> | Mantener <kbd>Alt</kbd> / <kbd>Esc</kbd> |

<a id="build"></a>

## 🔧 Compilar desde el código fuente

### 1. macOS (Xcode 16+ / Swift 6 / macOS 14+)

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test
bash scripts/build-app.sh
open dist/HogWatch.app
```

### 2. Windows 10 / 11 (Submódulo fork Argus · Rust + GPUI Kit)

```powershell
git submodule update --init --recursive
cd windows
node scripts/build.mjs --arch x64       # o --arch arm64 / --installer
```

### 3. Linux (X11 / Wayland, Ubuntu / Debian / Arch)

```bash
cd linux
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace
cargo build --release -p hogwatch-app
./target/release/hogwatch-app --hidden
```

> Estructura: [`Sources/`](../Sources) y [`Tests/`](../Tests) (app SwiftUI), [`windows/`](../windows) (submódulo `TheLastSheep/Argus`, derivado de [Ray-lea/Argus](https://github.com/Ray-lea/Argus), `AGPL-3.0-or-later`), [`linux/`](../linux) (workspace Rust de 5 crates para Linux, `AGPL-3.0-only`), [`spec/`](../spec) (contratos macOS/Linux), [`website/`](../website) (sitio web) y [`.github/workflows/`](../.github/workflows) (CI y lanzamientos).

## 🙏 Agradecimientos y tecnología

| Componente / Referencia | Uso |
| --- | --- |
| [Swift / SwiftUI](https://developer.apple.com/) | Interfaz nativa de macOS y colectores Darwin Mach / IOKit / `libproc` |
| [egui / eframe](https://github.com/emilk/egui) | Interfaz gráfica multiplataforma de alta fluidez para Linux (`linux/`) |
| [windows-rs](https://github.com/microsoft/windows-rs) y [libc](https://github.com/rust-lang/libc) | Bindings nativos (`windows/` fork Argus y `linux/` `/proc`·`statvfs`) |
| [rusqlite](https://github.com/rusqlite/rusqlite) y [tray-icon](https://github.com/tauri-apps/tray-icon) (`ksni`) | Motor SQLite WAL de 30 días y bandeja D-Bus en Rust puro para Linux |
| [cargo-deny](https://github.com/EmbarkStudios/cargo-deny) | Control de licencias en [`linux/deny.toml`](../linux/deny.toml) |
| [Ray-lea/Argus](https://github.com/Ray-lea/Argus) | Implementación Windows original (submódulo `windows/`, `© 2026 Argus contributors`, `AGPL-3.0-or-later`, Rust + GPUI Kit) |

## ⭐ Historial de Stars

Si HogWatch te resulta útil en el día a día, te agradecemos dejar una estrella ⭐:

<a href="https://www.star-history.com/#TheLastSheep/hogwatch&Date">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/svg?repos=TheLastSheep/hogwatch&type=Date&theme=dark">
    <img src="https://api.star-history.com/svg?repos=TheLastSheep/hogwatch&type=Date" alt="HogWatch Star History">
  </picture>
</a>

## 📄 Licencia y marcas

HogWatch macOS (`Sources/`) y Linux (`linux/`) se distribuyen bajo [GNU Affero General Public License v3.0 (`AGPL-3.0-only`)](../LICENSE): gratuito, sin telemetría ni muros de pago. La edición de Windows (`windows/`, submódulo → [`TheLastSheep/Argus`](https://github.com/TheLastSheep/Argus)) deriva de [Ray-lea/Argus](https://github.com/Ray-lea/Argus) (`© 2026 Argus contributors`) y mantiene su licencia [`GNU AGPL-3.0-or-later`](../windows/LICENSE) y [`THIRD-PARTY-NOTICES.txt`](../windows/THIRD-PARTY-NOTICES.txt). Consulta [TRADEMARKS.md](../TRADEMARKS.md) para el uso de la marca y mascota.

<div align="center">
<br>
<sub>HogWatch · Cross-Platform Native System Monitor · Copyright © 2026 HogWatch Authors</sub>
</div>
