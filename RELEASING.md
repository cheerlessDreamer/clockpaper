# Releasing Clockpaper

## Once

1. **Certificate.** In Xcode: Settings → Accounts → your team → Manage Certificates → + → Developer ID Application.
2. **Notarising login.** Make an app-specific password at account.apple.com, then run this, which asks for it and saves
   it in the keychain:

       xcrun notarytool store-credentials clockpaper --apple-id <your Apple ID> --team-id <your team ID>

3. **Update key.** Run `Tools/get-sparkle.sh`, then `Vendor/Sparkle/bin/generate_keys`. Put the public key it prints in
   `release.conf`. Back up the private key somewhere safe and outside this project
   (`Vendor/Sparkle/bin/generate_keys -x <file>`): installed copies only accept updates signed with it.
4. **Repos.** The repo named in `release.conf` must exist and be public, and so must one called `homebrew-tap`.

## Every time

1. Raise `VERSION` and `BUILD` in `release.conf`.
2. Write what is new in `notes/<version>.md`.
3. Commit, then run `Tools/release.sh`.
4. Try the DMG, then run the commands it prints.
