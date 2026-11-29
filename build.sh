#!/bin/bash
# Builds "Build/App Control Center.app" from source. Usage: ./build.sh [--install | --zip]
#   --install   also copies the app to /Applications and opens it
#   --zip       also makes dist/AppControlCenter-<version>.zip for a GitHub release
set -euo pipefail
cd "$(dirname "$0")"

# Link against the installed SDK version (not the deployment target) so macOS uses the
# current system look instead of a compatibility mode.
SDK_VERSION=$(xcrun --show-sdk-version)
FLAGS=(-c release --arch arm64 --arch x86_64 -Xlinker -platform_version -Xlinker macos -Xlinker 13.0 -Xlinker "$SDK_VERSION")

echo "==> Compiling (release, universal, SDK $SDK_VERSION)…"
swift build "${FLAGS[@]}" 2>&1 | grep -vE "ld: warning: search path|x86_64 architecture is deprecated" || true
BIN=$(swift build "${FLAGS[@]}" --show-bin-path)/AppControlCenter
[ -x "$BIN" ] || { echo "build failed"; exit 1; }

if [ ! -f Resources/AppIcon.icns ]; then
  echo "==> Generating icon…"
  TMP=$(mktemp -d)
  swift Scripts/generate_icon.swift "$TMP/AppIcon.iconset"
  iconutil -c icns "$TMP/AppIcon.iconset" -o Resources/AppIcon.icns
  rm -rf "$TMP"
fi

NAME="App Control Center"
APP="Build/$NAME.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/AppControlCenter"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
cp -R Resources/en.lproj Resources/el.lproj "$APP/Contents/Resources/"

echo "==> Signing (ad-hoc)…"
codesign --force --deep --options runtime --sign - "$APP"

echo "==> Done: $APP"

if [ "${1:-}" = "--zip" ]; then
  VERSION=$(/usr/libexec/PlistBuddy -c "Print CFBundleShortVersionString" Resources/Info.plist)
  mkdir -p dist
  ZIP="dist/AppControlCenter-$VERSION.zip"
  rm -f "$ZIP"
  ditto -c -k --norsrc --noextattr --keepParent "$APP" "$ZIP"
  echo "==> Release archive: $ZIP"
fi

if [ "${1:-}" = "--install" ]; then
  pkill -x AppControlCenter 2>/dev/null || true
  # The app used to be called Rafi: quit it and move it to the Trash.
  if [ -d /Applications/Rafi.app ]; then
    pkill -x Rafi 2>/dev/null || true
    mv /Applications/Rafi.app ~/.Trash/"Rafi $(date +%s).app"
  fi
  rm -rf "/Applications/$NAME.app"
  ditto "$APP" "/Applications/$NAME.app"
  open "/Applications/$NAME.app"
  echo "==> Installed to /Applications"
fi
