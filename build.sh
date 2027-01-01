#!/bin/sh
set -eu
cd "$(dirname "$0")"
out="${1:-build}"
app="$out/EchoDive.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" "$out/EchoDive.iconset"
swiftc -parse-as-library -D ICON Mark.swift -o "$out/render-icon"
"$out/render-icon" "$out/EchoDive.iconset"
iconutil -c icns "$out/EchoDive.iconset" -o "$app/Contents/Resources/EchoDive.icns"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>local.echodive.reader</string>
<key>CFBundleIconFile</key><string>EchoDive.icns</string>
<key>CFBundleName</key><string>EchoDive</string>
<key>CFBundleExecutable</key><string>EchoDive</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundleShortVersionString</key><string>0.2.1</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSUIElement</key><true/>
<key>LSMinimumSystemVersion</key><string>26.0</string>
</dict></plist>
PLIST
swiftc -O -parse-as-library -D MENU Voice.swift Speech.swift Menu.swift Mark.swift -o "$app/Contents/MacOS/EchoDive"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
swiftc -O -parse-as-library Voice.swift Speech.swift -o "$out/skydive-voice"
"$out/skydive-voice" --self-test
