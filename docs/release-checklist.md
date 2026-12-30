# macOS release checklist

This checklist describes the release work that still needs verification; it is not a statement that a particular build has passed.

## Automated checks

From the repository root, run:

```sh
swift test
swift build -c release
bash -n build.sh scripts/build-local.sh scripts/package-dmg.sh
```

The search tests cover nested and hidden files, symbolic links, the result limit, and cancellation. They do not replace manual testing of the app or BYTNext.

## Manual checks

- On supported macOS versions, launch the app, open and close each tool repeatedly, minimize and reopen its windows, and verify the launcher on each connected display.
- Verify BYTSearch within a chosen folder, clipboard history and image saving, login-item settings, and local-network permission handling.
- Test discovery, consent, file transfer and optional text and image clipboard sharing with real supported devices. Test disconnects, disabled features, background behavior, and Android's clipboard restrictions.
- Device identities are currently not verified. Use a trusted network and accept only expected connection requests; do not describe BYTNext as identity-verified.

## Sign and notarize

Public distribution requires an Apple Developer Program membership, a trusted Developer ID Application signing identity, and a configured `notarytool` keychain profile. Set `BYTROOM_SIGNING_IDENTITY`, `BYTROOM_NOTARY_PROFILE`, and, when appropriate, `BYTROOM_VERSION`; then run `scripts/package-dmg.sh`. The script signs and verifies the app, notarizes and staples the DMG, validates the staple, and writes a SHA-256 checksum. Keep signing credentials and profiles out of source control.

On a clean test Mac, install the notarized DMG, check Gatekeeper and first launch, and run the manual checks above. Test the architecture included in the produced DMG; the current build targets the architecture of the build machine rather than a universal binary.
