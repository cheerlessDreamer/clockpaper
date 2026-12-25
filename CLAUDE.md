# Clockpaper

A free Mac app that shows classic Braun clocks and watches, keeping real time, as live desktop wallpaper. It does one
thing only, so keep it, its text and its website simple. The folder is still called `braun-desktop`, from before the app
was named. The public repo is `cheerlessDreamer/clockpaper`.

## Parts

- `Clocks/`: a page per clock (inline SVG, CSS and JS), listed in `clocks.json`. `drawing.svg` is its small icon, in
  light colours only: `Gallery.swift` and `Tools/site.sh` make the dark one by swapping colours, so keep both in step.
- `Clocks/sizing.js`: shared by all the pages. Sizes keep lines on whole pixels.
- `Sources/`: the Swift app (AppKit, SwiftUI, WKWebView). No Dock icon and no Xcode project. Opening the app shows the
  settings.
- `site/`: the website, clockpaper.app. It shows the real clock pages inside a MacBook drawn in CSS. GitHub Pages puts it
  online after each push that changes it or the clocks (`.github/workflows/site.yml`).
- `docs/hands.svg`: the README picture.

## Commands

- `./build.sh` makes `Clockpaper.app`, signed for this Mac only.
- `Tools/site.sh [address]` makes the website in `_site/`, deleting what was there. See it with
  `python3 -m http.server 8000 -d _site`.
- `Tools/release.sh` makes a release. It needs the owner's certificate and keys, so the owner runs it. See `RELEASING.md`.

## Decisions

- Light mode: background `#ece7de`, ink `#1d1d1b`, second hand `#ed8008`. Yellow is too faint there.
- Dark mode: background `#141413`, ink `#f4f4f1`, second hand `#f6b40e`.
- No setting for background colours.
- The Braun logo stays on the clock faces. The app is free, and an unofficial tribute to Dietrich Lubs and Dieter Rams.
- Release notes are a short list. Text is plain and concise, in British English.

## Take care

- Installed copies and the website's download button use the latest GitHub release. Never publish one without
  `appcast.xml` and `Clockpaper.dmg`, or updates and downloads break. Pushing commits doesn't trigger an update.
- Raise both `VERSION` and `BUILD` in `release.conf` for a release, and update the cask in the `homebrew-tap` repo after it.
- Never put the update key or any login in the project. The repo is public.
