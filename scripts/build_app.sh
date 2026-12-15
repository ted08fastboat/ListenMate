#!/bin/bash
# 构建 ListenMate.app 并做 ad-hoc 签名（直接调用 swiftc，不依赖 Xcode / SwiftPM）
set -euo pipefail
cd "$(dirname "$0")/.."

echo "==> compiling"
mkdir -p build dist
swiftc -O \
  -target arm64-apple-macos26.0 \
  -sdk "$(xcrun --show-sdk-path)" \
  -module-name ListenMate \
  Sources/ListenMate/*.swift \
  -o build/ListenMate

APP="dist/ListenMate.app"

echo "==> assemble $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp build/ListenMate "$APP/Contents/MacOS/ListenMate"
cp Resources/Info.plist "$APP/Contents/Info.plist"
if [ -f Resources/AppIcon.icns ]; then
  cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
  /usr/libexec/PlistBuddy -c "Delete :CFBundleIconFile" "$APP/Contents/Info.plist" 2>/dev/null || true
  /usr/libexec/PlistBuddy -c "Add :CFBundleIconFile string AppIcon" "$APP/Contents/Info.plist"
fi
codesign --force --deep --sign - "$APP"

echo "==> done: $APP"
