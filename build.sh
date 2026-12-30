#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ -z "${BYTROOM_SIGNING_IDENTITY:-}" ]]; then
    echo "Set BYTROOM_SIGNING_IDENTITY to a stable code-signing identity. Refusing ad-hoc signing." >&2
    exit 1
fi
if ! security find-identity -v -p codesigning | grep -F -q -- "$BYTROOM_SIGNING_IDENTITY"; then
    echo "Code-signing identity not available or trusted: $BYTROOM_SIGNING_IDENTITY" >&2
    exit 1
fi
VERSION="${BYTROOM_VERSION:-1.0.0}"
if [[ ! "$VERSION" =~ ^[0-9]+(\.[0-9]+){0,2}$ ]]; then
    echo "BYTROOM_VERSION must contain one to three numeric components." >&2
    exit 1
fi
swift build -c release
APP="$(pwd)/build/BytRoom.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/BytRoom "$APP/Contents/MacOS/BytRoom"
rm -rf "$APP/Contents/Resources/BytRoom_BytRoom.bundle"
cp -R .build/release/BytRoom_BytRoom.bundle "$APP/Contents/Resources/"
ICONSET="$(mktemp -d)/BytRoom.iconset"
mkdir -p "$ICONSET"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" Sources/BytRoom/Resources/Logo.png --out "$ICONSET/icon_${size}x${size}.png" >/dev/null
    double=$((size * 2))
    sips -z "$double" "$double" Sources/BytRoom/Resources/Logo.png --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/BytRoom.icns"
rm -rf "$(dirname "$ICONSET")"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>CFBundleExecutable</key><string>BytRoom</string><key>CFBundleIdentifier</key><string>com.bytroom.macos</string><key>CFBundleIconFile</key><string>BytRoom</string><key>CFBundleName</key><string>BytRoom</string><key>CFBundlePackageType</key><string>APPL</string><key>CFBundleShortVersionString</key><string>${VERSION}</string><key>CFBundleVersion</key><string>${VERSION}</string><key>LSMinimumSystemVersion</key><string>13.0</string><key>NSLocalNetworkUsageDescription</key><string>Find nearby BytRoom devices for file and clipboard sharing.</string><key>NSBonjourServices</key><array><string>_bytnext._tcp</string></array><key>LSUIElement</key><true/><key>NSHighResolutionCapable</key><true/></dict></plist>
PLIST
plutil -lint "$APP/Contents/Info.plist"
codesign --force --deep --options runtime --timestamp --identifier com.bytroom.macos --sign "$BYTROOM_SIGNING_IDENTITY" "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"
echo "Built $APP"
