#!/bin/zsh
# Downloads Sparkle, which updates the app, into Vendor/Sparkle. build.sh runs this when it is needed.
set -euo pipefail
cd "$(dirname "$0")/.."

version=2.11.1
checksum=d1ab0b72bb04127d1bc3c530a65521a69399149c772d18937e4b5a18a73ade98

[[ "$(cat Vendor/Sparkle/version 2>/dev/null)" == "$version" ]] && exit
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
echo "Downloading Sparkle $version"
curl -fsSL -o "$work/sparkle.tar.xz" \
  "https://github.com/sparkle-project/Sparkle/releases/download/$version/Sparkle-$version.tar.xz"
echo "$checksum  $work/sparkle.tar.xz" | shasum -a 256 -c - >/dev/null
rm -rf Vendor/Sparkle
mkdir -p Vendor/Sparkle
tar -xJf "$work/sparkle.tar.xz" -C Vendor/Sparkle ./Sparkle.framework ./bin ./LICENSE
echo "$version" > Vendor/Sparkle/version
