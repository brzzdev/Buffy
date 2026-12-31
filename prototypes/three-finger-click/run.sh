#!/bin/zsh
# PROTOTYPE, throw away. Set SIGN_IDENTITY to keep the permission between builds. Builds "Buffy Prototype.app" and prints where it is. Pass "install" to put it in /Applications and open it.
set -euo pipefail
here="${0:A:h}"
app="$here/build/Buffy Prototype.app"
macos="$app/Contents/MacOS"
rm -rf "$app"
mkdir -p "$macos"
swiftc -O -swift-version 6 "$here/range/main.swift" -o "$macos/Buffy Prototype"
swiftc -O -swift-version 6 "$here/swift/main.swift" -o "$macos/twin-swift"
(cd "$here/blood" && blood build -o "$macos/twin-blood")
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>Buffy Prototype</string>
<key>CFBundleIdentifier</key><string>dev.brzz.buffy.prototype</string>
<key>CFBundleName</key><string>Buffy Prototype</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSMinimumSystemVersion</key><string>15.0</string>
</dict></plist>
PLIST
for part in "$macos/twin-swift" "$macos/twin-blood" "$app"; do
  codesign --force --options runtime --timestamp=none --sign "${SIGN_IDENTITY:--}" "$part"
done
codesign --verify --strict "$app"
if [[ "${1:-}" == install ]]; then
  rm -rf "/Applications/Buffy Prototype.app"
  ditto "$app" "/Applications/Buffy Prototype.app"
  open "/Applications/Buffy Prototype.app"
  app="/Applications/Buffy Prototype.app"
fi
print -r -- "$app"
