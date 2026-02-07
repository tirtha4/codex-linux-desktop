#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

usage() {
  cat <<'EOF'
setup.sh — Build a runnable Linux Codex Desktop folder from a macOS .dmg

Usage:
  ./setup.sh /path/to/Codex.dmg

Environment overrides:
  ELECTRON_VERSION            Force Electron version (default: read from app/package.json)
  BETTER_SQLITE3_SPEC         Force npm spec for better-sqlite3 (default: read from app/package.json)
  NODE_PTY_SPEC               Force npm spec for node-pty (default: read from app/package.json)
  NPM_CACHE_DIR               npm cache dir (default: ./ .npm-cache)

Notes:
  - Requires: node, npm, curl, tar, 7z (p7zip), and a modern C++ toolchain (g++ >= 11).
  - This script downloads npm packages + Electron headers (internet required).
  - It does not install build tools automatically; if compilation fails, install toolchain deps and rerun.
EOF
}

die() { echo "ERROR: $*" >&2; exit 1; }

need_cmd() {
  command -v "$1" >/dev/null 2>&1 || die "Missing required command: $1"
}

pick_7z() {
  if command -v 7z >/dev/null 2>&1; then
    echo "7z"
    return
  fi
  if command -v 7zz >/dev/null 2>&1; then
    echo "7zz"
    return
  fi
  die "Missing required command: 7z (install p7zip-full / p7zip)"
}

assert_modern_gpp() {
  if ! command -v g++ >/dev/null 2>&1; then
    die "Missing compiler: g++ (install build-essential)"
  fi

  local major
  major="$(g++ -dumpversion | cut -d. -f1 || true)"
  if [[ -z "$major" ]]; then
    die "Unable to detect g++ version"
  fi
  if (( major < 11 )); then
    cat >&2 <<EOF
Your g++ is too old (g++ $major). better-sqlite3 requires C++20 (<source_location>).

On Ubuntu/Pop!_OS you usually need a newer toolchain, for example:
  sudo add-apt-repository ppa:ubuntu-toolchain-r/test
  sudo apt-get update
  sudo apt-get install -y gcc-11 g++-11

Then rerun this script with:
  CC=gcc-11 CXX=g++-11 ./setup.sh /path/to/Codex.dmg
EOF
    exit 1
  fi
}

if [[ "${1:-}" == "-h" || "${1:-}" == "--help" ]]; then
  usage
  exit 0
fi

DMG_PATH="${1:-}"
[[ -n "$DMG_PATH" ]] || { usage; exit 2; }
[[ -f "$DMG_PATH" ]] || die "DMG not found: $DMG_PATH"

need_cmd node
need_cmd npm
need_cmd curl
need_cmd tar
SEVEN_Z="$(pick_7z)"
assert_modern_gpp

NPM_CACHE_DIR="${NPM_CACHE_DIR:-$ROOT_DIR/.npm-cache}"
mkdir -p "$NPM_CACHE_DIR"

WORK_DIR="$ROOT_DIR/.work"
EXTRACT_DIR="$WORK_DIR/dmg"
rm -rf "$WORK_DIR"
mkdir -p "$EXTRACT_DIR"

echo "[1/7] Extracting DMG..."
"$SEVEN_Z" x -y -o"$EXTRACT_DIR" "$DMG_PATH" >/dev/null

echo "[2/7] Locating app.asar..."
APP_ASAR_PATH="$(find "$EXTRACT_DIR" -type f -path "*/Contents/Resources/app.asar" | head -n 1 || true)"
[[ -n "$APP_ASAR_PATH" ]] || die "Could not find Contents/Resources/app.asar in extracted DMG"

APP_UNPACKED_PATH="$(dirname "$APP_ASAR_PATH")/app.asar.unpacked"
[[ -d "$APP_UNPACKED_PATH" ]] || die "Could not find app.asar.unpacked next to: $APP_ASAR_PATH"

echo "[3/7] Extracting app.asar -> $ROOT_DIR/app ..."
rm -rf "$ROOT_DIR/app"
mkdir -p "$ROOT_DIR/app"

# Use npx so we don't have to vendor tooling into this repo.
npm_config_cache="$NPM_CACHE_DIR" npx --yes asar extract "$APP_ASAR_PATH" "$ROOT_DIR/app"

echo "[4/7] Copying app.asar.unpacked -> $ROOT_DIR/app.asar.unpacked ..."
rm -rf "$ROOT_DIR/app.asar.unpacked"
cp -a "$APP_UNPACKED_PATH" "$ROOT_DIR/app.asar.unpacked"

echo "[5/7] Installing Electron runtime..."
APP_PKG="$ROOT_DIR/app/package.json"
[[ -f "$APP_PKG" ]] || die "Missing $APP_PKG after extraction"

ELECTRON_VERSION="${ELECTRON_VERSION:-$(node -p "require('$APP_PKG').devDependencies?.electron || require('$APP_PKG').dependencies?.electron || ''")}"
[[ -n "$ELECTRON_VERSION" ]] || die "Unable to determine Electron version from $APP_PKG (set ELECTRON_VERSION=... to override)"

mkdir -p "$ROOT_DIR/node_modules"
npm_config_cache="$NPM_CACHE_DIR" npm --prefix "$ROOT_DIR" install --no-save "electron@$ELECTRON_VERSION"

echo "[6/7] Downloading Electron headers + rebuilding native modules..."
OFFLINE_DIR="$ROOT_DIR/offline"
mkdir -p "$OFFLINE_DIR"

HEADERS_TGZ="$OFFLINE_DIR/node-v$ELECTRON_VERSION-headers.tar.gz"
HEADERS_URL="https://artifacts.electronjs.org/headers/v$ELECTRON_VERSION/node-v$ELECTRON_VERSION-headers.tar.gz"

echo "       - headers: $HEADERS_URL"
# NOTE: Downloaded over HTTPS but no checksum/signature verification.
# If your threat model requires it, verify the tarball manually against
# Electron's published SHASUMS256.txt for this release.
curl -L --fail -o "$HEADERS_TGZ" "$HEADERS_URL"

HEADERS_DIR="$OFFLINE_DIR/node-v$ELECTRON_VERSION-headers"
HEADERS_FIXED="$OFFLINE_DIR/node-v$ELECTRON_VERSION-headers-fixed"
rm -rf "$HEADERS_DIR" "$HEADERS_FIXED"
mkdir -p "$HEADERS_DIR" "$HEADERS_FIXED/include"
tar -xzf "$HEADERS_TGZ" -C "$HEADERS_DIR"

# node-gyp expects common.gypi at the nodedir root for some modules.
cp -R "$HEADERS_DIR/node_headers/include/node" "$HEADERS_FIXED/include/"
cp "$HEADERS_DIR/node_headers/include/node/common.gypi" "$HEADERS_FIXED/common.gypi"
cp "$HEADERS_DIR/node_headers/include/node/config.gypi" "$HEADERS_FIXED/config.gypi"

BETTER_SQLITE3_SPEC="${BETTER_SQLITE3_SPEC:-$(node -p "require('$APP_PKG').dependencies?.['better-sqlite3'] || ''")}"
NODE_PTY_SPEC="${NODE_PTY_SPEC:-$(node -p "require('$APP_PKG').dependencies?.['node-pty'] || ''")}"
[[ -n "$BETTER_SQLITE3_SPEC" ]] || die "Unable to determine better-sqlite3 version spec from $APP_PKG (set BETTER_SQLITE3_SPEC=... to override)"
[[ -n "$NODE_PTY_SPEC" ]] || die "Unable to determine node-pty version spec from $APP_PKG (set NODE_PTY_SPEC=... to override)"

NATIVE_BUILD="$WORK_DIR/native_build"
rm -rf "$NATIVE_BUILD"
mkdir -p "$NATIVE_BUILD"

npm_config_cache="$NPM_CACHE_DIR" npm --prefix "$NATIVE_BUILD" init -y >/dev/null
npm_config_cache="$NPM_CACHE_DIR" npm --prefix "$NATIVE_BUILD" install --no-save \
  "better-sqlite3@$BETTER_SQLITE3_SPEC" \
  "node-pty@$NODE_PTY_SPEC"

npm_config_cache="$NPM_CACHE_DIR" \
npm_config_nodedir="$HEADERS_FIXED" \
npm_config_build_from_source=true \
npm --prefix "$NATIVE_BUILD" rebuild better-sqlite3 node-pty --runtime=electron --target="$ELECTRON_VERSION"

echo "       - copying rebuilt modules into app/node_modules ..."
rm -rf "$ROOT_DIR/app/node_modules/better-sqlite3" "$ROOT_DIR/app/node_modules/node-pty"
mkdir -p "$ROOT_DIR/app/node_modules"
cp -a "$NATIVE_BUILD/node_modules/better-sqlite3" "$ROOT_DIR/app/node_modules/"
cp -a "$NATIVE_BUILD/node_modules/node-pty" "$ROOT_DIR/app/node_modules/"

echo "[7/7] Cleaning up temp build directory..."
rm -rf "$WORK_DIR"

echo "Done."
echo
echo "Run:"
echo "  $ROOT_DIR/run-codex-linux.sh"
echo
if command -v codex >/dev/null 2>&1; then
  echo "Codex CLI detected at: $(command -v codex)"
else
  echo "Codex CLI NOT found on PATH."
  echo "Install it, then run:"
  echo "  CODEX_CLI_PATH=/full/path/to/codex $ROOT_DIR/run-codex-linux.sh"
fi

