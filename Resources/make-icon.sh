#!/bin/bash
# 生成 AppIcon.icns。改图标只需改 generate-icon.swift 后重跑本脚本。
set -euo pipefail
cd "$(dirname "$0")"

WORK="$(mktemp -d /tmp/shelf-icon.XXXXXX)"
ICONSET="$WORK/AppIcon.iconset"
mkdir -p "$ICONSET"

echo "==> 生成 1024 源图"
swift generate-icon.swift "$WORK/icon-1024.png"

echo "==> 缩放各尺寸"
for size in 16 32 128 256 512; do
  sips -z "$size" "$size" "$WORK/icon-1024.png" --out "$ICONSET/icon_${size}x${size}.png" >/dev/null 2>&1
  double=$((size * 2))
  sips -z "$double" "$double" "$WORK/icon-1024.png" --out "$ICONSET/icon_${size}x${size}@2x.png" >/dev/null 2>&1
done

echo "==> 打包 icns"
iconutil -c icns "$ICONSET" -o AppIcon.icns
rm -rf "$WORK"
echo "      AppIcon.icns 已更新"
