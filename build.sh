#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release

APP=dist/Gugu.app
BIN="$APP/Contents/MacOS/Gugu"
rm -rf "$APP"
mkdir -p "$(dirname "$BIN")"

cp .build/release/Gugu "$BIN"

# App 图标：Resources/AppIcon.icns（缺失则跳过，不影响构建）
if [ -f "Resources/AppIcon.icns" ]; then
    mkdir -p "$APP/Contents/Resources"
    cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
fi

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>com.example.gugu</string>
    <key>CFBundleName</key><string>Gugu</string>
    <key>CFBundleDisplayName</key><string>Gugu</string>
    <key>CFBundleExecutable</key><string>Gugu</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
    <key>CFBundleShortVersionString</key><string>0.1.0</string>
    <key>CFBundleVersion</key><string>1</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>LSUIElement</key><true/>
    <key>NSHighResolutionCapable</key><true/>
    <key>NSPrincipalClass</key><string>NSApplication</string>
</dict>
</plist>
PLIST

codesign --force --sign - "$APP"
echo "Built $APP"
