#!/bin/zsh
# SPDX-License-Identifier: MIT
set -euo pipefail

usage() {
    cat <<'EOF'
Usage: ./scripts/build_dmg.sh [OPTIONS]

Build a distributable macOS disk image (dist/micu.dmg) containing a freshly
assembled micu.app, an /Applications symlink, a Retina drag-to-install
background, and a SHA-256 checksum file. Does NOT modify dist/micu.app.

Options:
  --output <path>       Output DMG path (default: dist/micu.dmg)
  --universal           Build Universal 2 binary: arm64 + x86_64 (default)
  --native              Build for the host CPU architecture only
  --no-finder           Skip Finder AppleScript layout styling (for CI/headless)
  --sign-identity <id>  Sign the DMG copy with this identity (default: ad-hoc "-"
                        so personal developer identities are not embedded)
  -h, --help            Show this help message and exit

Environment variables:
  MICU_DMG_SIGN_IDENTITY  Default signing identity if --sign-identity is omitted
                          (defaults to "-" for ad-hoc Hardened Runtime signing).
EOF
}

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
OUTPUT_DMG="${PROJECT_DIR}/dist/micu.dmg"
ARCH_MODE="universal"
USE_FINDER=1
DMG_SIGN_ID="${MICU_DMG_SIGN_IDENTITY:--}"

while [[ $# -gt 0 ]]; do
    case "$1" in
        --output)
            if [[ $# -lt 2 ]]; then
                echo "Error: --output requires a path argument." >&2
                exit 2
            fi
            OUTPUT_DMG="$2"
            shift 2
            ;;
        --universal)
            ARCH_MODE="universal"
            shift
            ;;
        --native)
            ARCH_MODE="native"
            shift
            ;;
        --no-finder)
            USE_FINDER=0
            shift
            ;;
        --sign-identity)
            if [[ $# -lt 2 ]]; then
                echo "Error: --sign-identity requires an identity argument." >&2
                exit 2
            fi
            DMG_SIGN_ID="$2"
            shift 2
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "Error: Unknown option: $1" >&2
            usage >&2
            exit 2
            ;;
    esac
done

case "${OUTPUT_DMG}" in
    /*) ;;
    *) OUTPUT_DMG="${PROJECT_DIR}/${OUTPUT_DMG}" ;;
esac

INFO_PLIST="${PROJECT_DIR}/Resources/Info.plist"
ENTITLEMENTS_PATH="${PROJECT_DIR}/Resources/micu.entitlements"
ICON_PATH="${PROJECT_DIR}/Resources/AppIcon.icns"

if [[ ! -f "${INFO_PLIST}" ]]; then
    echo "Error: Info.plist not found at ${INFO_PLIST}" >&2
    exit 1
fi
if [[ ! -f "${ENTITLEMENTS_PATH}" ]]; then
    echo "Error: Entitlements file not found at ${ENTITLEMENTS_PATH}" >&2
    exit 1
fi

STAGING_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/micu-dmg.XXXXXX")"
MOUNT_DIR=""

cleanup() {
    if [[ -n "${MOUNT_DIR}" && -d "${MOUNT_DIR}" ]]; then
        hdiutil detach "${MOUNT_DIR}" -quiet 2>/dev/null || hdiutil detach "${MOUNT_DIR}" -force -quiet 2>/dev/null || true
    fi
    rm -rf "${STAGING_ROOT}"
}
trap cleanup EXIT

cd "${PROJECT_DIR}"

if [[ ! -f "${ICON_PATH}" ]]; then
    echo "Generating Resources/AppIcon.icns..."
    swift "${PROJECT_DIR}/scripts/generate_icon.swift"
fi

if [[ "${ARCH_MODE}" == "universal" ]]; then
    echo "Building micu (Release, Universal arm64 + x86_64)..."
    swift build -c release --arch arm64 --arch x86_64
    BIN_DIR="$(swift build -c release --arch arm64 --arch x86_64 --show-bin-path)"
else
    echo "Building micu (Release, native arch)..."
    swift build -c release
    BIN_DIR="$(swift build -c release --show-bin-path)"
fi

EXECUTABLE_PATH="${BIN_DIR}/micu"
if [[ ! -x "${EXECUTABLE_PATH}" ]]; then
    echo "Error: Built executable not found at ${EXECUTABLE_PATH}" >&2
    exit 1
fi

# Assemble staged micu.app in temp dir so dist/micu.app stays untouched.
STAGED_APP="${STAGING_ROOT}/app/micu.app"
STAGED_CONTENTS="${STAGED_APP}/Contents"
STAGED_MACOS="${STAGED_CONTENTS}/MacOS"
STAGED_RESOURCES="${STAGED_CONTENTS}/Resources"

mkdir -p "${STAGED_MACOS}" "${STAGED_RESOURCES}"
cp "${EXECUTABLE_PATH}" "${STAGED_MACOS}/micu"
chmod +x "${STAGED_MACOS}/micu"
cp "${INFO_PLIST}" "${STAGED_CONTENTS}/Info.plist"
cp "${ICON_PATH}" "${STAGED_RESOURCES}/AppIcon.icns"

echo "Signing staged micu.app (identity: ${DMG_SIGN_ID}, Hardened Runtime)..."
codesign --force --options runtime --entitlements "${ENTITLEMENTS_PATH}" --sign "${DMG_SIGN_ID}" "${STAGED_APP}"
codesign --verify --strict --verbose=2 "${STAGED_APP}"

echo "Running self-check on staged binary..."
"${STAGED_MACOS}/micu" --self-check

DMG_SRC="${STAGING_ROOT}/dmg-src"
mkdir -p "${DMG_SRC}/.background"
ditto "${STAGED_APP}" "${DMG_SRC}/micu.app"
ln -s /Applications "${DMG_SRC}/Applications"
cp "${ICON_PATH}" "${DMG_SRC}/.VolumeIcon.icns"

echo "Rendering Retina DMG background..."
swift "${PROJECT_DIR}/scripts/generate_dmg_bg.swift" "${DMG_SRC}/.background/background.png"

RW_DMG="${STAGING_ROOT}/micu-rw.dmg"
echo "Creating writable DMG image..."
hdiutil create \
    -srcfolder "${DMG_SRC}" \
    -volname "micu" \
    -fs HFS+ \
    -fsargs "-c c=64,a=16,e=16" \
    -format UDRW \
    -size 40m \
    "${RW_DMG}"

echo "Mounting writable DMG for icon/layout setup..."
ATTACH_OUTPUT="$(hdiutil attach -readwrite -noverify -noautoopen "${RW_DMG}")"
MOUNT_DIR="$(printf '%s\n' "${ATTACH_OUTPUT}" | awk -F'\t' '/\/Volumes\// {print $NF; exit}')"
if [[ -z "${MOUNT_DIR}" || ! -d "${MOUNT_DIR}" ]]; then
    echo "Error: Failed to locate mounted volume in hdiutil output:" >&2
    printf '%s\n' "${ATTACH_OUTPUT}" >&2
    exit 1
fi

if [[ ! -f "${MOUNT_DIR}/.VolumeIcon.icns" ]]; then
    cp "${ICON_PATH}" "${MOUNT_DIR}/.VolumeIcon.icns"
fi

if command -v SetFile >/dev/null 2>&1; then
    SetFile -a C "${MOUNT_DIR}" || true
    SetFile -a V "${MOUNT_DIR}/.background" || true
    SetFile -a V "${MOUNT_DIR}/.VolumeIcon.icns" || true
fi

if [[ "${USE_FINDER}" == "1" ]]; then
    echo "Styling Finder window layout..."
    if ! osascript - "${MOUNT_DIR}" <<'APPLESCRIPT'
on run argv
    set mountPath to item 1 of argv
    set volName to do shell script "basename " & quoted form of mountPath
    tell application "Finder"
        repeat 10 times
            if exists disk volName then exit repeat
            delay 0.5
        end repeat
        tell disk volName
            open
            delay 0.5
            set current view of container window to icon view
            set toolbar visible of container window to false
            set statusbar visible of container window to false
            set bounds of container window to {200, 120, 800, 500}
            set viewOptions to the icon view options of container window
            set arrangement of viewOptions to not arranged
            set icon size of viewOptions to 112
            set text size of viewOptions to 13
            set background picture of viewOptions to file ".background:background.png"
            set position of item "micu.app" of container window to {165, 195}
            set position of item "Applications" of container window to {435, 195}
            close
            open
            update without registering applications
            delay 2
            close
        end tell
    end tell
end run
APPLESCRIPT
    then
        echo "Warning: Finder window layout skipped (automation unavailable or headless session)." >&2
    fi
fi

sync
sleep 1

echo "Detaching writable DMG..."
DETACHED=0
for attempt in 1 2 3 4 5; do
    if hdiutil detach "${MOUNT_DIR}" -quiet 2>/dev/null; then
        DETACHED=1
        break
    fi
    sleep 1
done
if [[ "${DETACHED}" != "1" ]]; then
    hdiutil detach "${MOUNT_DIR}" -force
fi
MOUNT_DIR=""

OUTPUT_DIR="$(dirname "${OUTPUT_DMG}")"
OUTPUT_FILE="$(basename "${OUTPUT_DMG}")"
CHECKSUM_FILE="${OUTPUT_FILE}.sha256"
mkdir -p "${OUTPUT_DIR}"
rm -f "${OUTPUT_DMG}" "${OUTPUT_DMG}.sha256"

echo "Compressing DMG -> ${OUTPUT_DMG}..."
hdiutil convert "${RW_DMG}" -format UDZO -imagekey zlib-level=9 -o "${OUTPUT_DMG}"

echo "Verifying DMG..."
hdiutil verify "${OUTPUT_DMG}"

(
    cd "${OUTPUT_DIR}"
    shasum -a 256 "${OUTPUT_FILE}" > "${CHECKSUM_FILE}"
)

echo "DMG ready:"
ls -lh "${OUTPUT_DMG}" "${OUTPUT_DMG}.sha256"
file "${STAGED_MACOS}/micu"
cat "${OUTPUT_DMG}.sha256"
