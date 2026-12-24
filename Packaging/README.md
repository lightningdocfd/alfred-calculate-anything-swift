# Packaging

`build.sh` builds the universal `calc` binary and produces `dist/CalculateAnything.alfredworkflow`.

## Build

```sh
Packaging/build.sh
```

It runs `swift build -c release --arch arm64 --arch x86_64`, checks `lipo -info`, stages `calc`, `info.plist`, the icons, strips and ad-hoc signs the binary, zips it and prints the stripped binary and zip sizes and the sha256. It builds in a temporary folder (`Packaging/dist.tmp.*`) and replaces `dist` only on success, so a failed build keeps the previous package. The root `info.plist` is the workflow definition; every script filter runs `./calc -- "<query>"` (text after `--` is never read as a flag, so typing `--refresh` only searches) and it has no API-key settings.

## Developer ID signing and notarization

1. Install a "Developer ID Application" certificate, then build with `SIGN_IDENTITY="Developer ID Application: Name (TEAMID)" Packaging/build.sh`. This signs with the hardened runtime and a timestamp.
2. Store credentials once: `xcrun notarytool store-credentials calc-notary --apple-id you@example.com --team-id TEAMID`.
3. Or set `NOTARY_PROFILE=calc-notary` when running `build.sh` to submit the zip automatically. The script submits a byte-for-byte `.zip` copy of the workflow (it is already a zip; wrapping it in a second zip would hide `calc` from the service). To submit by hand: `cp Packaging/dist/CalculateAnything.alfredworkflow /tmp/calc-notary.zip && xcrun notarytool submit /tmp/calc-notary.zip --keychain-profile calc-notary --wait`. The service accepts a zip containing a signed binary.
4. Stapling does not apply: `stapler` cannot attach a ticket to a bare binary or a zip. Do nothing further; Gatekeeper fetches the ticket online on first run. Offline first runs of a quarantined copy will fail the check, so ship the notarized zip unchanged and never re-zip it after notarizing.

## Quarantine

A workflow downloaded in a browser carries `com.apple.quarantine`, and the extracted `calc` inherits it. With an ad-hoc signature macOS blocks the first run ("cannot be opened") and Alfred shows no results. Fix it once:

```sh
xattr -dr com.apple.quarantine "$HOME/Library/Application Support/Alfred/Alfred.alfredpreferences/workflows/user.workflow.XXXX"
```

Replace `user.workflow.XXXX` with this workflow's folder name (Alfred: right-click the workflow, "Open in Finder"), or right-click the workflow folder in Alfred, "Open in Terminal", and run `xattr -dr com.apple.quarantine .`. A Developer ID signed and notarized build does not need this.

Building needs full Xcode 16 or later (Swift 6.0 toolchain). The Command Line Tools alone cannot link the x86_64 half of the universal binary.
