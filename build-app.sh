#!/bin/bash
# Compile DockApp et assemble DockApp.app (à lancer sur macOS 13+ avec Xcode ou les Command Line Tools).
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release

APP="DockApp.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp ".build/release/DockApp" "$APP/Contents/MacOS/DockApp"

cat > "$APP/Contents/Info.plist" <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key><string>DockApp</string>
    <key>CFBundleDisplayName</key><string>DockApp</string>
    <key>CFBundleIdentifier</key><string>local.dockapp</string>
    <key>CFBundleExecutable</key><string>DockApp</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>13.0</string>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
EOF

codesign --force --sign - "$APP"
echo "OK : $APP — lancer avec : open $APP"
