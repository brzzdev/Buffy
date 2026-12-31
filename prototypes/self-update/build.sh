#!/bin/zsh
# PROTOTYPE, throw away. Builds and signs version $1. Pass "dmg" as well to make its DMG.
# Needs SIGN_IDENTITY, SPARKLE (an unpacked Sparkle release), and SPARKLE_PUBLIC_KEY.
set -euo pipefail
here="${0:A:h}"
version="$1"
out="$here/build/$version"
app="$out/SimpleScroll Prototype.app"
contents="$app/Contents"
rm -rf "$out"
mkdir -p "$contents/MacOS" "$contents/Frameworks" "$contents/Library/LaunchAgents"
swiftc -O -swift-version 6 -target arm64-apple-macosx27.3 -F "$SPARKLE" -framework Sparkle \
  -Xlinker -rpath -Xlinker @executable_path/../Frameworks "$here/main.swift" -o "$contents/MacOS/SimpleScroll Prototype"
ditto "$SPARKLE/Sparkle.framework" "$contents/Frameworks/Sparkle.framework"
cat > "$contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>SimpleScroll Prototype</string>
<key>CFBundleIdentifier</key><string>dev.brzz.SimpleScroll.prototype</string>
<key>CFBundleName</key><string>SimpleScroll Prototype</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>$version</string>
<key>CFBundleVersion</key><string>$version</string>
<key>LSMinimumSystemVersion</key><string>27.3</string>
<key>LSUIElement</key><true/>
<key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
<key>SUAutomaticallyUpdate</key><true/>
<key>SUEnableAutomaticChecks</key><true/>
<key>SUFeedURL</key><string>http://localhost:8000/appcast.xml</string>
<key>SUPublicEDKey</key><string>$SPARKLE_PUBLIC_KEY</string>
</dict></plist>
PLIST
cat > "$contents/Library/LaunchAgents/dev.brzz.SimpleScroll.prototype.agent.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>Label</key><string>dev.brzz.SimpleScroll.prototype.agent</string>
<key>BundleProgram</key><string>Contents/MacOS/SimpleScroll Prototype</string>
<key>ProgramArguments</key><array><string>SimpleScroll Prototype</string><string>--agent</string></array>
<key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>
<key>ProcessType</key><string>Interactive</string>
<key>RunAtLoad</key><true/>
</dict></plist>
PLIST
sparkle="$contents/Frameworks/Sparkle.framework"
for part in "$sparkle/Versions/B/XPCServices/Downloader.xpc" "$sparkle/Versions/B/XPCServices/Installer.xpc" \
  "$sparkle/Versions/B/Autoupdate" "$sparkle/Versions/B/Updater.app" "$sparkle" "$app"; do
  codesign --force --options runtime --timestamp --preserve-metadata=entitlements --sign "$SIGN_IDENTITY" "$part"
done
codesign --verify --deep --strict "$app"
if [[ "${2:-}" != dmg ]]; then print -r -- "$out"; exit; fi
staging="$(mktemp -d)"
ditto "$app" "$staging/SimpleScroll Prototype.app"
ln -s /Applications "$staging/Applications"
hdiutil create -quiet -volname "SimpleScroll Prototype" -srcfolder "$staging" -format UDZO "$out/SimpleScroll Prototype.dmg"
rm -rf "$staging"
codesign --timestamp --sign "$SIGN_IDENTITY" "$out/SimpleScroll Prototype.dmg"
print -r -- "$out"
