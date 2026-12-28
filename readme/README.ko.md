<div align="center">

<img src="../website/assets/app-icon.png" width="104" height="104" alt="HogWatch 로고">

# HogWatch

**고밀도 실시간 크로스 플랫폼 시스템 모니터 · macOS · Windows 10/11 · Linux**

<p align="center">
  <a href="../README.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/languages/en-inactive-dark.svg"><img src="../docs/images/languages/en-inactive-light.svg" alt="English" height="32"></picture></a>
  <a href="README.zh-CN.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/languages/zh-CN-inactive-dark.svg"><img src="../docs/images/languages/zh-CN-inactive-light.svg" alt="简体中文" height="32"></picture></a>
  <a href="README.zh-TW.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/languages/zh-TW-inactive-dark.svg"><img src="../docs/images/languages/zh-TW-inactive-light.svg" alt="繁體中文" height="32"></picture></a>
  <a href="README.ja.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/languages/ja-inactive-dark.svg"><img src="../docs/images/languages/ja-inactive-light.svg" alt="日本語" height="32"></picture></a>
  <br>
  <a href="#hogwatch"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/languages/ko-active-dark.svg"><img src="../docs/images/languages/ko-active-light.svg" alt="한국어" height="32"></picture></a>
  <a href="README.es.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/languages/es-inactive-dark.svg"><img src="../docs/images/languages/es-inactive-light.svg" alt="Español" height="32"></picture></a>
  <a href="README.de.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/languages/de-inactive-dark.svg"><img src="../docs/images/languages/de-inactive-light.svg" alt="Deutsch" height="32"></picture></a>
  <a href="README.fr.md"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/languages/fr-inactive-dark.svg"><img src="../docs/images/languages/fr-inactive-light.svg" alt="Français" height="32"></picture></a>
</p>

<a href="https://thelastsheep.github.io/hogwatch/"><picture><source media="(prefers-color-scheme: dark)" srcset="../docs/images/website/ko-dark.svg"><img src="../docs/images/website/ko-light.svg" alt="공식 웹사이트 & 인터랙티브 데모" height="40"></picture></a>

[![최신 릴리스](https://img.shields.io/github/v/release/TheLastSheep/hogwatch?include_prereleases&sort=semver&label=%EB%A6%B4%EB%A6%AC%EC%8A%A4&color=2f80ed)](https://github.com/TheLastSheep/hogwatch/releases)
[![다운로드](https://img.shields.io/github/downloads/TheLastSheep/hogwatch/total?label=%EB%8B%A4%EC%9A%B4%EB%A1%9C%EB%93%9C&color=2ea44f)](https://github.com/TheLastSheep/hogwatch/releases)
[![플랫폼](https://img.shields.io/badge/%ED%94%8C%EB%9E%AB%ED%8F%BC-macOS%20%C2%B7%20Win%2010%2F11%20%C2%B7%20Linux-0ea5e9)](#download)
[![라이선스](https://img.shields.io/badge/%EB%9D%BC%EC%9D%B4%EC%84%A0%EC%8A%A4-AGPL--3.0--only-A42E2B?logo=gnu&logoColor=white)](../LICENSE)
[![Windows CI](https://github.com/TheLastSheep/hogwatch/actions/workflows/windows-ci.yml/badge.svg)](https://github.com/TheLastSheep/hogwatch/actions/workflows/windows-ci.yml)
[![Linux CI](https://github.com/TheLastSheep/hogwatch/actions/workflows/linux-ci.yml/badge.svg)](https://github.com/TheLastSheep/hogwatch/actions/workflows/linux-ci.yml)

[기능](#features) · [비교](#comparison) · [7가지 테마](#themes) · [다운로드](#download) · [단축키](#shortcuts) · [소스 빌드](#build) · [AI MCP](#mcp)

</div>

<br>

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="../website/assets/screens/processes-dark.png">
  <img src="../website/assets/screens/processes-light.png" alt="라이트/다크 자동 전환 및 실시간 히트맵 색상을 지원하는 HogWatch 프로세스 화면">
</picture>

<br>

**HogWatch**는 macOS, Windows, Linux용 네이티브 시스템 모니터 및 성능 진단 워크벤치입니다. macOS([`Sources/`](../Sources))는 Swift 6 + SwiftUI로 Darwin / Mach / `libproc` / IOKit에 직접 연결되며(`AGPL-3.0-only`), Windows 10/11([`windows/`](../windows), Git 서브모듈 → [`TheLastSheep/Argus`](https://github.com/TheLastSheep/Argus))은 [Ray-lea/Argus](https://github.com/Ray-lea/Argus)(`© 2026 Argus contributors`, `GNU AGPL-3.0-or-later`, Rust + GPUI Kit)를 기반으로 통합되었고, Linux([`linux/`](../linux))는 [`spec/`](../spec/README.md)에 따라 Rust + `egui`/`eframe`으로 구현되었습니다(`AGPL-3.0-only`). 세 플랫폼 모두 텔레메트리가 없습니다.

<a id="comparison"></a>

## ⚡ 기본 작업 관리자와의 비교

| 비교 항목 | HogWatch | OS 기본 작업 관리자 / 활성 상태 보기 |
| --- | --- | --- |
| **지원 OS** | macOS + Windows 10/11 (`x64`/`ARM64`) + Linux (`x86_64`/`ARM64`) | 단일 운영체제 전용 |
| **히스토리 기록** | SQLite WAL 5초 단위 집계 저장 (30일 보관, 절전 구간 표시, 30×24 히트맵) | 최근 수십 초 실시간 그래프만 표시, 종료 시 초기화 |
| **하이브리드 코어 & 센서** | P/E 코어 구분, 패키지 전력, CPU 온도, GPU VRAM 및 볼륨 통계 | 일부 OS에서 P/E 코어 그룹화 및 전력·디스크 상태 미지원 |
| **심층 진단 도구** | 파일 드래그 잠금 프로세스 탐색, 실시간 TCP/UDP 소켓, 60초 프로세스 그래프 | 리소스 모니터 또는 CLI(`lsof`, `netstat`) 별도 실행 필요 |
| **테마 & 상주 UI** | 라이트/다크 7종 테마, 5가지 트레이(달리는 고양이 포함), 반투명 플로팅 HUD | 고정 OS UI, 커스텀 HUD 및 애니메이션 트레이 미지원 |
| **AI MCP 연동** | 기본 비활성화된 로컬 읽기 전용 `--mcp` 서버 (경로·IP/MAC·SID 자동 마스킹) | 네이티브 AI 읽기 전용 진단 프로토콜 없음 |

<a id="features"></a>

## ✨ 주요 기능

<table>
<tr>
<td width="50%" valign="top">
<b>🧩 프로세스 관리 &amp; 히트맵 보기</b><br>
앱별 그룹 / 트리 / 평면 목록 보기와 실시간 히트맵 셀 음영을 제공합니다. 60초 CPU/메모리 스파크라인과 핸들·메모리 누수 경고를 확인하고 종료, 일시정지/재개, 우선순위, 에코 모드(macOS <code>PRIO_DARWIN_BG</code>, Windows <code>EcoQoS</code>, Linux <code>nice</code> + <code>SCHED_BATCH</code>)를 제어할 수 있습니다.
</td>
<td width="50%" valign="top">
<b>📊 성능 &amp; 하이브리드 P/E 토폴로지</b><br>
성능 코어(P-Core)와 효율 코어(E-Core)별 실시간 부하를 클럭 속도, 패키지 소비 전력, 코어 온도, 메모리 구성 막대, 디스크 I/O 및 볼륨 용량, 네트워크 속도(<code>B/s</code> / <code>bps</code>), GPU·배터리 상태와 함께 시각화합니다.
</td>
</tr>
<tr>
<td width="50%" valign="top">
<b>🕰️ 30일 SQLite 히스토리 &amp; 히트맵</b><br>
SQLite WAL 엔진이 5초 간격 시스템 지표와 25초 이상 절전 간격을 30일간 자동 보관합니다. 타임라인의 특정 시점을 클릭해 당시 최다 리소스 점유 프로세스와 30×24 시간대 히트맵을 즉시 조회하세요.
</td>
<td width="50%" valign="top">
<b>🔍 파일 잠금 검사 &amp; 연결 감사</b><br>
삭제되지 않는 파일이나 폴더를 창에 끌어다 놓으면 <code>libproc</code> / Windows Restart Manager / <code>/proc/&lt;pid&gt;/fd</code>로 점유 프로세스를 즉시 찾습니다. 실시간 TCP/UDP/IPv6 소켓 목록도 포트와 PID로 빠르게 검색할 수 있습니다.
</td>
</tr>
<tr>
<td width="50%" valign="top">
<b>🛠️ 시스템 서비스 &amp; 시작 프로그램</b><br>
macOS <code>launchd</code>, Windows <code>SCM</code> 서비스·레지스트리·작업 스케줄러, Linux <code>systemd</code>·XDG <code>.desktop</code>·<code>crontab</code>을 하나의 통합 화면에서 시작·중지·활성화 관리합니다.
</td>
<td width="50%" valign="top">
<b>🐱 5가지 트레이 &amp; 데스크톱 HUD</b><br>
퍼센트 배지, 미니 막대 그래프, CPU 부하에 따라 속도가 변하는 달리는 고양이 애니메이션 등 5가지 트레이 스타일을 제공하며, <code>--hidden</code> 백그라운드 실행과 <kbd>Ctrl</kbd>+<kbd>Shift</kbd>+<kbd>H</kbd> / <kbd>⌃⌥⎋</kbd> 호출을 지원합니다.
</td>
</tr>
</table>

<a id="mcp"></a>

<details>
<summary><b>🤖 AI 클라이언트에 HogWatch 연결하기 (로컬 읽기 전용 AI MCP · 펼치기)</b></summary>

<br>

설정 화면에서 **AI 액세스**를 켠 뒤 `--mcp`(stdio 또는 로컬 보안 IPC: macOS/Linux `0600` Unix 소켓, Windows 현재 사용자 SID DACL + `PIPE_REJECT_REMOTE_CLIENTS` Named Pipe)로 MCP 클라이언트에 등록하세요:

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

- **macOS 경로**: `/Applications/HogWatch.app/Contents/MacOS/HogWatch`
- **Windows 경로**: `C:\\Program Files\\HogWatch\\hogwatch-app.exe`
- **10개 읽기 전용 도구**: `system_overview`, `query_processes`, `inspect_process`, `history_catalog`, `history_timeseries`, `history_anomalies`, `history_top_processes`, `history_snapshot_at`, `launchd_services`, `login_and_startup_items`.
- **개인정보 보호 규칙**: CLI 비밀 인자, 사용자 경로(`/Users/<user>`, `/home/<user>`, `C:\Users\<user>`), IP/MAC, SID, 일련번호, 열린 파일 목록을 자동 마스킹합니다. 읽기 전용이므로 프로세스 종료나 설정 변경은 불가능합니다.

</details>

<a id="themes"></a>

## 🎨 7가지 UI 테마 갤러리

[`spec/theme-tokens.json`](../spec/theme-tokens.json)에서 색상 팔레트, 모서리 둥글기, 그림자 및 히트맵 공식을 통합 관리하며 7종 모두 라이트/다크 모드를 지원합니다:

<table>
<tr>
<td width="50%" valign="top"><img src="../website/assets/screens/processes-light.png" alt="Obsidian Deck Light"><br><b>Obsidian Deck · 라이트</b> — 선명한 대비와 정갈한 숫자 중심 테이블</td>
<td width="50%" valign="top"><img src="../website/assets/screens/theme-apple-vibrancy-dark.png" alt="Apple Vibrancy"><br><b>Apple Vibrancy</b> — 네이티브 반투명 레이어와 은은한 시안 글로우</td>
</tr>
<tr>
<td width="50%" valign="top"><img src="../website/assets/screens/theme-aurora-glass-dark.png" alt="Aurora Glass"><br><b>Aurora Glass</b> — 3개의 방사형 앰비언트 오브가 비치는 글래스모피즘</td>
<td width="50%" valign="top"><img src="../website/assets/screens/theme-carbon-dark.png" alt="Carbon Precision"><br><b>Carbon Precision</b> — 눈부심이 적은 차콜 톤과 1px 정밀 테두리</td>
</tr>
<tr>
<td width="50%" valign="top"><img src="../website/assets/screens/theme-material-light.png" alt="Material Tonal"><br><b>Material Tonal</b> — 그림자 없는 톤 계층 구조와 필 컨트롤</td>
<td width="50%" valign="top"><img src="../website/assets/screens/theme-swiss-light.png" alt="Swiss Editorial"><br><b>Swiss Editorial</b> — 직각 종이 질감, 헤어라인 그리드, 절제된 강조색</td>
</tr>
<tr>
<td width="50%" valign="top"><img src="../website/assets/screens/theme-neobrutal-light.png" alt="Neo-Brutalism"><br><b>Neo-Brutalism</b> — 고채도 컬러, 굵은 잉크 테두리, 하드 드롭 섀도우</td>
<td width="50%" valign="top"><img src="../website/assets/screens/theme-settings-gallery-dark.png" alt="Settings Gallery"><br><b>테마 설정 갤러리</b> — 7가지 테마 실시간 미리보기 및 JSON 내보내기/가져오기</td>
</tr>
</table>

<a id="download"></a>

## 📦 다운로드 & 지원 플랫폼

[GitHub Releases](https://github.com/TheLastSheep/hogwatch/releases/latest)에서 아키텍처별 사전 빌드 바이너리와 `SHA256SUMS.txt`를 다운로드하거나 [공식 웹사이트](https://thelastsheep.github.io/hogwatch/)에서 데모를 체험하세요.

**패키지 매니저로 간편 설치 (macOS):**

```bash
# macOS (Apple Silicon & Intel · Homebrew)
brew install --cask thelastsheep/tap/hogwatch
```

> **Windows 10/11 (`x64` & `ARM64`):** 기존 자체 빌드 Windows 배포(`v1.0.0`)는 종료·아카이브되었습니다. Windows 버전은 [Ray-lea/Argus](https://github.com/Ray-lea/Argus) 포크인 [`windows/`](../windows) 서브모듈([`TheLastSheep/Argus`](https://github.com/TheLastSheep/Argus))을 사용합니다.

| 플랫폼 | 타겟 아키텍처 | 소스 디렉터리 | 스택 및 지원 범위 |
| --- | --- | --- | --- |
| **macOS 14+** (Apple Silicon & Intel) | `arm64`, `x86_64` | [`Sources/`](../Sources) | SwiftUI + Mach / IOKit / `libproc`, P/E 코어, `launchd`, `PRIO_DARWIN_BG` (`AGPL-3.0-only`) |
| **Windows 10/11 64-bit (`x64`)** | `x86_64-pc-windows-msvc` | [`windows/`](../windows) | [Ray-lea/Argus](https://github.com/Ray-lea/Argus) 파생 (`TheLastSheep/Argus`, Rust + GPUI Kit, `AGPL-3.0-or-later`) |
| **Windows 10/11 `ARM64`** | `aarch64-pc-windows-msvc` | [`windows/`](../windows) | [Ray-lea/Argus](https://github.com/Ray-lea/Argus) 파생 (`TheLastSheep/Argus`, Rust + GPUI Kit, `AGPL-3.0-or-later`) |
| **Linux (`x86_64`)** | `x86_64-unknown-linux-gnu` | [`linux/`](../linux) | X11 / Wayland, `egui`/`eframe`, `/proc`·`/sys`, DRM GPU, RAPL, `systemd`, `ksni` 트레이 (`AGPL-3.0-only`) |
| **Linux `ARM64`** | `aarch64-unknown-linux-gnu` | [`linux/`](../linux) | Raspberry Pi / ARM 서버용 `cpu_capacity` big.LITTLE 네이티브 지원 (`AGPL-3.0-only`) |

<a id="shortcuts"></a>

## 🔑 단축키

| 동작 | macOS | Windows & Linux |
| --- | --- | --- |
| 9개 페이지 전환 | <kbd>⌘</kbd>+<kbd>1</kbd> … <kbd>⌘</kbd>+<kbd>9</kbd> | <kbd>Ctrl</kbd>+<kbd>1</kbd> … <kbd>Ctrl</kbd>+<kbd>9</kbd> |
| 이전 / 다음 페이지 | <kbd>⌃</kbd>+<kbd>⇧</kbd>+<kbd>Tab</kbd> / <kbd>⌃</kbd>+<kbd>Tab</kbd> | <kbd>Ctrl</kbd>+<kbd>Shift</kbd>+<kbd>Tab</kbd> / <kbd>Ctrl</kbd>+<kbd>Tab</kbd> |
| 전역 창 표시 / 숨기기 | <kbd>⌃</kbd>+<kbd>⌥</kbd>+<kbd>⎋</kbd> | <kbd>Ctrl</kbd>+<kbd>Shift</kbd>+<kbd>H</kbd> |
| 검색 포커스 / 새 작업 실행 | <kbd>⌘</kbd>+<kbd>F</kbd> / <kbd>⌘</kbd>+<kbd>N</kbd> | <kbd>Ctrl</kbd>+<kbd>F</kbd> / <kbd>Ctrl</kbd>+<kbd>N</kbd> |
| 일반 종료 / 강제 종료 | <kbd>⌘</kbd>+<kbd>⌫</kbd> / <kbd>⇧</kbd>+<kbd>⌘</kbd>+<kbd>⌫</kbd> | <kbd>Delete</kbd> / <kbd>Shift</kbd>+<kbd>Delete</kbd> |
| 정렬 일시정지 / 시트 닫기 | <kbd>⌥</kbd> 길게 누르기 / <kbd>Esc</kbd> | <kbd>Alt</kbd> 길게 누르기 / <kbd>Esc</kbd> |

<a id="build"></a>

## 🔧 소스에서 빌드

### 1. macOS (Xcode 16+ / Swift 6 / macOS 14+)

```bash
DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer swift test
bash scripts/build-app.sh
open dist/HogWatch.app
```

### 2. Windows 10 / 11 (Argus 포크 서브모듈 · Rust + GPUI Kit)

```powershell
git submodule update --init --recursive
cd windows
node scripts/build.mjs --arch x64       # 또는 --arch arm64 / --installer
```

### 3. Linux (X11 / Wayland, Ubuntu / Debian / Arch 등)

```bash
cd linux
cargo clippy --workspace --all-targets -- -D warnings
cargo test --workspace
cargo build --release -p hogwatch-app
./target/release/hogwatch-app --hidden
```

> 저장소 구조: [`Sources/`](../Sources) & [`Tests/`](../Tests)(macOS SwiftUI 앱), [`windows/`](../windows)(`TheLastSheep/Argus` 서브모듈, [Ray-lea/Argus](https://github.com/Ray-lea/Argus) 파생, `AGPL-3.0-or-later`), [`linux/`](../linux)(Linux용 5-crate Rust 워크스페이스, `AGPL-3.0-only`), [`spec/`](../spec)(macOS / Linux 공통 사양), [`website/`](../website)(정적 웹사이트), [`.github/workflows/`](../.github/workflows)(CI 및 자동 릴리스).

## 🙏 감사의 글 & 기술 스택

| 구성 요소 / 영감 | 역할 |
| --- | --- |
| [Swift / SwiftUI](https://developer.apple.com/) | macOS 네이티브 UI 및 Darwin Mach / IOKit / `libproc` 수집기 |
| [egui / eframe](https://github.com/emilk/egui) | Linux(`linux/`) 고프레임 즉시 모드 GUI 엔진 |
| [windows-rs](https://github.com/microsoft/windows-rs) & [libc](https://github.com/rust-lang/libc) | 네이티브 OS 바인딩 (`windows/` Argus 포크 · `linux/` `/proc`·`statvfs`) |
| [rusqlite](https://github.com/rusqlite/rusqlite) & [tray-icon](https://github.com/tauri-apps/tray-icon) (`ksni`) | 내장 30일 SQLite WAL 히스토리 엔진 & 순수 Rust Linux D-Bus 트레이 |
| [cargo-deny](https://github.com/EmbarkStudios/cargo-deny) | [`linux/deny.toml`](../linux/deny.toml) 기반 Linux 의존성 라이선스 검증 |
| [Ray-lea/Argus](https://github.com/Ray-lea/Argus) | Windows 상류 구현 (`windows/` 서브모듈, `© 2026 Argus contributors`, `AGPL-3.0-or-later`, Rust + GPUI Kit) |

## ⭐ Star 추이

HogWatch가 시스템 모니터링에 도움이 되었다면 Star ⭐로 프로젝트를 응원해 주세요:

<a href="https://www.star-history.com/#TheLastSheep/hogwatch&Date">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="https://api.star-history.com/svg?repos=TheLastSheep/hogwatch&type=Date&theme=dark">
    <img src="https://api.star-history.com/svg?repos=TheLastSheep/hogwatch&type=Date" alt="HogWatch Star History">
  </picture>
</a>

## 📄 라이선스 및 상표

HogWatch macOS(`Sources/`)와 Linux(`linux/`)는 [GNU Affero General Public License v3.0 (`AGPL-3.0-only`)](../LICENSE)에 따라 무료 배포되며 텔레메트리가 없습니다. Windows(`windows/` 서브모듈 → [`TheLastSheep/Argus`](https://github.com/TheLastSheep/Argus))는 [Ray-lea/Argus](https://github.com/Ray-lea/Argus)(`© 2026 Argus contributors`) 파생으로 상류 [`GNU AGPL-3.0-or-later`](../windows/LICENSE) 및 [`THIRD-PARTY-NOTICES.txt`](../windows/THIRD-PARTY-NOTICES.txt)를 유지합니다. 이름 및 마스코트 규정은 [TRADEMARKS.md](../TRADEMARKS.md)를 확인하세요.

<div align="center">
<br>
<sub>HogWatch · Cross-Platform Native System Monitor · Copyright © 2026 HogWatch Authors</sub>
</div>
