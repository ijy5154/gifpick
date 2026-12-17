#!/bin/bash
set -e
cd "$(dirname "$0")"
if ! xcrun --find swiftc >/dev/null 2>&1; then
  echo "먼저 'xcode-select --install' 을 실행해 개발 도구를 설치하세요."; exit 1
fi
APP=GifPick.app
mkdir -p "$APP/Contents/MacOS"
xcrun swiftc -O -target "$(uname -m)-apple-macos12.0" main.swift -o "$APP/Contents/MacOS/GifPick"
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleExecutable</key><string>GifPick</string>
  <key>CFBundleIdentifier</key><string>local.gifpick</string>
  <key>CFBundleName</key><string>GifPick</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>LSMinimumSystemVersion</key><string>12.0</string>
</dict></plist>
PLIST
mkdir -p "$APP/Contents/Resources"
cp AppIcon.icns "$APP/Contents/Resources/"
codesign --force -s - "$APP"
touch "$APP"
echo "완료: $(pwd)/$APP"
open "$APP"
