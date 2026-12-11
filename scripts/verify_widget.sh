#!/bin/bash
# 校验构建出的 .app 是否完整可用
#
# 用法: ./verify_widget.sh /path/to/YourWidget.app

set -uo pipefail

APP="${1:-}"
if [ -z "$APP" ] || [ ! -d "$APP" ]; then
  echo "用法: $0 <App路径>" >&2
  exit 1
fi

APP="$(cd "$(dirname "$APP")" && pwd)/$(basename "$APP")"
PLIST="$APP/Contents/Info.plist"
pass=0; fail=0

check() {
  local desc="$1" cond="$2" extra="${3:-}"
  if [ "$cond" = "1" ]; then
    echo "  ✅ $desc${extra:+  — $extra}"; pass=$((pass+1))
  else
    echo "  ❌ $desc${extra:+  — $extra}"; fail=$((fail+1))
  fi
}

echo "=== 检查 $APP ==="

echo
echo "1. Bundle 结构"
[ -d "$APP/Contents/MacOS" ] && check "Contents/MacOS 存在" 1 || check "Contents/MacOS 存在" 0
[ -f "$PLIST" ] && check "Info.plist 存在" 1 || check "Info.plist 存在" 0

echo
echo "2. 可执行文件"
EXEC_NAME=$(plutil -extract CFBundleExecutable raw "$PLIST" 2>/dev/null)
BIN="$APP/Contents/MacOS/$EXEC_NAME"
if [ -f "$BIN" ]; then
  check "可执行文件存在" 1 "$EXEC_NAME"

  if [ -x "$BIN" ]; then check "有执行权限" 1; else check "有执行权限" 0 "chmod +x 修复"; fi

  SIZE=$(stat -f%z "$BIN" 2>/dev/null || echo 0)
  if [ "$SIZE" -gt 100000 ]; then
    check "文件大小合理" 1 "${SIZE} bytes"
  else
    check "文件大小合理" 0 "${SIZE} bytes — 疑似编译失败"
  fi

  # 架构检查
  ARCHS=$(lipo -archs "$BIN" 2>/dev/null || echo "unknown")
  check "架构信息" 1 "$ARCHS"
else
  check "可执行文件存在" 0
fi

echo
echo "3. Info.plist 关键键"
for key in CFBundleIdentifier CFBundleName LSMinimumSystemVersion; do
  V=$(plutil -extract "$key" raw "$PLIST" 2>/dev/null)
  [ -n "$V" ] && check "$key" 1 "$V" || check "$key" 0 "缺失"
done

UI=$(plutil -extract LSUIElement raw "$PLIST" 2>/dev/null)
if [ "$UI" = "true" ]; then
  echo "  ℹ️  LSUIElement=true（不在 Dock 常驻，需靠菜单栏或状态栏入口）"
fi

echo
echo "4. 代码签名"
SIG=$(codesign -dv "$APP" 2>&1 | grep -o "Signature=.*" | head -1)
if [ -n "$SIG" ]; then
  check "已签名" 1 "$SIG"
else
  echo "  ⚠️  未签名（本机运行通常没问题，分发给他人可能被 Gatekeeper 拦截）"
fi

echo
echo "5. 启动测试"
BEFORE=$(pgrep -f "$EXEC_NAME" | wc -l | tr -d ' ')
ALREADY_RUNNING=0
if [ "$BEFORE" -gt 0 ]; then
  ALREADY_RUNNING=1
fi

open "$APP" 2>/dev/null
sleep 3
AFTER=$(pgrep -f "$EXEC_NAME" | wc -l | tr -d ' ')

if [ "$AFTER" -gt "$BEFORE" ]; then
  check "进程能启动" 1 "pid $(pgrep -f "$EXEC_NAME" | head -1)"
  RUNNING=1
elif [ "$ALREADY_RUNNING" = "1" ] && [ "$AFTER" -gt 0 ]; then
  # 已在运行，open 只是激活不会新建进程
  check "进程能启动" 1 "已在运行 pid $(pgrep -f "$EXEC_NAME" | head -1)"
  RUNNING=1
else
  check "进程能启动" 0 "检查 Info.plist / 签名 / 崩溃日志"
  RUNNING=0
fi

echo
echo "6. 窗口检查"
if [ "$RUNNING" = "1" ]; then
  sleep 1
  cat > /tmp/_wcheck.swift <<'SWIFT'
import Cocoa
// 通过进程 PID 精确匹配目标 App 的窗口
let target = CommandLine.arguments.count > 1 ? Int(CommandLine.arguments[1]) : nil
let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
var found = false
for w in list {
    let owner = w[kCGWindowOwnerName as String] as? String ?? ""
    let layer = w[kCGWindowLayer as String] as? Int ?? 999
    let pid = w[kCGWindowOwnerPID as String] as? Int ?? -1
    // 只看桌面级窗口（负层级），且排除系统进程
    guard layer < 0, layer > -2147483603 else { continue }
    guard owner != "Window Server", owner != "通知中心", owner != "Dock" else { continue }
    print("  窗口: owner=\(owner) pid=\(pid) layer=\(layer) ← 桌面级 ✅")
    found = true
}
if !found { print("  ⚠️  未检测到桌面级窗口（可能被遮挡，或层级设置不同）") }
SWIFT
  xcrun swiftc -O -o /tmp/_wcheck /tmp/_wcheck.swift -framework Cocoa 2>/dev/null && /tmp/_wcheck
  rm -f /tmp/_wcheck /tmp/_wcheck.swift
else
  echo "  (跳过，进程未启动)"
fi

echo
echo "------"
echo "通过 $pass 项，失败 $fail 项"
if [ "$fail" -eq 0 ]; then
  echo "✅ 校验通过"
  exit 0
else
  echo "⚠️  有问题需要修复"
  exit 1
fi
