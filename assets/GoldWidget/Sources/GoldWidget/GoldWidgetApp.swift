import SwiftUI
import AppKit

@main
struct GoldWidgetApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate

    var body: some Scene {
        // 无菜单栏项、无主窗口；悬浮窗由 AppDelegate 直接管理
        Settings { EmptyView() }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var state: AppState!

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 后台常驻，默认不出现在 Dock 里
        NSApp.setActivationPolicy(.accessory)

        state = AppState()

        // 启动即显示悬浮窗（记住上次是否关闭）
        let hidden = UserDefaults.standard.bool(forKey: "win_hidden")
        if !hidden {
            WindowController.shared.show(state: state)
        }
        syncDockVisibility()
    }

    /// 悬浮窗可见时藏起 Dock 图标；不可见时显示，作为重新打开的入口。
    /// 没有菜单栏图标后，这是唯一的召回路径，必须可靠。
    func syncDockVisibility() {
        let visible = WindowController.shared.isVisible
        NSApp.setActivationPolicy(visible ? .accessory : .regular)
        UserDefaults.standard.set(!visible, forKey: "win_hidden")
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !WindowController.shared.isVisible {
            WindowController.shared.show(state: state)
            syncDockVisibility()
        }
        return true
    }
}
