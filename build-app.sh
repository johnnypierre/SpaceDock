#!/bin/bash
# Builds SpaceDock as a universal binary, assembles SpaceDock.app and packs it into a .dmg.
# Run on macOS 13+ with Xcode.
set -euo pipefail
cd "$(dirname "$0")"

VERSION="1.2.2"
APP="SpaceDock.app"
# Fixed name, so the README can link to releases/latest/download/SpaceDock.dmg for every version.
DMG="SpaceDock.dmg"

# The Command Line Tools alone failed to build this project (CLT 27.2, macOS 27.3):
# if xcode-select points to them and Xcode.app is installed, build with Xcode instead.
XCODE_DEV="/Applications/Xcode.app/Contents/Developer"
if [[ -z "${DEVELOPER_DIR:-}" && -d "$XCODE_DEV" \
      && "$(xcode-select -p 2>/dev/null)" == "/Library/Developer/CommandLineTools" ]]; then
    export DEVELOPER_DIR="$XCODE_DEV"
fi

BUILD=(swift build -c release --arch arm64 --arch x86_64)
"${BUILD[@]}"
BIN_DIR="$("${BUILD[@]}" --show-bin-path)"

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/SpaceDock" "$APP/Contents/MacOS/SpaceDock"
cp "Assets/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"
# One <language>.lproj per localization, English included: the system lists the languages the app has
# by these directories, so an English user is never handed another language.
cp -R Resources/*.lproj "$APP/Contents/Resources/"

cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>CFBundleDevelopmentRegion</key><string>en</string>
    <key>CFBundleName</key><string>SpaceDock</string>
    <key>CFBundleDisplayName</key><string>SpaceDock</string>
    <key>CFBundleIdentifier</key><string>io.github.johnnypierre.SpaceDock</string>
    <key>CFBundleExecutable</key><string>SpaceDock</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>$VERSION</string>
    <key>CFBundleVersion</key><string>$VERSION</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
EOF

# Ad hoc signature: enough locally, but Gatekeeper blocks the app once downloaded (see the README).
codesign --force --sign - "$APP"

# Disk image: the app next to a shortcut to /Applications, to install it by dragging it there.
STAGING="$(mktemp -d)"
trap 'rm -rf "$STAGING"' EXIT
ditto "$APP" "$STAGING/$APP"
ln -s /Applications "$STAGING/Applications"
rm -f "$DMG"
hdiutil create -quiet -volname "SpaceDock" -srcfolder "$STAGING" -format UDZO "$DMG"

echo "OK: $APP (run with: open $APP) and $DMG"
