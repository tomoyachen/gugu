#!/bin/bash
# 构建带样式的 dmg：自定义磁盘图标 + 引导背景图 + Applications 拖拽布局。
#
# 用法: ./Scripts/make_dmg.sh
#
# 素材来源（想换背景就改这两个文件）:
#   Resources/AppIcon.icns          -> app 图标 / 磁盘图标
#   Resources/dmg-background.png    -> 窗口背景图（建议 660x440，拖拽引导）
#
# 依赖: 需要已经 Build 好的 Gugu.app（本脚本会先调用 ./build.sh）。
set -euo pipefail
cd "$(dirname "$0")/.."

# 1. 构建带图标的 Gugu.app（build.sh 会自动嵌入 Resources/AppIcon.icns）
./build.sh

# 2. 组装镜像内容
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
ditto dist/Gugu.app "$STAGE/Gugu.app"
ln -s /Applications "$STAGE/Applications"
# 背景图按高度等比缩放到窗口高度 440（不变形），再居中裁剪到宽 660：
# 两侧超出的部分居中裁掉。避免 Finder 按原尺寸渲染大图导致显示过大，同时减小 dmg 体积
sips --resampleHeight 440 Resources/dmg-background.png --out "$STAGE/background.png" >/dev/null
BG_W="$(sips -g pixelWidth "$STAGE/background.png" | tail -1 | awk '{print $2}')"
if [ "$BG_W" -gt 660 ]; then
    sips -c 440 660 "$STAGE/background.png" >/dev/null
fi

# 3. 清理可能残留的 Gugu 挂载，避免卷名冲突
hdiutil detach /Volumes/Gugu 2>/dev/null || true
hdiutil detach "/Volumes/Gugu 1" 2>/dev/null || true

# 4. UDRW 中间镜像
rm -f /tmp/Gugu-styled.dmg dist/Gugu.dmg
hdiutil create -volname Gugu -srcfolder "$STAGE" -fs HFS+ -format UDRW /tmp/Gugu-styled.dmg >/dev/null

# 5. 挂载到 /Volumes/Gugu，让 Finder 正常接管（窗口由 osascript 配置）
hdiutil attach /tmp/Gugu-styled.dmg >/dev/null
sleep 2

# 6+7. Finder 布局：先设背景（文件需可见才能被引用），再隐藏背景文件，最后放图标。
#      顺序不能反过来——隐藏后再设背景会触发 Finder 类型转换错误（-1700）。
osascript <<'EOF'
tell application "Finder"
    tell disk "Gugu"
        open
        activate
        set theWin to container window
        set current view of theWin to icon view
        set toolbar visible of theWin to false
        set statusbar visible of theWin to false
        set bounds of theWin to {120, 160, 780, 628}
        tell icon view options of theWin
            set arrangement to not arranged
            set icon size to 128
            set background picture to POSIX file "/Volumes/Gugu/background.png"
        end tell
        set position of item "Gugu.app" of theWin to {180, 160}
        set position of item "Applications" of theWin to {485, 160}
    end tell
end tell
EOF

# 7. 布局落盘后，再隐藏背景文件：不出现在窗口里，但仍可被用作窗口背景
SetFile -a V /Volumes/Gugu/background.png

# 7b. 自定义磁盘图标（挂载后显示为 Gugu 的图表图标）
cp Resources/AppIcon.icns /Volumes/Gugu/.VolumeIcon.icns
SetFile -a C /Volumes/Gugu

# 8. 卸载并压缩成最终 dmg
sleep 1
hdiutil detach /Volumes/Gugu >/dev/null
mkdir -p dist
hdiutil convert /tmp/Gugu-styled.dmg -format UDZO -o dist/Gugu.dmg >/dev/null

echo "完成: dist/Gugu.dmg"
