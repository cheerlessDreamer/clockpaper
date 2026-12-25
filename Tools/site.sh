#!/bin/bash
# Puts the web page together in _site: site/, the clocks, and dark versions of their drawings.
# Usage: Tools/site.sh [address the page will have]
set -euo pipefail
cd "$(dirname "$0")/.."
address=${1:-http://localhost:8000}

rm -rf _site
cp -R site _site
cp -R Clocks _site/Clocks
for drawing in _site/Clocks/*/drawing*.svg; do
  # The same colours as Gallery.swift.
  sed -e 's/#1d1d1b/#f4f4f1/g' -e 's/#ece7de/#141413/g' -e 's/#ed8008/#f6b40e/g' "$drawing" > "${drawing%.svg}-dark.svg"
done
sed -e "s|SITE_URL|${address%/}|g" site/index.html > _site/index.html
echo "Made _site"
