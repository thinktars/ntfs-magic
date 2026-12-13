#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
OUT_DIR="$ROOT_DIR/Resources/bin"
OUT_BIN="$OUT_DIR/ntfs-3g-fskit"
PATCH_FILE="$ROOT_DIR/vendor/ntfs-3g-fskit.patch"

VERSION="2026.9.28"
TARBALL_URL="https://github.com/tuxera/ntfs-3g/archive/refs/tags/${VERSION}.tar.gz"
EXPECTED_SHA256="8a75293f07bf40df5701d296de32a4cb0e46d6ae135abb4f41b438df9868a390"

if [ -x "$OUT_BIN" ] && [ "${FORCE_REBUILD:-0}" != "1" ]; then
  echo "Patched ntfs-3g already present at $OUT_BIN"
  exit 0
fi

WORK_DIR="$(mktemp -d /tmp/ntfs-3g-fskit-build.XXXXXX)"
trap 'rm -rf "$WORK_DIR"' EXIT

TARBALL="$WORK_DIR/ntfs-3g-${VERSION}.tar.gz"
echo "Downloading ntfs-3g ${VERSION}..."
curl -fsSL "$TARBALL_URL" -o "$TARBALL"

ACTUAL_SHA256="$(shasum -a 256 "$TARBALL" | awk '{print $1}')"
if [ "$ACTUAL_SHA256" != "$EXPECTED_SHA256" ]; then
  echo "SHA256 mismatch: expected $EXPECTED_SHA256, got $ACTUAL_SHA256" >&2
  exit 1
fi

tar -xzf "$TARBALL" -C "$WORK_DIR"
SRC_DIR="$WORK_DIR/ntfs-3g-${VERSION}"
cd "$SRC_DIR"

echo "Applying macOS FSKit unprivileged /dev/fd/N patch..."
patch -p1 < "$PATCH_FILE"

BREW_PREFIX="$(brew --prefix)"
export PATH="$BREW_PREFIX/opt/libtool/libexec/gnubin:$BREW_PREFIX/bin:$PATH"
export PKG_CONFIG_PATH="/usr/local/lib/pkgconfig:${PKG_CONFIG_PATH:-}"
export CPPFLAGS="-I/usr/local/include/fuse -I$BREW_PREFIX/opt/gettext/include"
export LDFLAGS="-L/usr/local/lib -L$BREW_PREFIX/opt/gettext/lib -lintl"

./autogen.sh
./configure \
  --prefix="$WORK_DIR/stage" \
  --with-fuse=external \
  --enable-static \
  --disable-shared \
  --disable-ntfsprogs \
  --disable-ldconfig

make -j"$(sysctl -n hw.ncpu)"

mkdir -p "$OUT_DIR"
cp "$SRC_DIR/src/ntfs-3g" "$OUT_BIN"
chmod 755 "$OUT_BIN"
echo "Built standalone patched ntfs-3g at $OUT_BIN"
otool -L "$OUT_BIN"
