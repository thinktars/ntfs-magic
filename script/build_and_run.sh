#!/usr/bin/env bash
set -euo pipefail

MODE="${1:-run}"
APP_NAME="NTFSMagic"
DISPLAY_NAME="NTFS Magic"
BUNDLE_ID="${BUNDLE_ID:-io.ntfsmagic.app}"
MIN_SYSTEM_VERSION="15.0"

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DIST_DIR="$ROOT_DIR/dist"
APP_BUNDLE="$DIST_DIR/$APP_NAME.app"
APP_CONTENTS="$APP_BUNDLE/Contents"
APP_MACOS="$APP_CONTENTS/MacOS"
APP_RESOURCES="$APP_CONTENTS/Resources"
APP_BINARY="$APP_MACOS/$APP_NAME"
HELPER_SRC="$ROOT_DIR/Sources/FDMountHelper/ntfs-magic-fdmount.c"
HELPER_BIN="$APP_MACOS/ntfs-magic-fdmount"
NTFS3G_FSKIT_SRC="$ROOT_DIR/Resources/bin/ntfs-3g-fskit"
NTFS3G_FSKIT_BIN="$APP_MACOS/ntfs-3g-fskit"
INFO_PLIST="$APP_CONTENTS/Info.plist"
ICON_SRC="$ROOT_DIR/Resources/AppIcon.icns"

cd "$ROOT_DIR"

pkill -x "$APP_NAME" >/dev/null 2>&1 || true

# Ensure patched ntfs-3g-fskit binary exists (cached in Resources/bin/ntfs-3g-fskit)
if [ ! -x "$NTFS3G_FSKIT_SRC" ] && [ -x "$ROOT_DIR/vendor/build-ntfs-3g.sh" ]; then
  "$ROOT_DIR/vendor/build-ntfs-3g.sh"
fi

swift build --product "$APP_NAME"
BUILD_BINARY="$(swift build --show-bin-path)/$APP_NAME"

rm -rf "$APP_BUNDLE"
mkdir -p "$APP_MACOS" "$APP_RESOURCES"
cp "$BUILD_BINARY" "$APP_BINARY"
chmod +x "$APP_BINARY"

# Build and bundle the fd-passing helper for unprivileged macFUSE FSKit mounts
if [ -f "$HELPER_SRC" ]; then
  clang -Wall -Wextra -Werror -O2 -o "$HELPER_BIN" "$HELPER_SRC"
  chmod 755 "$HELPER_BIN"
fi

# Bundle the patched ntfs-3g-fskit binary inside Contents/MacOS
if [ -x "$NTFS3G_FSKIT_SRC" ]; then
  cp "$NTFS3G_FSKIT_SRC" "$NTFS3G_FSKIT_BIN"
  chmod 755 "$NTFS3G_FSKIT_BIN"
fi

ICON_PLIST_ENTRY=""
if [ -f "$ICON_SRC" ]; then
  cp "$ICON_SRC" "$APP_RESOURCES/AppIcon.icns"
  ICON_PLIST_ENTRY="  <key>CFBundleIconFile</key>
  <string>AppIcon</string>"
fi

cat >"$INFO_PLIST" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key>
  <string>en</string>
  <key>CFBundleDisplayName</key>
  <string>$DISPLAY_NAME</string>
  <key>CFBundleExecutable</key>
  <string>$APP_NAME</string>
$ICON_PLIST_ENTRY
  <key>CFBundleIdentifier</key>
  <string>$BUNDLE_ID</string>
  <key>CFBundleInfoDictionaryVersion</key>
  <string>6.0</string>
  <key>CFBundleName</key>
  <string>$DISPLAY_NAME</string>
  <key>CFBundlePackageType</key>
  <string>APPL</string>
  <key>CFBundleShortVersionString</key>
  <string>0.1.0</string>
  <key>CFBundleVersion</key>
  <string>1</string>
  <key>LSMinimumSystemVersion</key>
  <string>$MIN_SYSTEM_VERSION</string>
  <key>NSPrincipalClass</key>
  <string>NSApplication</string>
  <key>NSHighResolutionCapable</key>
  <true/>
</dict>
</plist>
PLIST

# Sign with a stable local Apple Development identity when available so macOS
# Full Disk Access (TCC) persists across rebuilds; fall back to ad-hoc signing.
SIGN_IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | sed -n 's/.*"\(Apple Development: [^"]*\)".*/\1/p' | head -n 1 || true)"
if [ -n "$SIGN_IDENTITY" ]; then
  for bin in "$HELPER_BIN" "$NTFS3G_FSKIT_BIN"; do
    if [ -x "$bin" ]; then
      codesign --force --sign "$SIGN_IDENTITY" "$bin" >/dev/null 2>&1 || true
    fi
  done
  codesign --force --deep --sign "$SIGN_IDENTITY" "$APP_BUNDLE" >/dev/null 2>&1 || codesign --force --deep --sign - "$APP_BUNDLE" >/dev/null 2>&1 || true
else
  codesign --force --deep --sign - "$APP_BUNDLE" >/dev/null 2>&1 || true
fi

touch "$APP_BUNDLE"

open_app() {
  /usr/bin/open -n "$APP_BUNDLE"
}

case "$MODE" in
  run)
    open_app
    ;;
  --debug|debug)
    lldb -- "$APP_BINARY"
    ;;
  --logs|logs)
    open_app
    /usr/bin/log stream --info --style compact --predicate "process == \"$APP_NAME\""
    ;;
  --telemetry|telemetry)
    open_app
    /usr/bin/log stream --info --style compact --predicate "subsystem == \"$BUNDLE_ID\""
    ;;
  --verify|verify)
    open_app
    sleep 1
    pgrep -x "$APP_NAME" >/dev/null
    ;;
  *)
    echo "usage: $0 [run|--debug|--logs|--telemetry|--verify]" >&2
    exit 2
    ;;
esac
