#!/bin/zsh
# Remakes the app icon. Only needed after changing how it looks: the result is kept in the project, and build.sh
# copies it into the app. The settings window's drawings are the drawing.svg files in Clocks, edited by hand.
set -euo pipefail
cd "$(dirname "$0")/.."
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

swiftc -O Tools/icon.swift -o "$work/icon"
mkdir "$work/AppIcon.iconset"
"$work/icon" "$work/AppIcon.iconset"
mkdir -p Resources
iconutil -c icns "$work/AppIcon.iconset" -o Resources/AppIcon.icns
echo "Made Resources/AppIcon.icns"
