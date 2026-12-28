#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

: "${BYTROOM_SIGNING_IDENTITY:?Set BYTROOM_SIGNING_IDENTITY to a Developer ID Application identity}"
: "${BYTROOM_NOTARY_PROFILE:?Set BYTROOM_NOTARY_PROFILE to a notarytool keychain profile}"
case "$BYTROOM_SIGNING_IDENTITY" in
  'Developer ID Application:'*) ;;
  *) echo "A Developer ID Application identity is required for distribution." >&2; exit 1 ;;
esac
VERSION="${BYTROOM_VERSION:-1.0.0}"
if [[ ! "$VERSION" =~ ^[0-9]+(\.[0-9]+){0,2}$ ]]; then
    echo "BYTROOM_VERSION must contain one to three numeric components." >&2
    exit 1
fi
./build.sh
APP="$(pwd)/build/BytRoom.app"
codesign --verify --deep --strict --verbose=2 "$APP"
ARCH="$(lipo -archs "$APP/Contents/MacOS/BytRoom" | tr ' ' '-')"
OUTPUT="$(pwd)/build/BytRoom-${VERSION}-${ARCH}.dmg"
STAGING="$(mktemp -d "${TMPDIR:-/tmp}/bytroom-dmg.XXXXXX")"
trap 'rm -rf "$STAGING"' EXIT
cp -R "$APP" "$STAGING/BytRoom.app"
ln -s /Applications "$STAGING/Applications"
# Never overwrite a release artifact without an explicit removal by the operator.
if [[ -e "$OUTPUT" ]]; then echo "Already exists: $OUTPUT" >&2; exit 1; fi
CANDIDATE="$(dirname "$STAGING")/$(basename "$STAGING").dmg"
trap 'rm -rf "$STAGING"; rm -f "$CANDIDATE"' EXIT
hdiutil create -volname "BytRoom" -srcfolder "$STAGING" -format UDZO "$CANDIDATE"
codesign --force --timestamp --sign "$BYTROOM_SIGNING_IDENTITY" "$CANDIDATE"
xcrun notarytool submit "$CANDIDATE" --keychain-profile "$BYTROOM_NOTARY_PROFILE" --wait
xcrun stapler staple "$CANDIDATE"
xcrun stapler validate "$CANDIDATE"
hdiutil verify "$CANDIDATE"
mv "$CANDIDATE" "$OUTPUT"
shasum -a 256 "$OUTPUT" > "$OUTPUT.sha256"
echo "Notarized installer: $OUTPUT"
