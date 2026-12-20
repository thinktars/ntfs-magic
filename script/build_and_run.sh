#!/usr/bin/env bash
set -euo pipefail

MODE="${1:-run}"
APP_NAME="NTFSMagic"
DISPLAY_NAME="NTFS Magic"
MIN_SYSTEM_VERSION="15.0"

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"

# Preserve explicit caller env overrides while loading optional gitignored signing.local.env
CLI_BUNDLE_ID="${BUNDLE_ID:-}"
CLI_SIGN_IDENTITY="${SIGN_IDENTITY:-}"
if [ -f "$ROOT_DIR/signing.local.env" ]; then
  # shellcheck disable=SC1091
  source "$ROOT_DIR/signing.local.env"
fi
if [ -n "$CLI_BUNDLE_ID" ]; then BUNDLE_ID="$CLI_BUNDLE_ID"; fi
if [ -n "$CLI_SIGN_IDENTITY" ]; then SIGN_IDENTITY="$CLI_SIGN_IDENTITY"; fi

BUNDLE_ID="${BUNDLE_ID:-io.ntfsmagic.app}"
SIGN_IDENTITY="${SIGN_IDENTITY:-}"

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

# Bundle custom brand fonts (e.g. GeistPixel.ttf) inside Contents/Resources/Fonts
if [ -d "$ROOT_DIR/Resources/Fonts" ]; then
  mkdir -p "$APP_RESOURCES/Fonts"
  cp "$ROOT_DIR/Resources/Fonts/"*.ttf "$APP_RESOURCES/Fonts/" 2>/dev/null || true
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

# Sign with configured SIGN_IDENTITY (from signing.local.env or env), otherwise auto-detect
# a local Apple Development identity so macOS Full Disk Access persists across rebuilds;
# fall back to ad-hoc signing ("-").
if [ -z "$SIGN_IDENTITY" ]; then
  SIGN_IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null | sed -n 's/.*"\(Apple Development: [^"]*\)".*/\1/p' | head -n 1 || true)"
fi

SIGN_FLAGS=(--force)
if [[ "$SIGN_IDENTITY" == Developer\ ID\ Application:* ]]; then
  SIGN_FLAGS+=(--options runtime --timestamp)
fi

if [ -n "$SIGN_IDENTITY" ]; then
  for bin in "$HELPER_BIN" "$NTFS3G_FSKIT_BIN"; do
    if [ -x "$bin" ]; then
      codesign "${SIGN_FLAGS[@]}" --sign "$SIGN_IDENTITY" "$bin" >/dev/null 2>&1 || true
    fi
  done
  codesign "${SIGN_FLAGS[@]}" --deep --sign "$SIGN_IDENTITY" "$APP_BUNDLE" >/dev/null 2>&1 || codesign --force --deep --sign - "$APP_BUNDLE" >/dev/null 2>&1 || true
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
