#!/bin/bash
# タスク帳.app を組み立てる。出力: build/タスク帳.app
set -euo pipefail
cd "$(dirname "$0")"
APP="build/タスク帳.app"
MC="${TMPDIR:-/tmp}/taskbook-swift-cache"
rm -rf build
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" build/AppIcon.iconset

swiftc -O -module-cache-path "$MC" -o "$APP/Contents/MacOS/TaskBook" Sources/main.swift \
  -framework Cocoa -framework WebKit
cp Info.plist "$APP/Contents/Info.plist"
cp web/index.html web/editor.html web/seed.json "$APP/Contents/Resources/"

swift -module-cache-path "$MC" make-icon.swift build/AppIcon.iconset
iconutil -c icns build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"

codesign --force --sign - "$APP"
echo "OK: $(pwd)/$APP"
