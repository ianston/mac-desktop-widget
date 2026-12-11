import SwiftUI
import AppKit

// MARK: - 可拖动的宿主视图
// NSHostingView 因内容不透明，mouseDownCanMoveWindow 默认返回 false，
// 导致 isMovableByWindowBackground 完全失效、卡片拖不动。

final class DraggableHostingView<Content: View>: NSHostingView<Content> {
    override var mouseDownCanMoveWindow: Bool { true }
}

// MARK: - 无边框悬浮面板

final class FloatingPanel: NSPanel {

    // 拖动状态
    private var dragStartOrigin: NSPoint?
    private var dragStartMouse: NSPoint?
    private var didMove = false

    /// 在窗口层拦截左键事件，自己实现拖动。
    /// 不能在 view 层做：SwiftUI 会独占 hitTest 命中的内层视图，
    /// 系统询问 mouseDownCanMoveWindow 时拿到的是内层默认值 false。
    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            dragStartOrigin = frame.origin
            dragStartMouse = NSEvent.mouseLocation
            didMove = false
            return   // 不交给 super，避免 SwiftUI 吃掉

        case .leftMouseDragged:
            guard let o = dragStartOrigin, let m = dragStartMouse else {
                super.sendEvent(event); return
            }
            let now = NSEvent.mouseLocation
            let dx = now.x - m.x
            let dy = now.y - m.y
            if abs(dx) > 2 || abs(dy) > 2 { didMove = true }
            setFrameOrigin(NSPoint(x: o.x + dx, y: o.y + dy))
            return

        case .leftMouseUp:
            let moved = didMove
            dragStartOrigin = nil
            dragStartMouse = nil
            didMove = false
            if moved {
                // 直接存最终位置：用 didMoveNotification 会读到中间帧，
                // 导致记住的位置与真实位置差几十像素
                saveOriginNow()
            }
            return

        default:
            super.sendEvent(event)
        }
    }
    init(content: NSView) {
        super.init(
            contentRect: NSRect(x: 0, y: 0, width: 236, height: 170),
            styleMask: [.nonactivatingPanel, .fullSizeContentView, .borderless],
            backing: .buffered,
            defer: false
        )
        self.contentView = content
        self.isOpaque = false
        self.backgroundColor = .clear
        // 桌面小组件不需要窗口投影，避免在浅色壁纸上出现灰边
        self.hasShadow = false

        // 关键：贴在桌面上，位于桌面图标之上、所有普通窗口之下。
        // desktopIconWindow 之上 1 级，保证不被桌面图标遮挡；
        // 低于 normalWindow(0)，所以任何 App 窗口都会盖住它。
        let iconLevel = Int(CGWindowLevelForKey(.desktopIconWindow))
        self.level = NSWindow.Level(rawValue: iconLevel + 1)

        // canJoinAllSpaces: 切桌面仍可见；stationary: 不随切 Space 滑动
        self.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]

        self.isMovableByWindowBackground = true
        self.hidesOnDeactivate = false
        self.animationBehavior = .none
        // 不抢焦点
        self.becomesKeyOnlyIfNeeded = true
        self.isReleasedWhenClosed = false
    }

    // 允许拖动但点击不激活 app
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// 立即把当前 frame.origin 写入偏好
    func saveOriginNow() {
        let d = UserDefaults.standard
        d.set(frame.origin.x, forKey: "win_x")
        d.set(frame.origin.y, forKey: "win_y")
        Log.w("saveOriginNow: \(frame.origin)")
    }

    // MARK: 层级切换
    // 桌面层级下卡片会被所有窗口盖住，需要时临时置顶方便拖动/查看

    private var desktopLevel: NSWindow.Level {
        NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
    }

    func setOnTop(_ onTop: Bool) {
        self.level = onTop ? .floating : desktopLevel
    }

    var isOnTop: Bool { level == .floating }
}

// MARK: - 窗口控制

@MainActor
final class WindowController {
    static let shared = WindowController()

    private var panel: FloatingPanel?
    private var hosting: DraggableHostingView<WidgetView>?
    private var visibilityObserver: NSObjectProtocol?

    var isVisible: Bool { panel?.isVisible ?? false }

    func show(state: AppState) {
        if panel == nil {
            let view = WidgetView(state: state)
            let hv = DraggableHostingView(rootView: view)
            hv.wantsLayer = true
            hv.layer?.backgroundColor = NSColor.clear.cgColor
            hv.translatesAutoresizingMaskIntoConstraints = true

            // 按内容真实尺寸定窗口，避免留白或裁切
            hv.layoutSubtreeIfNeeded()
            let fit = hv.fittingSize
            let size = NSSize(
                width: max(fit.width, 236),
                height: max(fit.height, 150)
            )
            hv.frame = NSRect(origin: .zero, size: size)
            hosting = hv

            let p = FloatingPanel(content: hv)
            p.setContentSize(size)
            panel = p

            // 恢复用户上次选择的层级（默认桌面底层）
            if UserDefaults.standard.bool(forKey: "on_top") {
                p.setOnTop(true)
            }

            // 恢复上次位置（仅位置，尺寸由内容决定）
            if let origin = savedOrigin(for: size) {
                Log.w("show: 恢复位置 \(origin.x),\(origin.y)")
                p.setFrameOrigin(origin)
            } else {
                let raw = UserDefaults.standard.object(forKey: "win_x")
                Log.w("show: 无有效位置(raw=\(String(describing: raw))) → 右上角")
                positionTopRight(p)
            }
            Log.w("show: 最终 frame=\(p.frame)")
            observeMove(p)
        }

        panel?.orderFrontRegardless()
        panel?.alphaValue = 1
        // 卡片已显示，Dock 图标可以隐去
        NSApp.setActivationPolicy(.accessory)
        UserDefaults.standard.set(false, forKey: "win_hidden")
    }

    /// 按内容真实高度调整窗口（视图层上报，最可靠）
    func applyContentHeight(_ h: CGFloat) {
        guard let p = panel, h > 10 else { return }
        let cur = p.frame
        guard abs(cur.height - h) > 0.5 else { return }

        // 锚定左上角，避免高度变化时卡片上下跳动
        let top = cur.origin.y + cur.height
        var f = cur
        f.size.height = h
        f.origin.y = top - h
        p.setFrame(f, display: true, animate: false)
    }

    /// 按内容重新适配窗口尺寸（显示/隐藏指数时高度会变）。
    /// 锚定左上角，避免高度变化时卡片向下“流动”。
    func fitToContent() {
        guard let p = panel, let hv = hosting else { return }
        hv.layoutSubtreeIfNeeded()
        let fit = hv.fittingSize
        let size = NSSize(
            width: max(fit.width, 236),
            height: max(fit.height, 150)
        )
        let cur = p.frame
        guard abs(cur.height - size.height) > 0.5 || abs(cur.width - size.width) > 0.5 else { return }

        let top = cur.origin.y + cur.height
        hv.frame = NSRect(origin: .zero, size: size)
        p.setContentSize(size)
        p.setFrameOrigin(NSPoint(x: cur.origin.x, y: top - size.height))
    }

    func hide() {
        saveCurrentFrame()
        panel?.orderOut(nil)
    }

    func toggle(state: AppState) {
        if isVisible { hide() } else { show(state: state) }
    }

    /// 隐藏并记住状态，下次启动不再自动弹出。
    /// 没有菜单栏图标后，必须切回 .regular 让 Dock 图标出现，
    /// 否则用户没有任何途径把卡片再叫回来。
    func hideAndRemember() {
        hide()
        UserDefaults.standard.set(true, forKey: "win_hidden")
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// 临时置顶 / 回到桌面层
    func setOnTop(_ onTop: Bool) {
        panel?.setOnTop(onTop)
        UserDefaults.standard.set(onTop, forKey: "on_top")
    }

    var isOnTop: Bool { panel?.isOnTop ?? false }

    /// 跟随窗口尺寸变化（紧凑/详细切换时用）
    func resizeToFit() {
        guard let p = panel, let hv = hosting else { return }
        hv.layoutSubtreeIfNeeded()
        let size = hv.fittingSize
        guard size.height > 10 else { return }
        var f = p.frame
        let top = f.origin.y + f.height
        f.size = size
        f.origin.y = top - size.height
        p.setFrame(f, display: true, animate: false)
    }

    // MARK: 位置记忆

    private func positionTopRight(_ p: NSPanel) {
        guard let screen = NSScreen.main else { return }
        let vf = screen.visibleFrame
        let size = p.frame.size
        let x = vf.maxX - size.width - 24
        let y = vf.maxY - size.height - 24
        p.setFrameOrigin(NSPoint(x: x, y: y))
    }

    private func savedOrigin(for size: NSSize) -> NSPoint? {
        let d = UserDefaults.standard
        guard d.object(forKey: "win_x") != nil,
              d.object(forKey: "win_y") != nil else { return nil }

        let x = d.double(forKey: "win_x")
        let y = d.double(forKey: "win_y")
        let r = NSRect(x: x, y: y, width: size.width, height: size.height)

        // 只要窗口有可见部分就算有效，不要求整块都在屏幕内，
        // 否则尺寸变化或靠近边缘时会被误判、回退到右上角
        for s in NSScreen.screens {
            let overlap = s.visibleFrame.intersection(r)
            if overlap.width > 40 && overlap.height > 40 {
                return NSPoint(x: x, y: y)
            }
        }
        Log.w("savedOrigin: (\(x),\(y)) 不在任何屏幕内，丢弃")
        return nil
    }

    private func saveCurrentFrame() {
        panel?.saveOriginNow()
    }

    // didMove 观察者也直接调用最准确的方式
    private func observeMove(_ p: NSPanel) {
        visibilityObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.didMoveNotification,
            object: p, queue: .main
        ) { _ in
            // 仅用于外部移动（如系统重排屏幕）时兜底
        }
    }
}
