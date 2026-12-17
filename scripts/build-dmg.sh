#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="${ROOT_DIR}/dist"
APP_BUNDLE="${DIST_DIR}/HogWatch.app"
VERSION="${HOGWATCH_VERSION:-0.1.0}"
HOST_ARCH="$(uname -m)"
SKIP_BUILD=0

while [[ $# -gt 0 ]]; do
    case "$1" in
        --skip-build)
            SKIP_BUILD=1
            shift
            ;;
        --version)
            VERSION="${2:-0.1.0}"
            shift 2
            ;;
        -h|--help)
            cat <<'USAGE'
Usage: scripts/build-dmg.sh [--skip-build] [--version <ver>]

Packages dist/HogWatch.app into a compressed drag-to-Applications DMG at
dist/HogWatch-<version>-arm64.dmg.

Optional signing & Apple notarization env vars:
  DEVELOPER_ID_APP   "Developer ID Application: Your Name (TEAMID)"
  NOTARY_PROFILE     Keychain profile created via `xcrun notarytool store-credentials`
USAGE
            exit 0
            ;;
        *)
            echo "Unknown option: $1" >&2
            exit 1
            ;;
    esac
done

if [[ "$SKIP_BUILD" -eq 0 || ! -d "$APP_BUNDLE" ]]; then
    if [[ "$SKIP_BUILD" -eq 1 ]]; then
        bash "${ROOT_DIR}/scripts/build-app.sh" --skip-build --version "$VERSION"
    else
        bash "${ROOT_DIR}/scripts/build-app.sh" --version "$VERSION"
    fi
fi

# Optional Developer ID hardened runtime signing for public distribution
if [[ -n "${DEVELOPER_ID_APP:-}" ]]; then
    echo "[build-dmg] Signing with ${DEVELOPER_ID_APP}..."
    codesign --force --options runtime --timestamp --sign "$DEVELOPER_ID_APP" "${APP_BUNDLE}/Contents/MacOS/HogWatch"
    codesign --force --options runtime --timestamp --sign "$DEVELOPER_ID_APP" "$APP_BUNDLE"
fi

STAGE_DIR="$(mktemp -d "${TMPDIR:-/tmp}/hogwatch-dmg.XXXXXX")"
cleanup() {
    rm -rf "$STAGE_DIR"
}
trap cleanup EXIT

cp -R "$APP_BUNDLE" "${STAGE_DIR}/HogWatch.app"
ln -s /Applications "${STAGE_DIR}/Applications"

DMG_NAME="HogWatch-${VERSION}-${HOST_ARCH}.dmg"
DMG_PATH="${DIST_DIR}/${DMG_NAME}"
rm -f "$DMG_PATH"

echo "[build-dmg] Creating ${DMG_PATH}..."
hdiutil create \
    -volname "HogWatch" \
    -srcfolder "$STAGE_DIR" \
    -ov \
    -format UDZO \
    "$DMG_PATH" >/dev/null

if [[ -n "${DEVELOPER_ID_APP:-}" && -n "${NOTARY_PROFILE:-}" ]]; then
    echo "[build-dmg] Submitting to Apple Notary Service (${NOTARY_PROFILE})..."
    codesign --force --timestamp --sign "$DEVELOPER_ID_APP" "$DMG_PATH"
    xcrun notarytool submit "$DMG_PATH" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$DMG_PATH"
fi

SHA256="$(shasum -a 256 "$DMG_PATH" | awk '{print $1}')"
BYTES="$(stat -f '%z' "$DMG_PATH")"
echo "[build-dmg] Ready: ${DMG_PATH}"
echo "[build-dmg] Size:  ${BYTES} bytes"
echo "[build-dmg] SHA256: ${SHA256}"
