#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

if ! xcode-select -p >/dev/null 2>&1; then
    echo "Install Xcode Command Line Tools with: xcode-select --install" >&2
    exit 1
fi

swift build -c release
mkdir -p build
STAGING=$(mktemp -d "$(pwd)/build/.bytroom-local.XXXXXX")
trap 'rm -rf "$STAGING"' EXIT
APP="$STAGING/BytRoom Local.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/BytRoom "$APP/Contents/MacOS/BytRoom"
cp -R .build/release/BytRoom_BytRoom.bundle "$APP/Contents/Resources/"

ICONSET="$STAGING/BytRoom.iconset"
mkdir -p "$ICONSET"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" Sources/BytRoom/Resources/Logo.png --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
    double=$((size * 2))
    sips -z "$double" "$double" Sources/BytRoom/Resources/Logo.png --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/BytRoom.icns"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>BytRoom</string>
<key>CFBundleIdentifier</key><string>com.bytroom.macos.local</string>
<key>CFBundleIconFile</key><string>BytRoom</string>
<key>CFBundleName</key><string>BytRoom Local</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0.0</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSMinimumSystemVersion</key><string>13.0</string>
<key>NSLocalNetworkUsageDescription</key><string>Find nearby BytRoom devices for file and clipboard sharing.</string>
<key>NSBonjourServices</key><array><string>_bytnext._tcp</string></array>
<key>LSUIElement</key><true/>
<key>NSHighResolutionCapable</key><true/>
</dict></plist>
PLIST

# This signature is for a local development build; it is not a release signature.
codesign --force --deep --sign - "$APP"
codesign --verify --deep --strict "$APP"
OUTPUT="$(pwd)/build/BytRoom Local.app"
rm -rf "$OUTPUT"
mv "$APP" "$OUTPUT"
echo "Built $OUTPUT"
echo "Open it with: open \"build/BytRoom Local.app\""
