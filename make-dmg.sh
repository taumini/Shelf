#!/bin/bash
# 只重打 DMG，不重新编译、不动 dist/Shelf.app
# 用法：bash make-dmg.sh [版本号]
set -euo pipefail
cd "$(dirname "$0")"

VERSION="${1:-}"
if [ -z "$VERSION" ]; then
  VERSION="$(grep -E 'static let current = "' Sources/Shelf/Version.swift | head -1 | sed -E 's/.*"([^"]+)".*/\1/')"
fi

APP="dist/Shelf.app"
if [ ! -d "$APP" ]; then
  echo "找不到 ${APP}，先跑 ./build.sh"; exit 1
fi

DMG="dist/Shelf-${VERSION}.dmg"

# 旧 DMG 全部删掉，dist 里只留当前版本
shopt -s nullglob
for old in dist/Shelf-*.dmg; do
  if [ "$old" != "$DMG" ]; then
    rm -f "$old"
    echo "==> 删除旧包 $(basename "$old")"
  fi
done
rm -f "$DMG"

STAGE="$(mktemp -d /tmp/shelf-dmg.XXXXXX)"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"

echo "==> 生成 $(basename "$DMG")"
# hdiutil create -srcfolder 在新版 macOS 已废弃且会挂临时卷失败，
# 改用 diskutil image create from。
diskutil image create from --format UDZO --volumeName "Shelf ${VERSION}" "$STAGE" "$DMG" > /tmp/shelf-dmg.log 2>&1
rm -rf "$STAGE"

if [ ! -f "$DMG" ]; then
  echo "DMG 创建失败："
  cat /tmp/shelf-dmg.log
  exit 1
fi

echo "      $(du -h "$DMG" | cut -f1)  ${DMG}"
