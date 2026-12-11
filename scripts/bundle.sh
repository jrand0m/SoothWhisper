#!/usr/bin/env bash
# Assemble build/SoothWhisper.app from the SwiftPM release build.
set -euo pipefail
cd "$(dirname "$0")/.."
BIN=$(swift build -c release --product SoothWhisper --show-bin-path)
APP=build/SoothWhisper.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/SoothWhisper" "$APP/Contents/MacOS/SoothWhisper"
cp Support/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp Support/Info.plist "$APP/Contents/Info.plist"
# SwiftPM resource bundles from dependencies (if any)
for b in "$BIN"/*.bundle; do [ -e "$b" ] && cp -R "$b" "$APP/Contents/Resources/"; done
VERSION="${VERSION:-$(git describe --tags --abbrev=0 2>/dev/null | sed 's/^v//')}"
if [ -n "${VERSION:-}" ]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $VERSION" -c "Set :CFBundleVersion $VERSION" "$APP/Contents/Info.plist"
fi
codesign --force --deep --sign - --entitlements Support/SoothWhisper.entitlements "$APP" >/dev/null
echo "Built $APP"
