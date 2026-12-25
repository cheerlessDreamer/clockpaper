#!/bin/zsh
# Builds Clockpaper.app next to this script, for both Apple silicon and Intel Macs.
# It is signed for this Mac only, unless SIGN_IDENTITY names a Developer ID certificate (Tools/release.sh does that).
set -euo pipefail
cd "$(dirname "$0")"

APP="Clockpaper.app"
IDENTITY="${SIGN_IDENTITY:--}"
source ./release.conf
Tools/get-sparkle.sh

# Every clock in the manifest needs a page and its small drawing, so a typo fails here and not as a blank desktop.
ids=$(plutil -convert json -o - Clocks/clocks.json | /usr/bin/grep -oE '"id":"[^"]+"' | cut -d'"' -f4)
[[ -n "$ids" ]] || { echo "No clocks in Clocks/clocks.json" >&2; exit 1; }
for id in ${(f)ids}; do
  drawing="drawing"
  [[ $id == *\?* ]] && drawing+="-${id#*\?}"
  for file in index.html $drawing.svg; do
    [[ -f "Clocks/${id%%\?*}/$file" ]] || { echo "Missing Clocks/${id%%\?*}/$file" >&2; exit 1; }
  done
done

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleIdentifier</key><string>io.dannytaylor.clockpaper</string>
  <key>CFBundleName</key><string>Clockpaper</string>
  <key>CFBundleExecutable</key><string>Clockpaper</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$BUILD</string>
  <key>LSMinimumSystemVersion</key><string>13.0</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSLocationUsageDescription</key><string>The ABW 21 barometer shows the air pressure where you are. Your approximate location, to about 10 km, is sent to the Open-Meteo weather service.</string>
  <key>NSLocationWhenInUseUsageDescription</key><string>The ABW 21 barometer shows the air pressure where you are. Your approximate location, to about 10 km, is sent to the Open-Meteo weather service.</string>
</dict>
</plist>
PLIST

if [[ -n "$SPARKLE_PUBLIC_KEY" ]]; then
  plutil -insert SUFeedURL -string "$FEED_URL" "$APP/Contents/Info.plist"
  plutil -insert SUPublicEDKey -string "$SPARKLE_PUBLIC_KEY" "$APP/Contents/Info.plist"
  plutil -insert SUEnableAutomaticChecks -bool YES "$APP/Contents/Info.plist"
  plutil -insert SUVerifyUpdateBeforeExtraction -bool YES "$APP/Contents/Info.plist"
else
  echo "No SPARKLE_PUBLIC_KEY in release.conf, so this build has no updates"
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
builds=()
for arch in arm64 x86_64; do
  swiftc -O -target "$arch-apple-macos13.0" -module-name Clockpaper \
    -F Vendor/Sparkle -framework Sparkle -Xlinker -rpath -Xlinker @executable_path/../Frameworks \
    -framework AppKit -framework SwiftUI -framework WebKit -framework ServiceManagement -framework CoreLocation \
    Sources/*.swift -o "$work/$arch" &
  builds+=($!)
done
for build in $builds; do wait $build; done
lipo -create "$work/arm64" "$work/x86_64" -output "$APP/Contents/MacOS/Clockpaper"

cp -R Clocks Resources/AppIcon.icns "$APP/Contents/Resources/"
cp Vendor/Sparkle/LICENSE "$APP/Contents/Resources/Sparkle licence.txt"
sparkle="$APP/Contents/Frameworks/Sparkle.framework"
ditto Vendor/Sparkle/Sparkle.framework "$sparkle"
rm -rf "$sparkle/XPCServices" "$sparkle/Versions/B/XPCServices"    # only for sandboxed apps

# Inside out, as Sparkle asks. The hardened runtime, which Apple needs for notarising, won't load Sparkle into a build
# signed for this Mac only.
signing=(--force --sign "$IDENTITY")
[[ "$IDENTITY" == "-" ]] || signing+=(--options runtime --timestamp)
codesign $signing "$sparkle/Versions/B/Autoupdate"
codesign $signing "$sparkle/Versions/B/Updater.app"
codesign $signing "$sparkle"
codesign $signing --entitlements Resources/Clockpaper.entitlements "$APP"
codesign --verify --deep --strict "$APP"
echo "Built $(pwd)/$APP $VERSION ($BUILD)"
