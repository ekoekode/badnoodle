#!/bin/zsh
# Builds BadNoodle.app with the command line tools (no Xcode).
set -e
cd "${0:h}"
# The newest SDKs need Xcode's SwiftUI macro plugin; use an older one when it is installed.
OLD=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk
[[ -z $SDKROOT && -d $OLD ]] && export SDKROOT=$OLD
SCRATCH=${SCRATCH:-$HOME/Library/Caches/BadNoodle-build}
swift build -c release --scratch-path "$SCRATCH"
BIN=$(swift build -c release --scratch-path "$SCRATCH" --show-bin-path)
APP=${APP:-BadNoodle.app}
rm -rf "$APP"; mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/BadNoodle" "$APP/Contents/MacOS/"
cp AppIcon.icns "$APP/Contents/Resources/"
for b in "$BIN"/*.bundle(N); do cp -R "$b" "$APP/Contents/Resources/"; done
cp LICENSE "$APP/Contents/Resources/LICENSE-CablePeek.txt"
cp Vendor/WhatCable/LICENSE "$APP/Contents/Resources/LICENSE-WhatCable.txt"
cp Vendor/WhatCable/THIRD_PARTY_NOTICES.md "$APP/Contents/Resources/"
cp ICONS-LICENSE.txt "$APP/Contents/Resources/"
cat > "$APP/Contents/Info.plist" <<'P'
<?xml version="1.0" encoding="UTF-8"?><plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>io.github.ekoekode.badnoodle</string>
<key>CFBundleName</key><string>BadNoodle</string><key>CFBundleExecutable</key><string>BadNoodle</string>
<key>CFBundlePackageType</key><string>APPL</string><key>CFBundleShortVersionString</key><string>0.5.17</string>
<key>LSMinimumSystemVersion</key><string>14.0</string><key>CFBundleIconFile</key><string>AppIcon</string><key>LSUIElement</key><true/></dict></plist>
P
codesign --force --sign - "$APP"
echo "Built $APP"
