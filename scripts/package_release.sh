#!/bin/zsh
# SPDX-License-Identifier: MIT
set -euo pipefail

usage() {
    cat <<'EOF'
Usage: ./scripts/package_release.sh [OPTIONS]

Package dist/micu.app into a local zip archive and SHA-256 checksum file.
No files are uploaded or published.

Options:
  -h, --help    Show this help message and exit.
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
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
INFO_PLIST="${PROJECT_DIR}/Resources/Info.plist"
DIST_DIR="${PROJECT_DIR}/dist"
APP_BUNDLE="${DIST_DIR}/micu.app"

if [[ ! -f "${INFO_PLIST}" ]]; then
    echo "Error: Info.plist not found at ${INFO_PLIST}" >&2
    exit 1
fi

VERSION="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "${INFO_PLIST}" 2>/dev/null || true)"
if [[ -z "${VERSION}" ]]; then
    echo "Error: CFBundleShortVersionString not found in ${INFO_PLIST}" >&2
    exit 1
fi

if [[ ! -d "${APP_BUNDLE}" ]]; then
    echo "dist/micu.app not found; building via ./scripts/build_app.sh..."
    "${PROJECT_DIR}/scripts/build_app.sh"
fi

if [[ ! -d "${APP_BUNDLE}" ]]; then
    echo "Error: App bundle not found at ${APP_BUNDLE}" >&2
    exit 1
fi

ARCHIVE_NAME="micu-v${VERSION}-macos.zip"
CHECKSUM_NAME="${ARCHIVE_NAME}.sha256"
ARCHIVE_PATH="${DIST_DIR}/${ARCHIVE_NAME}"
CHECKSUM_PATH="${DIST_DIR}/${CHECKSUM_NAME}"

rm -f "${ARCHIVE_PATH}" "${CHECKSUM_PATH}"

echo "Creating ${ARCHIVE_PATH}..."
ditto -c -k --sequesterRsrc --keepParent "${APP_BUNDLE}" "${ARCHIVE_PATH}"

echo "Writing ${CHECKSUM_PATH}..."
(
    cd "${DIST_DIR}"
    shasum -a 256 "${ARCHIVE_NAME}" > "${CHECKSUM_NAME}"
)

echo "Package ready:"
ls -lh "${ARCHIVE_PATH}" "${CHECKSUM_PATH}"
cat "${CHECKSUM_PATH}"
