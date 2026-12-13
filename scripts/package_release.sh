#!/bin/zsh
# SPDX-License-Identifier: MIT
set -euo pipefail

usage() {
    cat <<'EOF'
Usage: ./scripts/package_release.sh [OPTIONS]

Build and package a clean ad-hoc signed micu.app in a temporary staging
directory into dist/micu-v<version>-macos.zip and its SHA-256 checksum.
Does NOT modify dist/micu.app or embed personal Apple Development certificates.

Options:
  --sign-identity <id>  Sign the packaged copy with this identity (default: "-"
                        for ad-hoc Hardened Runtime signing)
  -h, --help            Show this help message and exit

Environment variables:
  MICU_PACKAGE_SIGN_IDENTITY  Default signing identity if --sign-identity is
                              omitted (defaults to "-")
EOF
}

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
PROJECT_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"
PACKAGE_SIGN_ID="${MICU_PACKAGE_SIGN_IDENTITY:--}"

while [[ $# -gt 0 ]]; do
    case "$1" in
        --sign-identity)
            if [[ $# -lt 2 ]]; then
                echo "Error: --sign-identity requires an identity argument." >&2
                exit 2
            fi
            PACKAGE_SIGN_ID="$2"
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

INFO_PLIST="${PROJECT_DIR}/Resources/Info.plist"
ENTITLEMENTS_PATH="${PROJECT_DIR}/Resources/micu.entitlements"
ICON_PATH="${PROJECT_DIR}/Resources/AppIcon.icns"
DIST_DIR="${PROJECT_DIR}/dist"

if [[ ! -f "${INFO_PLIST}" ]]; then
    echo "Error: Info.plist not found at ${INFO_PLIST}" >&2
    exit 1
fi
if [[ ! -f "${ENTITLEMENTS_PATH}" ]]; then
    echo "Error: Entitlements file not found at ${ENTITLEMENTS_PATH}" >&2
    exit 1
fi

VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "${INFO_PLIST}" 2>/dev/null || true)"
if [[ -z "${VERSION}" ]]; then
    echo "Error: CFBundleShortVersionString not found in ${INFO_PLIST}" >&2
    exit 1
fi

STAGING_ROOT="$(mktemp -d "${TMPDIR:-/tmp}/micu-pkg.XXXXXX")"
trap 'rm -rf "${STAGING_ROOT}"' EXIT

cd "${PROJECT_DIR}"

if [[ ! -f "${ICON_PATH}" ]]; then
    echo "Generating Resources/AppIcon.icns..."
    swift "${PROJECT_DIR}/scripts/generate_icon.swift"
fi

echo "Building micu (Release) for clean release zip..."
swift build -c release
BIN_DIR="$(swift build -c release --show-bin-path)"
EXECUTABLE_PATH="${BIN_DIR}/micu"
if [[ ! -x "${EXECUTABLE_PATH}" ]]; then
    echo "Error: Executable not found at ${EXECUTABLE_PATH}" >&2
    exit 1
fi

STAGED_APP="${STAGING_ROOT}/micu.app"
STAGED_CONTENTS="${STAGED_APP}/Contents"
STAGED_MACOS="${STAGED_CONTENTS}/MacOS"
STAGED_RESOURCES="${STAGED_CONTENTS}/Resources"

mkdir -p "${STAGED_MACOS}" "${STAGED_RESOURCES}"
cp "${EXECUTABLE_PATH}" "${STAGED_MACOS}/micu"
chmod +x "${STAGED_MACOS}/micu"
cp "${INFO_PLIST}" "${STAGED_CONTENTS}/Info.plist"
cp "${ICON_PATH}" "${STAGED_RESOURCES}/AppIcon.icns"

echo "Signing staged micu.app (identity: ${PACKAGE_SIGN_ID}, Hardened Runtime)..."
codesign --force --options runtime --entitlements "${ENTITLEMENTS_PATH}" --sign "${PACKAGE_SIGN_ID}" "${STAGED_APP}"
codesign --verify --strict --verbose=2 "${STAGED_APP}"
"${STAGED_MACOS}/micu" --self-check

ARCHIVE_NAME="micu-v${VERSION}-macos.zip"
CHECKSUM_NAME="${ARCHIVE_NAME}.sha256"
ARCHIVE_PATH="${DIST_DIR}/${ARCHIVE_NAME}"
CHECKSUM_PATH="${DIST_DIR}/${CHECKSUM_NAME}"

mkdir -p "${DIST_DIR}"
rm -f "${ARCHIVE_PATH}" "${CHECKSUM_PATH}"

echo "Creating ${ARCHIVE_PATH}..."
ditto -c -k --sequesterRsrc --keepParent "${STAGED_APP}" "${ARCHIVE_PATH}"

echo "Writing ${CHECKSUM_PATH}..."
(
    cd "${DIST_DIR}"
    shasum -a 256 "${ARCHIVE_NAME}" > "${CHECKSUM_NAME}"
)

echo "Package ready:"
ls -lh "${ARCHIVE_PATH}" "${CHECKSUM_PATH}"
cat "${CHECKSUM_PATH}"
