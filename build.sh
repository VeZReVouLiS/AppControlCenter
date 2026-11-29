#!/bin/bash
# Builds Build/Rafi.app from source. Usage: ./build.sh [--install]
#   --install   also copies the app to /Applications and opens it
set -euo pipefail
cd "$(dirname "$0")"

# Link against the installed SDK version (not the deployment target) so macOS uses the
# current system look instead of a compatibility mode.
SDK_VERSION=$(xcrun --show-sdk-version)
FLAGS=(-c release --arch arm64 --arch x86_64 -Xlinker -platform_version -Xlinker macos -Xlinker 13.0 -Xlinker "$SDK_VERSION")

echo "==> Compiling (release, universal, SDK $SDK_VERSION)…"
swift build "${FLAGS[@]}" 2>&1 | grep -vE "ld: warning: search path|x86_64 architecture is deprecated" || true
BIN=$(swift build "${FLAGS[@]}" --show-bin-path)/Rafi
[ -x "$BIN" ] || { echo "build failed"; exit 1; }

if [ ! -f Resources/AppIcon.icns ]; then
  echo "==> Generating icon…"
  TMP=$(mktemp -d)
  swift Scripts/generate_icon.swift "$TMP/AppIcon.iconset"
  iconutil -c icns "$TMP/AppIcon.iconset" -o Resources/AppIcon.icns
  rm -rf "$TMP"
fi

APP="Build/Rafi.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/Rafi"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
cp -R Resources/en.lproj Resources/el.lproj "$APP/Contents/Resources/"

echo "==> Signing (ad-hoc)…"
codesign --force --deep --options runtime --sign - "$APP"

echo "==> Done: $APP"

if [ "${1:-}" = "--install" ]; then
  pkill -x Rafi 2>/dev/null || true
  rm -rf /Applications/Rafi.app
  ditto "$APP" /Applications/Rafi.app
  open /Applications/Rafi.app
  echo "==> Installed to /Applications"
fi
