#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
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
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict><key>CFBundleExecutable</key><string>BytRoom</string><key>CFBundleIdentifier</key><string>com.bytroom.macos</string><key>CFBundleIconFile</key><string>BytRoom</string><key>CFBundleName</key><string>BytRoom</string><key>CFBundlePackageType</key><string>APPL</string><key>LSUIElement</key><true/><key>NSHighResolutionCapable</key><true/></dict></plist>
PLIST
codesign --force --deep --sign "${BYTROOM_SIGNING_IDENTITY:--}" "$APP"
echo "Built $APP"
