#!/bin/bash
# Builds build/Grabber.app using only Apple's Command Line Tools.
set -euo pipefail
cd "$(dirname "$0")/.."
source scripts/sdk.sh
swift build -c release --product Grabber
app=build/Grabber.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/Grabber" "$app/Contents/MacOS/Grabber"
if [ ! -f build/AppIcon.icns ]; then
  swift scripts/make-icon.swift build/AppIcon.iconset
  iconutil -c icns build/AppIcon.iconset -o build/AppIcon.icns
fi
cp build/AppIcon.icns "$app/Contents/Resources/"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>io.github.arhopkins3.grabber</string>
  <key>CFBundleName</key><string>Grabber</string>
  <key>CFBundleExecutable</key><string>Grabber</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>15.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>NSNetworkVolumesUsageDescription</key><string>Grabber saves finished videos to the network drive you choose.</string>
</dict></plist>
PLIST
codesign --force --sign - "$app"
echo "Built $PWD/$app"
