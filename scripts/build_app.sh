#!/bin/zsh
# SPDX-License-Identifier: MIT
set -euo pipefail

usage() {
    cat <<'EOF'
Usage: ./scripts/build_app.sh [OPTIONS]

Build dist/micu.app (Release) and sign it with Hardened Runtime.

Options:
  --adhoc       Force ad-hoc signing (skips Apple Development lookup; useful
                for CI or clean public/redistributable local builds).
  -h, --help    Show this help message and exit.

Environment variables:
  MICU_SIGN_IDENTITY     Override the Apple Development certificate name.
  MICU_ALLOW_ADHOC_SIGN  Set to 1 to fall back to ad-hoc signing when no
                         Apple Development certificate is found.
EOF
}

FORCE_ADHOC=0

while [[ $# -gt 0 ]]; do
    case "$1" in
        --adhoc)
            FORCE_ADHOC=1
            shift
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

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
APP_NAME="micu"
APP_BUNDLE="${PROJECT_DIR}/dist/${APP_NAME}.app"
CONTENTS_DIR="${APP_BUNDLE}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"
ENTITLEMENTS_PATH="${PROJECT_DIR}/Resources/micu.entitlements"

cd "${PROJECT_DIR}"

echo "Building ${APP_NAME} (Release)..."
swift build -c release

BIN_DIR="$(swift build -c release --show-bin-path)"
EXECUTABLE_PATH="${BIN_DIR}/micu"

if [[ ! -x "${EXECUTABLE_PATH}" ]]; then
    echo "Error: Executable not found at ${EXECUTABLE_PATH}" >&2
    exit 1
fi

if [[ ! -f "${ENTITLEMENTS_PATH}" ]]; then
    echo "Error: Entitlements file not found at ${ENTITLEMENTS_PATH}" >&2
    exit 1
fi

rm -rf "${APP_BUNDLE}"
mkdir -p "${MACOS_DIR}" "${RESOURCES_DIR}"

cp "${EXECUTABLE_PATH}" "${MACOS_DIR}/micu"
chmod +x "${MACOS_DIR}/micu"
cp "${PROJECT_DIR}/Resources/Info.plist" "${CONTENTS_DIR}/Info.plist"

ICON_PATH="${PROJECT_DIR}/Resources/AppIcon.icns"
if [[ ! -f "${ICON_PATH}" ]]; then
    echo "AppIcon.icns not found; generating via scripts/generate_icon.swift..."
    swift "${PROJECT_DIR}/scripts/generate_icon.swift"
fi
cp "${ICON_PATH}" "${RESOURCES_DIR}/AppIcon.icns"

if [[ "${FORCE_ADHOC}" == "1" ]]; then
    echo "Signing ${APP_BUNDLE} with ad-hoc signature (--adhoc, Hardened Runtime)..."
    codesign --force --options runtime --entitlements "${ENTITLEMENTS_PATH}" --sign - "${APP_BUNDLE}"
else
    SIGN_IDENTITY="${MICU_SIGN_IDENTITY:-$(security find-identity -v -p codesigning 2>/dev/null | sed -n 's/.*"\(Apple Development: [^"]*\)".*/\1/p' | head -n 1 || true)}"

    if [[ -n "${SIGN_IDENTITY}" ]]; then
        echo "Signing ${APP_BUNDLE} with ${SIGN_IDENTITY} (Hardened Runtime)..."
        codesign --force --options runtime --entitlements "${ENTITLEMENTS_PATH}" --sign "${SIGN_IDENTITY}" "${APP_BUNDLE}"
    elif [[ "${MICU_ALLOW_ADHOC_SIGN:-0}" == "1" ]]; then
        echo "Warning: No Apple Development certificate found. Signing ${APP_BUNDLE} with ad-hoc signature (MICU_ALLOW_ADHOC_SIGN=1)." >&2
        codesign --force --options runtime --entitlements "${ENTITLEMENTS_PATH}" --sign - "${APP_BUNDLE}"
    else
        echo "Error: Apple Development signing certificate not found." >&2
        echo "TCC/Keychain 権限を安定維持するため、証明書名を指定してビルドしてください（例: MICU_SIGN_IDENTITY=\"Apple Development: ...\"）。" >&2
        echo "開発用の一時 ad-hoc 署名を許可する場合のみ MICU_ALLOW_ADHOC_SIGN=1 または --adhoc を指定してください。" >&2
        exit 1
    fi
fi

codesign --verify --strict --verbose=2 "${APP_BUNDLE}"
codesign -dvvv "${APP_BUNDLE}" 2>&1 | grep -E "Identifier=|TeamIdentifier=|Authority=|Signature=|flags=" || true

echo "Build complete: ${APP_BUNDLE}"
