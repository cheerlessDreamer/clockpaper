#!/bin/zsh
# Builds HTMLWallpaper.app next to this script.
set -euo pipefail
cd "$(dirname "$0")"

APP="HTMLWallpaper.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>local.htmlwallpaper</string>
  <key>CFBundleName</key><string>HTMLWallpaper</string>
  <key>CFBundleExecutable</key><string>HTMLWallpaper</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

swiftc -O -target "$(uname -m)-apple-macos13.0" \
  -framework AppKit -framework WebKit -framework ServiceManagement \
  Sources/main.swift -o "$APP/Contents/MacOS/HTMLWallpaper"

codesign --force --sign - "$APP"
echo "Built $(pwd)/$APP"
