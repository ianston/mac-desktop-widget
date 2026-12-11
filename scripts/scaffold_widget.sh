#!/bin/bash
# 从模板构建一个 macOS 桌面悬浮小组件 App
#
# 用法:
#   ./scaffold_widget.sh <输出目录> [App名称] [BundleID]
#
# 示例:
#   ./scaffold_widget.sh ~/Desktop/MyWidget "金价小组件" local.my.widget
#
# 依赖: 已安装 Xcode 或 Command Line Tools (xcrun swiftc)

set -euo pipefail

OUT_DIR="${1:-}"
APP_NAME="${2:-桌面小组件}"
BUNDLE_ID="${3:-local.widget.app}"

if [ -z "$OUT_DIR" ]; then
  echo "用法: $0 <输出目录> [App名称] [BundleID]" >&2
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
TEMPLATE="$SCRIPT_DIR/../assets/GoldWidget"

if [ ! -d "$TEMPLATE" ]; then
  echo "错误: 找不到模板目录 $TEMPLATE" >&2
  exit 1
fi

# 检查编译环境
if ! command -v xcrun >/dev/null 2>&1; then
  echo "错误: 未找到 xcrun，请先安装 Xcode Command Line Tools:" >&2
  echo "  xcode-select --install" >&2
  exit 1
fi

# 架构自适应（Apple Silicon / Intel 都能编译）
ARCH="$(uname -m)"
case "$ARCH" in
  arm64) TARGET="arm64-apple-macos13.0" ;;
  x86_64) TARGET="x86_64-apple-macos13.0" ;;
  *) echo "错误: 不支持的架构 $ARCH" >&2; exit 1 ;;
esac

mkdir -p "$OUT_DIR"
OUT_DIR="$(cd "$OUT_DIR" && pwd)"
PROJ="$OUT_DIR/GoldWidget"
APP="$OUT_DIR/GoldWidget.app"
BIN_NAME="GoldWidget"

echo "==> 复制模板到 $PROJ"
rm -rf "$PROJ"
mkdir -p "$PROJ"
cp -R "$TEMPLATE/Sources" "$PROJ/"
cp "$TEMPLATE/build.sh" "$PROJ/"

echo "==> 编译 ($TARGET)"
rm -rf "$APP" "$PROJ/build"
mkdir -p "$PROJ/build" "$APP/Contents/MacOS" "$APP/Contents/Resources"

xcrun swiftc \
  -O \
  -target "$TARGET" \
  -framework SwiftUI \
  -framework AppKit \
  -framework Foundation \
  -parse-as-library \
  -o "$PROJ/build/$BIN_NAME" \
  "$PROJ/Sources/GoldWidget"/*.swift

echo "==> 组装 app bundle"
cp "$PROJ/build/$BIN_NAME" "$APP/Contents/MacOS/$BIN_NAME"
chmod +x "$APP/Contents/MacOS/$BIN_NAME"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>            <string>$BIN_NAME</string>
    <key>CFBundleDisplayName</key>     <string>$APP_NAME</string>
    <key>CFBundleIdentifier</key>      <string>$BUNDLE_ID</string>
    <key>CFBundleVersion</key>         <string>1.0</string>
    <key>CFBundleShortVersionString</key> <string>1.0</string>
    <key>CFBundlePackageType</key>     <string>APPL</string>
    <key>CFBundleExecutable</key>      <string>$BIN_NAME</string>
    <key>LSMinimumSystemVersion</key>  <string>13.0</string>
    <key>LSUIElement</key>             <true/>
    <key>NSHighResolutionCapable</key> <true/>
    <key>NSAppTransportSecurity</key>
    <dict>
        <key>NSAllowsArbitraryLoads</key> <true/>
    </dict>
</dict>
</plist>
PLIST

echo "==> 本地临时签名"
codesign --force --deep --sign - "$APP" 2>/dev/null || echo "   (签名跳过，不影响本机运行)"

echo "==> 完成"
echo "    App: $APP"
echo "    双击即可运行；开机自启在卡片右键菜单里开启"
