#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="${ROOT_DIR}/dist"
APP_DIR="${DIST_DIR}/HogWatch.app"
CONTENTS_DIR="${APP_DIR}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"
MASTER_ICON="${ROOT_DIR}/Sources/KernApp/Resources/AppIconMaster.png"

SKIP_BUILD=0
ICON_ONLY=0
TARGET_ARCH=""
SCRATCH_PATH="${HOGWATCH_SCRATCH_PATH:-}"
VERSION="${HOGWATCH_VERSION:-1.0.0}"
HOST_ARCH="$(uname -m)"

while [[ $# -gt 0 ]]; do
    case "$1" in
        --skip-build)
            SKIP_BUILD=1
            shift
            ;;
        --icon-only)
            ICON_ONLY=1
            shift
            ;;
        --arch)
            if [[ $# -lt 2 || -z "${2:-}" ]]; then
                echo "Missing value for --arch (expected arm64, x86_64, or universal)" >&2
                exit 1
            fi
            TARGET_ARCH="$2"
            shift 2
            ;;
        --scratch-path)
            SCRATCH_PATH="${2:-}"
            shift 2
            ;;
        --version)
            VERSION="${2:-1.0.0}"
            shift 2
            ;;
        -h|--help)
            cat <<'USAGE'
Usage: scripts/build-app.sh [--skip-build] [--icon-only] [--arch <arm64|x86_64|universal>] [--scratch-path <path>] [--version <ver>]

Builds the release binary (unless --skip-build), renders AppIcon.icns from
AppIconMaster.png via KernIconAssets, assembles dist/HogWatch.app, and ad-hoc signs it.
USAGE
            exit 0
            ;;
        *)
            echo "Unknown option: $1" >&2
            exit 1
            ;;
    esac
done

# Prefer Xcode developer toolchain when active CommandLineTools lacks SwiftUIMacros.
if [[ -z "${DEVELOPER_DIR:-}" ]]; then
    ACTIVE_DEV="$(xcode-select -p 2>/dev/null || true)"
    if [[ "$ACTIVE_DEV" == "/Library/Developer/CommandLineTools" && -d "/Applications/Xcode.app/Contents/Developer" ]]; then
        export DEVELOPER_DIR="/Applications/Xcode.app/Contents/Developer"
    fi
fi

TMP_WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/hogwatch-build.XXXXXX")"
cleanup() {
    rm -rf "$TMP_WORK_DIR"
}
trap cleanup EXIT

render_icns() {
    local output_icns="$1"
    local iconset_dir="${TMP_WORK_DIR}/AppIcon.iconset"
    local gen_main="${TMP_WORK_DIR}/IconGenMain.swift"
    local gen_bin="${TMP_WORK_DIR}/hogwatch-icon-gen"

    mkdir -p "$iconset_dir"

    cat > "$gen_main" <<'SWIFT'
import Foundation

@main
struct IconGenCLI {
    static func main() throws {
        guard CommandLine.arguments.count >= 3 else {
            fputs("Usage: hogwatch-icon-gen <master-png> <iconset-dir>\n", stderr)
            Foundation.exit(1)
        }
        let masterURL = URL(fileURLWithPath: CommandLine.arguments[1])
        let dir = URL(fileURLWithPath: CommandLine.arguments[2], isDirectory: true)
        let specs: [(String, Int)] = [
            ("icon_16x16.png", 16),
            ("icon_16x16@2x.png", 32),
            ("icon_32x32.png", 32),
            ("icon_32x32@2x.png", 64),
            ("icon_128x128.png", 128),
            ("icon_128x128@2x.png", 256),
            ("icon_256x256.png", 256),
            ("icon_256x256@2x.png", 512),
            ("icon_512x512.png", 512),
            ("icon_512x512@2x.png", 1024)
        ]
        for (name, px) in specs {
            try KernIconAssets.writePNG(
                to: dir.appendingPathComponent(name),
                pixelSize: px,
                paddedForDock: true,
                masterImageURL: masterURL
            )
        }
    }
}
SWIFT

    echo "[build-app] Compiling HogWatch icon renderer..."
    swiftc -parse-as-library -DSTANDALONE_ICONGEN \
        -target "${HOST_ARCH}-apple-macosx14.0" \
        "${ROOT_DIR}/Sources/KernApp/Theme/VisualEffectView.swift" \
        "${ROOT_DIR}/Sources/KernApp/Theme/KernThemeTokens.swift" \
        "${ROOT_DIR}/Sources/KernApp/Theme/KernTheme.swift" \
        "${ROOT_DIR}/Sources/KernApp/Theme/KernLogoView.swift" \
        "$gen_main" \
        -o "$gen_bin"

    "$gen_bin" "$MASTER_ICON" "$iconset_dir"
    iconutil -c icns "$iconset_dir" -o "$output_icns"
    echo "[build-app] Generated $output_icns"
}

write_info_plist() {
    local plist_path="$1"
    cat > "$plist_path" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>HogWatch</string>
    <key>CFBundleExecutable</key>
    <string>HogWatch</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIdentifier</key>
    <string>com.hogwatch.mac</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>HogWatch</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>NSSupportsAutomaticGraphicsSwitching</key>
    <true/>
</dict>
</plist>
PLIST
}

mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"
render_icns "${RESOURCES_DIR}/AppIcon.icns"
cp -f "$MASTER_ICON" "${RESOURCES_DIR}/AppIconMaster.png"
write_info_plist "${CONTENTS_DIR}/Info.plist"

if [[ "$ICON_ONLY" -eq 1 ]]; then
    echo "[build-app] Icon & Info.plist generated (--icon-only)."
    exit 0
fi

BUILD_ARGS=(-c release)
case "$TARGET_ARCH" in
    "")
        ;;
    arm64|x86_64)
        BUILD_ARGS+=(--arch "$TARGET_ARCH")
        ;;
    universal)
        BUILD_ARGS+=(--arch arm64 --arch x86_64)
        ;;
    *)
        echo "Unsupported --arch value: ${TARGET_ARCH} (expected arm64, x86_64, or universal)" >&2
        exit 1
        ;;
esac
if [[ -n "$SCRATCH_PATH" ]]; then
    BUILD_ARGS+=(--scratch-path "$SCRATCH_PATH")
fi

if [[ "$SKIP_BUILD" -eq 0 ]]; then
    echo "[build-app] Building HogWatch release binary..."
    (cd "$ROOT_DIR" && swift build "${BUILD_ARGS[@]}")
fi

BIN_DIR="$(cd "$ROOT_DIR" && swift build "${BUILD_ARGS[@]}" --show-bin-path)"
SOURCE_BIN=""
for candidate in "HogWatch" "KernApp"; do
    if [[ -x "${BIN_DIR}/${candidate}" ]]; then
        SOURCE_BIN="${BIN_DIR}/${candidate}"
        break
    fi
done

if [[ -z "$SOURCE_BIN" ]]; then
    echo "[build-app] Error: could not find built HogWatch or KernApp executable in ${BIN_DIR}" >&2
    exit 1
fi

cp -f "$SOURCE_BIN" "${MACOS_DIR}/HogWatch"
chmod +x "${MACOS_DIR}/HogWatch"

rm -rf "${RESOURCES_DIR}"/*.bundle
for bundle_path in "${BIN_DIR}"/*.bundle; do
    if [[ -d "$bundle_path" ]]; then
        cp -Rf "$bundle_path" "${RESOURCES_DIR}/"
    fi
done

if [[ -n "${DEVELOPER_ID_APP:-}" ]]; then
    echo "[build-app] Signing ${APP_DIR} with ${DEVELOPER_ID_APP}..."
    codesign --force --options runtime --timestamp --sign "$DEVELOPER_ID_APP" "${MACOS_DIR}/HogWatch"
    codesign --force --options runtime --timestamp --sign "$DEVELOPER_ID_APP" "$APP_DIR"
else
    echo "[build-app] Ad-hoc signing ${APP_DIR}..."
    codesign --force --sign - "${MACOS_DIR}/HogWatch"
    codesign --force --sign - "$APP_DIR"
fi
echo "[build-app] Binary architectures: $(lipo -info "${MACOS_DIR}/HogWatch")"
echo "[build-app] Done: ${APP_DIR}"
