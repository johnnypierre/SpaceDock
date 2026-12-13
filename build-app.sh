#!/bin/bash
# Compile DockApp en binaire universel, assemble DockApp.app et l'emballe dans un .dmg.
# À lancer sur macOS 13+ avec Xcode.
set -euo pipefail
cd "$(dirname "$0")"

VERSION="1.0.0"
APP="DockApp.app"
DMG="DockApp-$VERSION.dmg"

# Les Command Line Tools seuls ont échoué à compiler ce projet (CLT 27.2, macOS 27.3) :
# si xcode-select pointe dessus et que Xcode.app est installé, on compile avec Xcode.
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
cp "$BIN_DIR/DockApp" "$APP/Contents/MacOS/DockApp"
cp "Assets/AppIcon.icns" "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>CFBundleName</key><string>DockApp</string>
    <key>CFBundleDisplayName</key><string>DockApp</string>
    <key>CFBundleIdentifier</key><string>local.dockapp</string>
    <key>CFBundleExecutable</key><string>DockApp</string>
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

# Signature ad hoc : suffisante en local, mais Gatekeeper bloque l'app une fois téléchargée (voir le README).
codesign --force --sign - "$APP"

# Image disque : l'app à côté d'un raccourci vers /Applications, pour l'installer en la glissant dessus.
STAGING="$(mktemp -d)"
trap 'rm -rf "$STAGING"' EXIT
ditto "$APP" "$STAGING/$APP"
ln -s /Applications "$STAGING/Applications"
rm -f "$DMG"
hdiutil create -quiet -volname "DockApp" -srcfolder "$STAGING" -format UDZO "$DMG"

echo "OK : $APP (lancer avec : open $APP) et $DMG"
