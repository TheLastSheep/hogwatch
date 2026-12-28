<div align="center">

<img src="../website/assets/app-icon.png" width="104" height="104" alt="Logo HogWatch">

# HogWatch

**Moniteur système natif multiplateforme haute densité · macOS · Windows 10/11 · Linux**

<p align="center">
  <a href="../README.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/languages/en-inactive-dark.svg"><img src="../docs/images/languages/en-inactive-light.svg" alt="English" height="32"></picture></a>
  <a href="README.zh-CN.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/languages/zh-CN-inactive-dark.svg"><img src="../docs/images/languages/zh-CN-inactive-light.svg" alt="简体中文" height="32"></picture></a>
  <a href="README.zh-TW.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/languages/zh-TW-inactive-dark.svg"><img src="../docs/images/languages/zh-TW-inactive-light.svg" alt="繁體中文" height="32"></picture></a>
  <a href="README.ja.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/languages/ja-inactive-dark.svg"><img src="../docs/images/languages/ja-inactive-light.svg" alt="日本語" height="32"></picture></a>
  <br>
  <a href="README.ko.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/languages/ko-inactive-dark.svg"><img src="../docs/images/languages/ko-inactive-light.svg" alt="한국어" height="32"></picture></a>
  <a href="README.es.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/languages/es-inactive-dark.svg"><img src="../docs/images/languages/es-inactive-light.svg" alt="Español" height="32"></picture></a>
  <a href="README.de.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/languages/de-inactive-dark.svg"><img src="../docs/images/languages/de-inactive-light.svg" alt="Deutsch" height="32"></picture></a>
  <a href="#hogwatch"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/languages/fr-active-dark.svg"><img src="../docs/images/languages/fr-active-light.svg" alt="Français" height="32"></picture></a>
</p>

<a href="https://thelastsheep.github.io/hogwatch/"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/website/fr-dark.svg"><img src="../docs/images/website/fr-light.svg" alt="Site web & démo interactive" height="40"></picture></a>

[![Dernière version](https://img.shields.io/github/v/release/TheLastSheep/hogwatch?include_prereleases&sort=semver&label=Version&color=2f80ed)](https://github.com/TheLastSheep/hogwatch/releases)
[![Téléchargements](https://img.shields.io/github/downloads/TheLastSheep/hogwatch/total?label=T%C3%A9l%C3%A9chargements&color=2ea44f)](https://github.com/TheLastSheep/hogwatch/releases)
[![Plateformes](https://img.shields.io/badge/Plateformes-macOS%20%C2%B7%20Win%2010%2F11%20%C2%B7%20Linux-0ea5e9)](#download)
[![Licence](https://img.shields.io/badge/Licence-AGPL--3.0--only-A42E2B?logo=gnu&logoColor=white)](../LICENSE)
[![Windows CI](https://github.com/TheLastSheep/hogwatch/actions/workflows/windows-ci.yml/badge.svg)](https://github.com/TheLastSheep/hogwatch/actions/workflows/windows-ci.yml)
[![Linux CI](https://github.com/TheLastSheep/hogwatch/actions/workflows/linux-ci.yml/badge.svg)](https://github.com/TheLastSheep/hogwatch/actions/workflows/linux-ci.yml)

[Fonctionnalités](#features) · [Comparatif](#comparison) · [7 Thèmes](#themes) · [Télécharger](#download) · [Raccourcis](#shortcuts) · [Compiler](#build) · [AI MCP](#mcp)

</div>

<br>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../website/assets/screens/processes-dark.png">
  <img src="../website/assets/screens/processes-light.png" alt="Vue Processus de HogWatch avec adaptation clair/sombre et carte thermique en direct">
</picture>

<br>

**HogWatch** est un moniteur système natif et un atelier de diagnostic multiplateforme : macOS ([`Sources/`](../Sources)) s'appuie sur Swift 6 + SwiftUI reliés directement à Darwin / Mach / `libproc` / IOKit (`AGPL-3.0-only`) ; Windows 10/11 ([`windows/`](../windows), sous-module Git → [`TheLastSheep/Argus`](https://github.com/TheLastSheep/Argus)) est dérivé de [Ray-lea/Argus](https://github.com/Ray-lea/Argus) (`© 2026 Argus contributors`, `GNU AGPL-3.0-or-later`, Rust + GPUI Kit) ; et Linux ([`linux/`](../linux)) est implémenté en Rust + `egui`/`eframe` selon [`spec/`](../spec/README.md) (`AGPL-3.0-only`). Zéro télémétrie sur les trois plateformes.

<a id="comparison"></a>

## ⚡ Face aux gestionnaires de tâches intégrés

| Capacité | HogWatch | Gestionnaire / Moniteur natif de l'OS |
| --- | --- | --- |
| **Systèmes supportés** | macOS + Windows 10/11 (`x64`/`ARM64`) + Linux (`x86_64`/`ARM64`) | Limité à un seul système d'exploitation |
| **Historique** | SQLite WAL toutes les 5 s sur 30 jours, marques de veille & carte 30×24 | Courbes limitées à ~60 s, perdues au redémarrage |
| **Cœurs hybrides & capteurs** | Cœurs P/E, puissance en watts, température CPU, VRAM GPU et volumes | Absence fréquente du détail P/E, des watts ou de la santé disque |
| **Outils de diagnostic** | Glisser-déposer pour verrous de fichiers, sockets TCP/UDP, courbes 60 s | Nécessite des outils externes (`Moniteur de ressources`, `lsof`, `netstat`) |
| **Thèmes & HUD bureau** | 7 thèmes clair/sombre, 5 icônes barre d'état (dont Running Cat), HUD flottant | Apparence figée sans HUD ni icônes animées |
| **Intégration AI MCP** | Serveur local `--mcp` en lecture seule désactivé par défaut avec masquage strict | Aucun protocole natif d'inspection IA en lecture seule |

<a id="features"></a>

## ✨ Fonctionnalités

<table>
<tr>
<td width="50%" valign="top">
<b>🧩 Gestion des processus &amp; cartes thermiques</b><br>
Basculez entre vues par application, arborescence ou liste plate avec coloration thermique, graphiques 60 s et alertes de fuites. Prend en charge l'arrêt, la suspension/reprise, la priorité et le mode Éco (macOS <code>PRIO_DARWIN_BG</code>, Windows <code>EcoQoS</code>, Linux <code>nice</code> + <code>SCHED_BATCH</code>).
</td>
<td width="50%" valign="top">
<b>📊 Performances &amp; topologie P/E</b><br>
Affiche la charge de chaque cœur Performance (P) et Efficacité (E), la fréquence, la consommation, les températures, la répartition mémoire, les E/S disques, les débits réseau (<code>B/s</code> / <code>bps</code>), le GPU et la santé batterie.
</td>
</tr>
<tr>
<td width="50%" valign="top">
<b>🕰️ Historique SQLite 30 jours</b><br>
Enregistre des agrégats toutes les 5 s en SQLite WAL avec marquage automatique des mises en veille &gt;25 s sur 30 jours glissants. Cliquez sur n'importe quel instant passé pour revoir les processus les plus actifs.
</td>
<td width="50%" valign="top">
<b>🔍 Verrous de fichiers &amp; sockets</b><br>
Déposez un fichier verrouillé dans la fenêtre pour identifier instantanément le processus responsable via <code>libproc</code>, Windows Restart Manager ou <code>/proc/&lt;pid&gt;/fd</code>, et filtrez les sockets TCP/UDP/IPv6 en direct.
</td>
</tr>
<tr>
<td width="50%" valign="top">
<b>🛠️ Services &amp; démarrage système</b><br>
Gérez dans une interface unifiée les agents <code>launchd</code> (macOS), services <code>SCM</code> et tâches planifiées (Windows), ainsi que les unités <code>systemd</code> / XDG <code>.desktop</code> / <code>crontab</code> (Linux).
</td>
<td width="50%" valign="top">
<b>🐱 5 styles de barre &amp; HUD bureau</b><br>
Pourcentage chiffré, mini-barres ou chat qui court animé selon l'usage CPU, démarrage discret <code>--hidden</code>, HUD transparent flottant et raccourci global <kbd>Ctrl</kbd>+<kbd>Shift</kbd>+<kbd>H</kbd> / <kbd>⌃⌥⎋</kbd>.
</td>
</tr>
</table>

<a id="mcp"></a>

<details>
<summary><b>🤖 Connecter HogWatch aux clients IA (AI MCP local en lecture seule · Déplier)</b></summary>

<br>

Activez **Accès IA** dans les réglages puis ajoutez `--mcp` à votre client MCP (macOS et Linux utilisent un socket Unix local `0600` ; Windows crée un Named Pipe protégé par ACL SID utilisateur et `PIPE_REJECT_REMOTE_CLIENTS`) :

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

- **Chemin macOS** : `/Applications/HogWatch.app/Contents/MacOS/HogWatch`
- **Chemin Windows** : `C:\\Program Files\\HogWatch\\hogwatch-app.exe`
- **10 outils en lecture seule** : `system_overview`, `query_processes`, `inspect_process`, `history_catalog`, `history_timeseries`, `history_anomalies`, `history_top_processes`, `history_snapshot_at`, `launchd_services`, `login_and_startup_items`.
- **Confidentialité garantie** : masque automatiquement secrets CLI, chemins utilisateur (`/Users/<user>`, `/home/<user>`, `C:\Users\<user>`), adresses IP/MAC, SID, numéros de série et fichiers ouverts. Lecture seule stricte.

</details>

<a id="themes"></a>

## 🎨 Galerie des 7 thèmes d'interface

Pilotés par [`spec/theme-tokens.json`](../spec/theme-tokens.json) avec cohérence claire et sombre sur macOS, Windows et Linux :

<table>
<tr>
<td width="50%" valign="top"><img src="../website/assets/screens/processes-light.png" alt="Obsidian Deck Light"><br><b>Obsidian Deck · Clair</b> — Contraste élevé et tableaux numériques lisibles</td>
<td width="50%" valign="top"><img src="../website/assets/screens/theme-apple-vibrancy-dark.png" alt="Apple Vibrancy"><br><b>Apple Vibrancy</b> — Profondeur translucide native et halo cyan discret</td>
</tr>
<tr>
<td width="50%" valign="top"><img src="../website/assets/screens/theme-aurora-glass-dark.png" alt="Aurora Glass"><br><b>Aurora Glass</b> — Trois orbes radiaux sous des cartes en verre dépoli</td>
<td width="50%" valign="top"><img src="../website/assets/screens/theme-carbon-dark.png" alt="Carbon Precision"><br><b>Carbon Precision</b> — Surfaces anthracite anti-reflets et bordures nettes 1px</td>
</tr>
<tr>
<td width="50%" valign="top"><img src="../website/assets/screens/theme-material-light.png" alt="Material Tonal"><br><b>Material Tonal</b> — Élévation tonale sans ombres et boutons pilules</td>
<td width="50%" valign="top"><img src="../website/assets/screens/theme-swiss-light.png" alt="Swiss Editorial"><br><b>Swiss Editorial</b> — Grille typographique épurée aux filets précis</td>
</tr>
<tr>
<td width="50%" valign="top"><img src="../website/assets/screens/theme-neobrutal-light.png" alt="Neo-Brutalism"><br><b>Neo-Brutalism</b> — Couleurs franches, contours épais et ombres marquées</td>
<td width="50%" valign="top"><img src="../website/assets/screens/theme-settings-gallery-dark.png" alt="Settings Gallery"><br><b>Galerie des thèmes</b> — Aperçu en direct et import/export JSON</td>
</tr>
</table>

<a id="download"></a>

## 📦 Téléchargement & plateformes supportées

Récupérez les binaires précompilés et `SHA256SUMS.txt` sur [GitHub Releases](https://github.com/TheLastSheep/hogwatch/releases/latest) ou testez la démo sur le [Site officiel](https://thelastsheep.github.io/hogwatch/).

**Installation via gestionnaire de paquets (macOS) :**

```bash
# macOS (Apple Silicon & Intel · Homebrew)
brew install --cask thelastsheep/tap/hogwatch
```

> **Windows 10/11 (`x64` & `ARM64`) :** Les anciens binaires Windows autonomes (`v1.0.0`) ont été retirés. Windows repose désormais sur notre fork de [Ray-lea/Argus](https://github.com/Ray-lea/Argus) dans [`windows/`](../windows) ([`TheLastSheep/Argus`](https://github.com/TheLastSheep/Argus)).

| Plateforme | Architecture cible | Dossier | Détails d'exécution |
| --- | --- | --- | --- |
| **macOS 14+** (Apple Silicon & Intel) | `arm64`, `x86_64` | [`Sources/`](../Sources) | SwiftUI + Mach / IOKit / `libproc`, cœurs P/E, `launchd`, `PRIO_DARWIN_BG` (`AGPL-3.0-only`) |
| **Windows 10/11 64-bit (`x64`)** | `x86_64-pc-windows-msvc` | [`windows/`](../windows) | Dérivé de [Ray-lea/Argus](https://github.com/Ray-lea/Argus) (`TheLastSheep/Argus`, Rust + GPUI Kit, `AGPL-3.0-or-later`) |
| **Windows 10/11 `ARM64`** | `aarch64-pc-windows-msvc` | [`windows/`](../windows) | Dérivé de [Ray-lea/Argus](https://github.com/Ray-lea/Argus) (`TheLastSheep/Argus`, Rust + GPUI Kit, `AGPL-3.0-or-later`) |
| **Linux (`x86_64`)** | `x86_64-unknown-linux-gnu` | [`linux/`](../linux) | X11 / Wayland, `egui`/`eframe`, `/proc`·`/sys`, DRM GPU, RAPL, `systemd`, barre `ksni` (`AGPL-3.0-only`) |
| **Linux `ARM64`** | `aarch64-unknown-linux-gnu` | [`linux/`](../linux) | Support natif big.LITTLE (`cpu_capacity`) pour Raspberry Pi et serveurs ARM (`AGPL-3.0-only`) |

<a id="shortcuts"></a>

## 🔑 Raccourcis clavier

| Action | macOS | Windows & Linux |
| --- | --- | --- |
| Changer parmi les 9 vues | <kbd>⌘</kbd>+<kbd>1</kbd> … <kbd>⌘</kbd>+<kbd>9</kbd> | <kbd>Ctrl</kbd>+<kbd>1</kbd> … <kbd>Ctrl</kbd>+<kbd>9</kbd> |
| Page précédente / suivante | <kbd>⌃</kbd>+<kbd>⇧</kbd>+<kbd>Tab</kbd> / <kbd>⌃</kbd>+<kbd>Tab</kbd> | <kbd>Ctrl</kbd>+<kbd>Shift</kbd>+<kbd>Tab</kbd> / <kbd>Ctrl</kbd>+<kbd>Tab</kbd> |
| Afficher / masquer la fenêtre | <kbd>⌃</kbd>+<kbd>⌥</kbd>+<kbd>⎋</kbd> | <kbd>Ctrl</kbd>+<kbd>Shift</kbd>+<kbd>H</kbd> |
| Rechercher / nouvelle tâche | <kbd>⌘</kbd>+<kbd>F</kbd> / <kbd>⌘</kbd>+<kbd>N</kbd> | <kbd>Ctrl</kbd>+<kbd>F</kbd> / <kbd>Ctrl</kbd>+<kbd>N</kbd> |
| Quitter / forcer l'arrêt | <kbd>⌘</kbd>+<kbd>⌫</kbd> / <kbd>⇧</kbd>+<kbd>⌘</kbd>+<kbd>⌫</kbd> | <kbd>Delete</kbd> / <kbd>Shift</kbd>+<kbd>Delete</kbd> |
| Figer le tri / fermer le panneau | Maintenir <kbd>⌥</kbd> / <kbd>Esc</kbd> | Maintenir <kbd>Alt</kbd> / <kbd>Esc</kbd> |

<a id="build"></a>

## 🔧 Compiler depuis les sources

### 1. macOS (Xcode 16+ / Swift 6 / macOS 14+)

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test
bash scripts/build-app.sh
open dist/HogWatch.app
```

### 2. Windows 10 / 11 (Sous-module fork Argus · Rust + GPUI Kit)

```powershell
git submodule update --init --recursive
cd windows
node scripts/build.mjs --arch x64       # ou --arch arm64 / --installer
```

### 3. Linux (X11 / Wayland, Ubuntu / Debian / Arch)

```bash
cd linux
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace
cargo build --release -p hogwatch-app
./target/release/hogwatch-app --hidden
```

> Structure du dépôt : [`Sources/`](../Sources) & [`Tests/`](../Tests) (app SwiftUI), [`windows/`](../windows) (sous-module `TheLastSheep/Argus`, dérivé de [Ray-lea/Argus](https://github.com/Ray-lea/Argus), `AGPL-3.0-or-later`), [`linux/`](../linux) (workspace Rust à 5 crates pour Linux, `AGPL-3.0-only`), [`spec/`](../spec) (contrats macOS/Linux), [`website/`](../website) (site web) et [`.github/workflows/`](../.github/workflows) (CI & releases).

## 🙏 Remerciements & pile technique

| Composant / Inspiration | Rôle |
| --- | --- |
| [Swift / SwiftUI](https://developer.apple.com/) | Interface native macOS et sondes Darwin Mach / IOKit / `libproc` |
| [egui / eframe](https://github.com/emilk/egui) | Moteur d'interface immédiate haute fluidité pour Linux (`linux/`) |
| [windows-rs](https://github.com/microsoft/windows-rs) & [libc](https://github.com/rust-lang/libc) | Bindings natifs (`windows/` fork Argus & `linux/` `/proc`·`statvfs`) |
| [rusqlite](https://github.com/rusqlite/rusqlite) & [tray-icon](https://github.com/tauri-apps/tray-icon) (`ksni`) | Moteur SQLite WAL 30 jours et barre D-Bus en Rust pur pour Linux |
| [cargo-deny](https://github.com/EmbarkStudios/cargo-deny) | Vérification des licences Linux via [`linux/deny.toml`](../linux/deny.toml) |
| [Ray-lea/Argus](https://github.com/Ray-lea/Argus) | Implémentation Windows amont (sous-module `windows/`, `© 2026 Argus contributors`, `AGPL-3.0-or-later`, Rust + GPUI Kit) |

## ⭐ Évolution des Stars

Si HogWatch vous aide au quotidien, n'hésitez pas à soutenir le projet avec une étoile ⭐ :

<a href="https://www.star-history.com/#TheLastSheep/hogwatch&Date">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/svg?repos=TheLastSheep/hogwatch&type=Date&theme=dark">
    <img src="https://api.star-history.com/svg?repos=TheLastSheep/hogwatch&type=Date" alt="HogWatch Star History">
  </picture>
</a>

## 📄 Licence et marques

HogWatch macOS (`Sources/`) et Linux (`linux/`) sont publiés sous licence [GNU Affero General Public License v3.0 (`AGPL-3.0-only`)](../LICENSE) — gratuit, sans télémétrie ni mur payant. L'édition Windows (`windows/`, sous-module → [`TheLastSheep/Argus`](https://github.com/TheLastSheep/Argus)) dérive de [Ray-lea/Argus](https://github.com/Ray-lea/Argus) (`© 2026 Argus contributors`) et conserve la licence amont [`GNU AGPL-3.0-or-later`](../windows/LICENSE) ainsi que [`THIRD-PARTY-NOTICES.txt`](../windows/THIRD-PARTY-NOTICES.txt). Voir [TRADEMARKS.md](../TRADEMARKS.md) pour la marque et la mascotte.

<div align="center">
<br>
<sub>HogWatch · Cross-Platform Native System Monitor · Copyright © 2026 HogWatch Authors</sub>
</div>
