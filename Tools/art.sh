#!/bin/zsh
# Remakes the drawings in the settings window and the app icon. Only needed after changing how a clock or the icon
# looks: the results are kept in the project, and build.sh copies them into the app.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

swiftc -O Tools/drawings.swift -o "$work/drawings"
swiftc -O Tools/icon.swift -o "$work/icon"
"$work/drawings" Clocks
mkdir "$work/AppIcon.iconset"
"$work/icon" "$work/AppIcon.iconset"
mkdir -p Resources
iconutil -c icns "$work/AppIcon.iconset" -o Resources/AppIcon.icns
echo "Made the drawings and Resources/AppIcon.icns"
