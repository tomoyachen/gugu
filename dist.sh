#!/bin/bash
# 分发打包脚本：通用二进制(Gugu.app) -> ad-hoc 签名 -> 打 dmg
#
# 用法: ./dist.sh
#
# 可选环境变量:
#   ARCHS="--arch arm64"     只打 Apple Silicon 包（默认双架构 arm64+x86_64）
set -euo pipefail
cd "$(dirname "$0")"

NAME="Gugu"
ARCHS="${ARCHS:---arch arm64 --arch x86_64}"
OUT_DIR="dist"
APP="$OUT_DIR/$NAME.app"
BIN="$APP/Contents/MacOS/$NAME"
DMG="$OUT_DIR/$NAME.dmg"

echo "==> 1/4 编译 release ($ARCHS)"
swift build -c release $ARCHS

echo "==> 2/4 组装 $APP"
rm -rf "$APP"
mkdir -p "$(dirname "$BIN")"
# 多架构构建(--arch)的通用二进制在 .build/apple/Products/Release 下，
# 单架构构建的在 .build/release 下
if [ -f ".build/apple/Products/Release/$NAME" ]; then
    SRC=".build/apple/Products/Release/$NAME"
else
    SRC=".build/release/$NAME"
fi
cp "$SRC" "$BIN"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleIdentifier</key><string>com.example.gugu</string>
    <key>CFBundleName</key><string>Gugu</string>
    <key>CFBundleDisplayName</key><string>Gugu</string>
    <key>CFBundleExecutable</key><string>Gugu</string>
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

echo "==> 3/4 ad-hoc 签名"
codesign --force --sign - "$APP"

echo "---- 校验 ----"
ARCH_INFO="$(lipo -info "$BIN")"
echo "$ARCH_INFO"
# 默认双架构下，产物必须是通用二进制，否则 Intel Mac 跑不了
if [[ "$ARCHS" == *"x86_64"* && "$ARCH_INFO" != *"x86_64"* ]]; then
    echo "错误: 请求了双架构但产物不含 x86_64，中止。" >&2
    exit 1
fi
codesign -dv --verbose=2 "$APP" 2>&1 | grep -E 'Identifier|Signature' || true

echo "==> 4/4 制作 dmg"
mkdir -p "$OUT_DIR"
rm -f "$DMG"
hdiutil create -volname "$NAME" -srcfolder "$APP" -ov -format UDZO "$DMG"

echo ""
echo "完成: $DMG"
echo ""
echo "发给用户后，对方可能需要在终端执行（Sequoia 及以上系统必须）:"
echo "  xattr -dr com.apple.quarantine /Applications/$NAME.app"
