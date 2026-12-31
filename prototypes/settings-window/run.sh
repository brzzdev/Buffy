#!/bin/zsh
# PROTOTYPE, throw away. Builds "Buffy Settings Prototype.app" and starts it. Pass "build" to stop after building.
set -euo pipefail
here="${0:A:h}"
app="$here/build/Buffy Settings Prototype.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
(cd "$here" && blood build -o "$app/Contents/MacOS/Buffy Settings Prototype")
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Buffy Settings Prototype</string>
<key>CFBundleIdentifier</key><string>dev.brzz.buffy.settings-prototype</string>
<key>CFBundleName</key><string>Buffy</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.0.1</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
codesign --force --options runtime --timestamp=none --sign - "$app"
codesign --verify --strict "$app"
print -r -- "Built $app"
[[ "${1:-}" == build ]] && exit
open "$app"
print -r -- "Buffy is running with nothing shown. Open it again to see the window:"
print -r -- "  open ${(q)app}"
