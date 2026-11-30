#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
APP=build/CacheBar.app
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
for arch in arm64 x86_64; do
  swiftc -O -parse-as-library -target "$arch-apple-macosx14.0" *.swift -o "build/CacheBar-$arch"
done
lipo -create build/CacheBar-arm64 build/CacheBar-x86_64 -output "$APP/Contents/MacOS/CacheBar"
rm build/CacheBar-arm64 build/CacheBar-x86_64
cat > "$APP/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.cachebar</string>
<key>CFBundleName</key><string>CacheBar</string>
<key>CFBundleExecutable</key><string>CacheBar</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.3</string>
<key>CFBundleIconFile</key><string>CacheBar</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
P
mkdir -p "$APP/Contents/Resources"
"$APP/Contents/MacOS/CacheBar" --iconset build/CacheBar.iconset
iconutil -c icns build/CacheBar.iconset -o "$APP/Contents/Resources/CacheBar.icns"
rm -r build/CacheBar.iconset
codesign --force --sign - "$APP"
"$APP/Contents/MacOS/CacheBar" --self-test
