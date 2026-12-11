#!/bin/bash
# 构建 GoldWidget.app —— 单文件可执行 + 标准 .app 包
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
SRC="$ROOT/Sources/GoldWidget"
APP="$ROOT/GoldWidget.app"
BIN_NAME="GoldWidget"

echo "==> 清理旧产物"
rm -rf "$APP" "$ROOT/build"
mkdir -p "$ROOT/build" "$APP/Contents/MacOS" "$APP/Contents/Resources"

echo "==> 编译 (arm64, 优化)"
xcrun swiftc \
  -O \
  -target arm64-apple-macos13.0 \
  -framework SwiftUI \
  -framework AppKit \
  -framework Foundation \
  -parse-as-library \
  -o "$ROOT/build/$BIN_NAME" \
  "$SRC"/*.swift

echo "==> 组装 app bundle"
cp "$ROOT/build/$BIN_NAME" "$APP/Contents/MacOS/$BIN_NAME"
chmod +x "$APP/Contents/MacOS/$BIN_NAME"

cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleName</key>            <string>GoldWidget</string>
    <key>CFBundleDisplayName</key>     <string>金价悬浮窗</string>
    <key>CFBundleIdentifier</key>      <string>local.goldwidget.app</string>
    <key>CFBundleVersion</key>         <string>1.0</string>
    <key>CFBundleShortVersionString</key> <string>1.0</string>
    <key>CFBundlePackageType</key>     <string>APPL</string>
    <key>CFBundleExecutable</key>      <string>GoldWidget</string>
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

# 本地临时签名，避免 Gatekeeper 直接拦截
echo "==> 本地签名"
codesign --force --deep --sign - "$APP" 2>/dev/null || echo "   (签名跳过，不影响本机运行)"

echo "==> 完成: $APP"
ls -lh "$APP/Contents/MacOS/$BIN_NAME"
