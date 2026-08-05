#!/bin/bash
# 生成 Resources/AppIcon.icns
#
# 流程：从源图标 PNG 用 sips 缩放到各档 -> iconutil 组装。
# 只保留 16/32/128/256 四档（含 @2x，最大 512px），丢掉 512/1024 大图以缩小体积。
#
# 用法: ./Scripts/make_icon.sh [源图标.png]   （默认 Resources/icon.png）
set -euo pipefail
cd "$(dirname "$0")/.."

SRC="${1:-Resources/icon.png}"
if [ ! -f "$SRC" ]; then
    echo "找不到源图标: $SRC" >&2
    echo "请先放置源图标，或指定路径：./Scripts/make_icon.sh <1024x1024 PNG>" >&2
    exit 1
fi

WORK="$(mktemp -d)"
trap 'rm -rf "$WORK"' EXIT
ICONSET="$WORK/AppIcon.iconset"
mkdir -p "$ICONSET"

# 1x 档位
for px in 16 32 128 256; do
    sips -z "$px" "$px" "$SRC" --out "$ICONSET/icon_${px}x${px}.png" >/dev/null
done
# 2x（Retina）档位
sips -z 32  32  "$SRC" --out "$ICONSET/icon_16x16@2x.png"   >/dev/null
sips -z 64  64  "$SRC" --out "$ICONSET/icon_32x32@2x.png"   >/dev/null
sips -z 256 256 "$SRC" --out "$ICONSET/icon_128x128@2x.png" >/dev/null
sips -z 512 512 "$SRC" --out "$ICONSET/icon_256x256@2x.png" >/dev/null

iconutil -c icns "$ICONSET" -o Resources/AppIcon.icns

echo "完成: Resources/AppIcon.icns ($(ls -lh Resources/AppIcon.icns | awk '{print $5}'))"
