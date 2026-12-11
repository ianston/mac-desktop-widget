# 六个坑：现象、根因、正确写法

每一条都是实测踩出来的，现象看似「莫名」，根因都在 macOS 的机制细节里。改代码时按这里的写法做，不要凭直觉改回去。

---

## 1. 窗口拖不动

**现象**
无边框窗口设了 `isMovableByWindowBackground = true`，但鼠标按住卡片完全拖不动，点击也像被吞掉。

**根因**
`isMovableByWindowBackground` 不是「整个窗口可拖」，而是「如果被点击的视图允许，就用它拖窗口」。系统会向 **hitTest 命中的最内层视图** 询问 `mouseDownCanMoveWindow`。`NSHostingView` 因为内容有不透明背景，默认返回 `false`，于是系统认为「这块不能拖」。

只重写外层的 `NSHostingView.mouseDownCanMoveWindow` **无效** —— SwiftUI 内部有大量子视图，命中的是它们。

**正确写法**
在 `NSPanel` 层拦截 `sendEvent`，自己算位移：

```swift
override func sendEvent(_ event: NSEvent) {
    switch event.type {
    case .leftMouseDown:
        dragStartOrigin = frame.origin
        dragStartMouse = NSEvent.mouseLocation
        return                      // 不交给 super，避免 SwiftUI 吃掉

    case .leftMouseDragged:
        guard let o = dragStartOrigin, let m = dragStartMouse else {
            super.sendEvent(event); return
        }
        let now = NSEvent.mouseLocation
        setFrameOrigin(NSPoint(x: o.x + (now.x - m.x),
                               y: o.y + (now.y - m.y)))
        return

    case .leftMouseUp:
        dragStartOrigin = nil; dragStartMouse = nil
        return                      // 拖完在这里存位置

    default:
        super.sendEvent(event)      // 右键等其它事件照常放行
    }
}
```

**注意**：只拦左键。右键必须走 `super`，否则 `.contextMenu` 菜单会失效。

**验证**
用 `CGEvent` 模拟按下→分步拖拽→松开，对比 `CGWindowListCopyWindowInfo` 里的窗口 bounds 是否真的变了。只看代码判断不了。

---

## 2. 位置记忆漂移（重启后位置不对）

**现象**
拖动后重启，卡片回到别的位置；有时偏几十像素，有时直接跳回默认位置。

**根因（两处）**

**2a. 存到了中间帧。** `NSWindow.didMoveNotification` 在拖拽**过程中持续触发**，不是拖完才触发。用它存 `frame.origin`，最后落盘的很可能是某个中间位置。

修法：在 `leftMouseUp` 里直接写：

```swift
func saveOriginNow() {
    UserDefaults.standard.set(frame.origin.x, forKey: "win_x")
    UserDefaults.standard.set(frame.origin.y, forKey: "win_y")
}
```

**2b. 越界判断误杀。** 常见写法 `screen.visibleFrame.intersects(rect)` 要求窗口矩形与屏幕有交集。但如果用 `rect` 时把**旧尺寸**或**不准确的尺寸**传进去，靠近屏幕边缘时容易判成「不在屏幕内」，于是跳回默认位置。

修法：改成「有足够重叠即有效」，并把尺寸用当前真实值：

```swift
let overlap = screen.visibleFrame.intersection(rect)
if overlap.width > 40 && overlap.height > 40 { return origin }
```

**验证**
拖动后读 `defaults read <bundleid> win_x win_y`，再重启读一次，两次必须一致。

---

## 3. 卡片右侧出现白边 / 白角

**现象**
圆角卡片右上角或右侧边缘露一条白线、白三角；窗口比卡片宽一点。

**根因**
SwiftUI 的 `.shadow(...)` 不会画在布局之外，它会**撑大 view 的 `fittingSize`**。用 `fittingSize` 定窗口尺寸时，窗口就比卡片本体大，多出的透明区域在浅色壁纸上显现为白边。

**正确写法**
去掉 SwiftUI 的 `.shadow`，交给窗口：

```swift
// WidgetView 里不要写 .shadow(...)
panel.hasShadow = true        // NSWindow 原生阴影
panel.isOpaque = false
panel.backgroundColor = .clear
```

**验证**
放大截取卡片右上角。注意 Retina 屏截图的像素坐标是逻辑坐标的 2 倍，`screencapture -R` 用的是**逻辑坐标**，别用像素坐标去裁，否则会截错位置。

---

## 4. 窗口高度不跟随内容变化

**现象**
卡片内容行数变了（比如加一行列表、切换显示/隐藏某区块），窗口高度不变，导致底部内容被裁掉或下方留大片空白。

**根因**
AppKit 没有「SwiftUI 内容撑开窗口」的自动机制。窗口尺寸只在创建时按 `fittingSize` 算一次，之后内容变了窗口不动。

**正确写法**
让视图把真实高度上报给窗口：

```swift
// WidgetView 的 body 上挂一个测量层
.background(
    GeometryReader { geo in
        Color.clear
            .onAppear { reportHeight(geo.size.height) }
            .onChange(of: geo.size.height) { h in reportHeight(h) }
    }
)

// 窗口侧：锚定左上角改高度，避免高度变化时卡片上下跳
func applyContentHeight(_ h: CGFloat) {
    guard let p = panel, h > 10 else { return }
    let cur = p.frame
    guard abs(cur.height - h) > 0.5 else { return }
    let top = cur.origin.y + cur.height
    var f = cur
    f.size.height = h
    f.origin.y = top - h
    p.setFrame(f, display: true, animate: false)
}
```

**版本注意**：如果编译目标是 `-target arm64-apple-macos13.0`，`onChange(of:initial:_:)` 新签名不可用，必须用旧签名 `onChange(of:) { newValue in }`。

**验证**
切换内容区块，用 `CGWindowListCopyWindowInfo` 读窗口 Height 是否跟着变。

---

## 5. 层级：贴在桌面上（并接受它的代价）

**层级数值**

```
desktopWindow      = -2147483623
desktopIconWindow  = -2147483603
normalWindow       = 0            ← 普通 App 窗口
floatingWindow     = 3            ← 一直最上层
```

要「像桌面小组件一样贴在桌面上」，取值在 `desktopIconWindow + 1`：

```swift
let iconLevel = Int(CGWindowLevelForKey(.desktopIconWindow))
panel.level = NSWindow.Level(rawValue: iconLevel + 1)
panel.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
```

**代价（必须提前告诉用户，这不是 bug）**
卡片会被**任何普通窗口完全遮住**，遮挡时既看不见也点不到。系统自带的桌面小组件也是这个行为。

必须同时提供一个「临时置顶」开关：

```swift
func setOnTop(_ onTop: Bool) {
    level = onTop ? .floating : desktopLevel
}
```

并在 UI 里给出入口（右键菜单即可）。把用户的选择存进 UserDefaults，下次启动恢复。

**验证**
`CGWindowListCopyWindowInfo` 读 layer 值应为 `-2147483602`。

---

## 6. 菜单栏图标 & 隐藏后的召回路径

**现象**
删掉 `NSStatusItem` 后，点卡片右键「隐藏悬浮窗」，卡片消失了，然后就再也找不到程序 —— 只能杀进程。

**根因**
`LSUIElement=true` 且 `setActivationPolicy(.accessory)` 时进程**没有 Dock 图标**。原来的召回依赖菜单栏图标，删掉就断链。

另一个细节：`hide()` 只写了「已隐藏」标记，**没有切换激活策略**，所以 Dock 图标不会出现。

**正确写法**
隐藏和显示成对切换策略：

```swift
func hideAndRemember() {
    hide()
    UserDefaults.standard.set(true, forKey: "win_hidden")
    NSApp.setActivationPolicy(.regular)      // 让 Dock 图标出现
    NSApp.activate(ignoringOtherApps: true)
}

// show() 末尾
NSApp.setActivationPolicy(.accessory)        // 卡片回来了，Dock 图标隐去
UserDefaults.standard.set(false, forKey: "win_hidden")
```

再实现 `applicationShouldHandleReopen`，点 Dock 图标能召回：

```swift
func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
    if !WindowController.shared.isVisible {
        WindowController.shared.show(state: state)
    }
    return true
}
```

**验证闭环**
1. 隐藏 → `lsappinfo info -only ApplicationType <pid>` 应显示 `type="Foreground"`（有 Dock 图标），且窗口列表里查不到卡片
2. `open -a <app>` 召回 → 卡片出现，类型回到 `type="UIElement"`

**顺带一提**
本机菜单栏图标过多时，macOS 会把**新建的 statusItem 隐藏到不可见**，连最小测试项都不显示 —— 所以「菜单栏没出现」不等于代码写错了。这也说明了为什么不能只靠菜单栏做入口。

另外：`launchctl bootstrap/load` 在受限环境下对任何 plist 都可能返回 `Input/output error`（连 `/bin/sleep` 也失败），不能据此判定开机自启代码有错。优先用 Apple 官方 `SMAppService.mainApp.register()`，失败再退回写 LaunchAgent plist。

---

## 调试技巧

**看窗口层级和位置**

```swift
let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
for w in list where (w[kCGWindowOwnerName as String] as? String)?.contains("你的App名") == true {
    print(w[kCGWindowLayer as String] ?? "", w[kCGWindowBounds as String] ?? "")
}
```

**隐藏所有窗口看桌面真实效果**

```bash
osascript -e 'tell application "System Events" to set visible of every process whose visible is true to false'
```

（该命令在本机可能报 `-10004 权限违例`，需要在系统设置里给终端授予「辅助功能」权限。）

**截图的坐标陷阱**
`screencapture -R x,y,w,h` 用**逻辑坐标**。Retina 屏截出来是 2 倍像素。手动算坐标极易出错，正确做法是先全屏截图缩放看大致位置，再按逻辑坐标精确裁。
