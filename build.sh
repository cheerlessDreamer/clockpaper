#!/bin/zsh
# Builds BraunWallpaper.app next to this script.
set -euo pipefail
cd "$(dirname "$0")"

APP="BraunWallpaper.app"

# Every clock in the manifest needs a page and its two small drawings, so a typo fails here and not as a blank desktop.
ids=$(plutil -convert json -o - Clocks/clocks.json | /usr/bin/grep -oE '"id":"[^"]+"' | cut -d'"' -f4)
[[ -n "$ids" ]] || { echo "No clocks in Clocks/clocks.json" >&2; exit 1; }
for id in ${(f)ids}; do
  drawing="drawing"
  [[ $id == *\?* ]] && drawing+="-${id#*\?}"
  for file in index.html $drawing-light.png $drawing-dark.png; do
    [[ -f "Clocks/${id%%\?*}/$file" ]] || { echo "Missing Clocks/${id%%\?*}/$file (see Tools/art.sh)" >&2; exit 1; }
  done
done

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>local.braunwallpaper</string>
  <key>CFBundleName</key><string>BraunWallpaper</string>
  <key>CFBundleExecutable</key><string>BraunWallpaper</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>0.1</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSLocationUsageDescription</key><string>The ABW 21 barometer shows the air pressure where you are. Your approximate location, to about 10 km, is sent to the Open-Meteo weather service.</string>
  <key>NSLocationWhenInUseUsageDescription</key><string>The ABW 21 barometer shows the air pressure where you are. Your approximate location, to about 10 km, is sent to the Open-Meteo weather service.</string>
</dict>
</plist>
PLIST

swiftc -O -target "$(uname -m)-apple-macos13.0" \
  -framework AppKit -framework SwiftUI -framework WebKit -framework ServiceManagement -framework CoreLocation \
  Sources/*.swift -o "$APP/Contents/MacOS/BraunWallpaper"

cp -R Clocks Resources/AppIcon.icns "$APP/Contents/Resources/"

codesign --force --sign - "$APP"
echo "Built $(pwd)/$APP"
