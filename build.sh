#!/bin/bash
set -eu
cd "$(dirname "$0")"
app="${APP:-../Vicsap Studio.app}"
mkdir -p "$app/Contents/MacOS"
mkdir -p "$app/Contents/Resources"
tmp=$(mktemp -d)
mkdir -p "$tmp/Studio.iconset"
swiftc MakeIcon.swift -o "$tmp/draw"
"$tmp/draw" "$tmp/Studio.iconset" "$app/Contents/Resources/Studio.icns"
clang -O2 -c sensors.c -o "$tmp/s.o"
swiftc -O -import-objc-header stats.h main.swift Preferences.swift Characters.swift Volumes.swift Dashboard.swift Features.swift "$tmp/s.o" -framework IOKit -o "$app/Contents/MacOS/VicsapStudio"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>VicsapStudio</string>
<key>CFBundleIdentifier</key><string>com.vicsap.monitor.studio</string>
<key>CFBundleIconFile</key><string>Studio</string>
<key>CFBundleName</key><string>Vicsap Studio</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0.1</string>
<key>CFBundleVersion</key><string>5</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
ext="$app/Contents/PlugIns/MacWidget.appex"
mkdir -p "$ext/Contents/MacOS"
cp widget.plist "$ext/Contents/Info.plist"
source widget-build.sh
codesign --force --sign - --entitlements widget.entitlements "$ext"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
