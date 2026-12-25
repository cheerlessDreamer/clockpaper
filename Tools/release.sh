#!/bin/zsh
# Makes a release in Releases/<version>: a signed and notarised DMG, the update feed and the Homebrew cask.
# It uploads nothing except to Apple for notarising, and prints the commands that publish it.
# Notes for the release go in notes/<version>.md. RELEASING.md has the one-time setup.
set -euo pipefail
cd "$(dirname "$0")/.."
source ./release.conf

profile=clockpaper    # the notarytool login saved in the keychain
out="Releases/$VERSION"
dmg="$out/Clockpaper.dmg"
notes="notes/$VERSION.md"
fail() { echo "$1" >&2; exit 1 }

[[ -n "$SPARKLE_PUBLIC_KEY" ]] || fail "Set SPARKLE_PUBLIC_KEY in release.conf first (see RELEASING.md)"
[[ -z "$(git status --porcelain --untracked-files=no)" ]] || fail "Commit your changes first, so the release matches the project"
[[ -f "$notes" ]] || fail "Write what is new in $notes first"
[[ ! -e "$out" ]] || fail "$out exists. Raise VERSION and BUILD in release.conf, or delete the folder to make it again"
if git rev-parse -q --verify "refs/tags/v$VERSION" >/dev/null; then fail "v$VERSION is already released"; fi
identity=$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: .*\)"/\1/p' | head -1)
[[ -n "$identity" ]] || fail "There is no Developer ID Application certificate in the keychain (see RELEASING.md)"
xcrun notarytool history --keychain-profile "$profile" >/dev/null 2>&1 ||
  fail "notarytool has no working login called $profile (see RELEASING.md)"

SIGN_IDENTITY="$identity" ./build.sh

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir "$work/dmg" "$work/feed"
ditto Clockpaper.app "$work/dmg/Clockpaper.app"
ln -s /Applications "$work/dmg/Applications"
hdiutil create -quiet -volname Clockpaper -srcfolder "$work/dmg" -fs APFS -format ULFO "$work/feed/Clockpaper.dmg"
codesign --sign "$identity" --timestamp "$work/feed/Clockpaper.dmg"
echo "Sending to Apple to notarise, which usually takes a few minutes"
xcrun notarytool submit "$work/feed/Clockpaper.dmg" --keychain-profile "$profile" --wait | tee "$work/notary.txt"
grep -q "status: Accepted" "$work/notary.txt" || fail "Apple did not accept it. See why with: xcrun notarytool log <id> --keychain-profile $profile"
xcrun stapler staple "$work/feed/Clockpaper.dmg"
spctl --assess --type open --context context:primary-signature "$work/feed/Clockpaper.dmg"

# The feed only lists the newest version, which is all Sparkle needs.
cp "$notes" "$work/feed/Clockpaper.md"
Vendor/Sparkle/bin/generate_appcast --embed-release-notes \
  --download-url-prefix "https://github.com/$REPO/releases/download/v$VERSION/" "$work/feed"
grep -q "sparkle:edSignature" "$work/feed/appcast.xml" || fail "The update feed is not signed"

mkdir -p "$out"
cp "$work/feed/Clockpaper.dmg" "$work/feed/appcast.xml" "$out/"
cat > "$out/clockpaper.rb" <<CASK
cask "clockpaper" do
  version "$VERSION"
  sha256 "$(shasum -a 256 "$dmg" | cut -d' ' -f1)"

  url "https://github.com/$REPO/releases/download/v#{version}/Clockpaper.dmg"
  name "Clockpaper"
  desc "Classic clocks as live desktop wallpaper"
  homepage "https://github.com/$REPO"

  auto_updates true
  depends_on macos: ">= :ventura"

  app "Clockpaper.app"

  zap trash: "~/Library/Preferences/io.dannytaylor.clockpaper.plist"
end
CASK

cat <<NEXT

Made $out. Open the DMG and try the app, then publish it with:

  git tag v$VERSION && git push origin main v$VERSION
  gh release create v$VERSION "$dmg" "$out/appcast.xml" --repo $REPO --title "Clockpaper $VERSION" --notes-file "$notes"

and copy $out/clockpaper.rb to Casks/ in the homebrew-tap repo.
NEXT
