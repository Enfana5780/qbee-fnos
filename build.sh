#!/bin/bash
# Build the fnOS .fpk package from the upstream qBittorrent Enhanced static binary.

set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
APP_ROOT="${ROOT}/qbittorrent-ee"
APP_NAME="qbittorrent-ee"
BUILD_DIR="${ROOT}/build"
UPSTREAM_VERSION="${UPSTREAM_VERSION:-5.3.1.10}"
PKG_VERSION="${PKG_VERSION:-5.3.1-13}"
ASSET="qbittorrent-enhanced-nox_x86_64-linux-musl_static.zip"
DOWNLOAD_URL="https://github.com/c0re100/qBittorrent-Enhanced-Edition/releases/download/release-${UPSTREAM_VERSION}/${ASSET}"
SHA256="${SHA256:-a68259be6d50ccd62a8c569ece07909e489c2c8e48c6c28c61982afa373f7489}"

if [ ! -d "$APP_ROOT" ]; then
    echo "error: app directory not found: $APP_ROOT" >&2
    exit 1
fi

FNPACK="${FNPACK_BIN:-}"
if [ -z "$FNPACK" ]; then
    if command -v fnpack >/dev/null 2>&1; then
        FNPACK="$(command -v fnpack)"
    else
        PLATFORM="$(uname -s)-$(uname -m)"
        case "$PLATFORM" in
            Darwin-arm64)      CANDIDATES=("${ROOT}/tools/fnpack-darwin-arm64" "${ROOT}/tools/fnpack") ;;
            Darwin-x86_64)     CANDIDATES=("${ROOT}/tools/fnpack-darwin-amd64" "${ROOT}/tools/fnpack") ;;
            Linux-x86_64)      CANDIDATES=("${ROOT}/tools/fnpack-linux-amd64" "${ROOT}/tools/fnpack") ;;
            Linux-aarch64|Linux-arm64) CANDIDATES=("${ROOT}/tools/fnpack-linux-arm") ;;
            MINGW*|MSYS*|CYGWIN*) CANDIDATES=("${ROOT}/tools/fnpack-windows-amd64.exe") ;;
            *)                 CANDIDATES=("${ROOT}/tools/fnpack") ;;
        esac
        for candidate in "${CANDIDATES[@]}"; do
            if [ -f "$candidate" ]; then
                FNPACK="$candidate"
                break
            fi
        done
    fi
fi

if [ -z "$FNPACK" ] || [ ! -f "$FNPACK" ]; then
    echo "error: fnpack not found for $(uname -s)-$(uname -m)." >&2
    echo "       Put the matching binary in tools/ or set FNPACK_BIN." >&2
    exit 1
fi

echo "Using fnpack: $FNPACK"

mkdir -p "$BUILD_DIR"
ZIP_PATH="${BUILD_DIR}/${ASSET}"

if [ ! -f "$ZIP_PATH" ]; then
    echo "Downloading ${ASSET} ..."
    MIRROR_URLS=(
        "https://ghfast.top/${DOWNLOAD_URL}"
        "https://gh-proxy.com/${DOWNLOAD_URL}"
        "${DOWNLOAD_URL}"
    )
    DOWNLOADED=0
    for mirror in "${MIRROR_URLS[@]}"; do
        echo "  trying ${mirror}"
        if curl -fL --retry 2 --connect-timeout 15 --max-time 900 \
            -o "${ZIP_PATH}.part" "$mirror"; then
            PART_SHA256=$(shasum -a 256 "${ZIP_PATH}.part" | awk '{print $1}')
            if [ "$PART_SHA256" = "$SHA256" ]; then
                mv "${ZIP_PATH}.part" "$ZIP_PATH"
                DOWNLOADED=1
                break
            fi
            echo "  checksum mismatch, trying next mirror" >&2
        fi
        rm -f "${ZIP_PATH}.part"
    done
    if [ "$DOWNLOADED" -ne 1 ]; then
        echo "error: failed to download ${ASSET} from all mirrors" >&2
        exit 1
    fi
fi

ACTUAL_SHA256=$(shasum -a 256 "$ZIP_PATH" | awk '{print $1}')
if [ "$ACTUAL_SHA256" != "$SHA256" ]; then
    echo "error: SHA256 mismatch for $ZIP_PATH" >&2
    echo "  expected: $SHA256" >&2
    echo "  actual:   $ACTUAL_SHA256" >&2
    exit 1
fi

rm -rf "${BUILD_DIR}/extract"
mkdir -p "${BUILD_DIR}/extract"
unzip -q -o "$ZIP_PATH" -d "${BUILD_DIR}/extract"

BINARY_PATH=$(find "${BUILD_DIR}/extract" -type f -name 'qbittorrent-nox' | head -n 1)
if [ -z "$BINARY_PATH" ]; then
    echo "error: qbittorrent-nox not found in ${ZIP_PATH}" >&2
    exit 1
fi

FILE_INFO=$(file -b "$BINARY_PATH")
case "$FILE_INFO" in
    *"ELF 64-bit"*"x86-64"*) ;;
    *)
        echo "error: unexpected binary architecture: $FILE_INFO" >&2
        exit 1
        ;;
esac

mkdir -p "${APP_ROOT}/app/bin"
install -m 0755 "$BINARY_PATH" "${APP_ROOT}/app/bin/qbittorrent-nox"
chmod 0755 "${APP_ROOT}/app/bin/setup_config.py"

# Remove files left by the fnpack template that this app does not use.
rm -rf "${APP_ROOT}/app/server" "${APP_ROOT}/app/www" "${APP_ROOT}/app/bin/__pycache__"
find "${APP_ROOT}" -name '.DS_Store' -delete 2>/dev/null || true

MANIFEST_VERSION=$(awk -F'=' '/^[[:space:]]*version[[:space:]]*=/{gsub(/[[:space:]]/, "", $2); print $2; exit}' "${APP_ROOT}/manifest")
if [ -n "$MANIFEST_VERSION" ] && [ "$MANIFEST_VERSION" != "$PKG_VERSION" ]; then
    echo "warning: manifest version (${MANIFEST_VERSION}) != package version (${PKG_VERSION})" >&2
fi

echo "Packing ${APP_NAME} ${PKG_VERSION} (x86) from upstream ${UPSTREAM_VERSION} ..."
rm -f "${APP_ROOT}"/*.fpk
cd "$APP_ROOT"
"$FNPACK" build --nosign

FPK_SOURCE=$(find "$APP_ROOT" -maxdepth 1 -type f -name '*.fpk' | head -n 1)
if [ -z "$FPK_SOURCE" ]; then
    echo "error: fnpack did not produce an fpk file" >&2
    exit 1
fi

FPK_OUTPUT="${ROOT}/${APP_NAME}_${PKG_VERSION}_x86.fpk"
mv "$FPK_SOURCE" "$FPK_OUTPUT"

echo
echo "Built: $FPK_OUTPUT"
shasum -a 256 "$FPK_OUTPUT"
