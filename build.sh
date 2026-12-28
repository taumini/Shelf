#!/bin/bash
# Shelf 打包脚本
# 版本号唯一真相源是 Sources/Shelf/Version.swift，本脚本自动读取并写入 Info.plist。
# 改版本号前请先经用户确认。
set -euo pipefail
cd "$(dirname "$0")"

VERSION="$(grep -E 'static let current = "' Sources/Shelf/Version.swift | head -1 | sed -E 's/.*"([^"]+)".*/\1/')"
BUILD_NUM="$(grep -E 'static let build = "' Sources/Shelf/Version.swift | head -1 | sed -E 's/.*"([^"]+)".*/\1/')"
if [ -z "$VERSION" ]; then
  echo "无法从 Version.swift 读取版本号"; exit 1
fi

echo "==> Shelf ${VERSION} (build ${BUILD_NUM})"

if [ ! -f Resources/AppIcon.icns ]; then
  echo "==> 图标不存在，先生成"
  bash Resources/make-icon.sh
fi

echo "==> 编译"
# 第一个 --disable-sandbox 是 SwiftPM 的（编译 Package.swift 时用）；
# -Xswiftc 那个传给编译器，关掉宏插件服务的 seatbelt —— macOS 27 起 sandbox-exec 被禁，
# 不传会导致 @State/@Observable/#Preview 等宏报 "produced malformed response"。
swift build -c release --disable-sandbox -Xswiftc -disable-sandbox

APP="dist/Shelf.app"
echo "==> 组装 ${APP}"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp .build/release/Shelf "$APP/Contents/MacOS/Shelf"
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
cp Resources/Info.plist "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString ${VERSION}" "$APP/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion ${BUILD_NUM}" "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"

echo "==> 清理扩展属性"
xattr -cr "$APP"

# Finder 会在 cp 之后回写 com.apple.FinderInfo / fileprovider 属性，
# 这些会让 codesign 直接报 "detritus not allowed"。每次签名前点掉，失败再重试。
clean_xattrs() {
  xattr -d com.apple.FinderInfo "$APP" 2>/dev/null || true
  xattr -d "com.apple.fileprovider.fpfs#P" "$APP" 2>/dev/null || true
}

echo "==> ad-hoc 签名"
# --strip-disallowed-xattrs：iCloud/FileProvider 会在 cp 之后立刻回写
# com.apple.FinderInfo / com.apple.fileprovider.fpfs#P，
# 手工 xattr -d 根本赶不上，交给 codesign 自己剥掉最省事。
signed=0
attempt=1
while [ "$attempt" -le 3 ]; do
  clean_xattrs
  if codesign --force --sign - --identifier com.shelf.app --strip-disallowed-xattrs "$APP" 2>/tmp/shelf-sign.err; then
    clean_xattrs
    if codesign --verify --deep --strict "$APP" 2>/tmp/shelf-verify.err; then
      signed=1
      break
    fi
  fi
  echo "     第 ${attempt} 次未通过，清理后重试"
  attempt=$((attempt + 1))
  sleep 0.4
done

if [ "$signed" -ne 1 ]; then
  echo "签名失败："
  cat /tmp/shelf-sign.err 2>/dev/null || true
  cat /tmp/shelf-verify.err 2>/dev/null || true
  exit 1
fi
echo "==> 签名校验通过"

echo "==> 打包 DMG"
bash make-dmg.sh "${VERSION}"

echo ""
echo "构建完成"
echo "  app: dist/Shelf.app"
echo "  dmg: dist/Shelf-${VERSION}.dmg"
