#!/bin/bash
# Zostaví IPALoader.app (macOS 11+, universal arm64+x86_64 ak to toolchain dovolí)
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release --arch arm64 --arch x86_64 2>/dev/null || swift build -c release
BIN=$(swift build -c release --show-bin-path)/IPALoader
APP=build/IPALoader.app
rm -rf build && mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/IPALoader"
cp Resources/Info.plist "$APP/Contents/Info.plist"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
codesign --force --deep --sign - "$APP"
cd build && ditto -c -k --keepParent IPALoader.app IPALoader.zip
echo "Hotovo: build/IPALoader.app, build/IPALoader.zip"
