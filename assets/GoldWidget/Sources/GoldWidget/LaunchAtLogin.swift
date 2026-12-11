import Foundation
import ServiceManagement

// MARK: - 开机自启
// 优先用 Apple 官方 SMAppService（macOS 13+），失败则退回 LaunchAgent。
// 注意：SMAppService.mainApp 要求 app 已移动到 /Applications 或 ~/Applications。

enum LaunchAtLogin {

    static var isEnabled: Bool {
        if #available(macOS 13.0, *) {
            if SMAppService.mainApp.status == .enabled { return true }
        }
        return FileManager.default.fileExists(atPath: plistPath)
    }

    @discardableResult
    static func enable() -> String? {
        if #available(macOS 13.0, *) {
            do {
                try SMAppService.mainApp.register()
                if SMAppService.mainApp.status == .enabled { return nil }
            } catch {
                // 落到 LaunchAgent 兜底
            }
        }
        return enableViaLaunchAgent() ? nil : "开启失败：请把 App 拖到「应用程序」文件夹后重试"
    }

    static func disable() {
        if #available(macOS 13.0, *) {
            try? SMAppService.mainApp.unregister()
        }
        try? FileManager.default.removeItem(atPath: plistPath)
    }

    // MARK: LaunchAgent 兜底

    private static var plistPath: String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return "\(home)/Library/LaunchAgents/local.goldwidget.app.plist"
    }

    private static func enableViaLaunchAgent() -> Bool {
        let exec = Bundle.main.executablePath ?? ""
        guard !exec.isEmpty else { return false }

        let plist: [String: Any] = [
            "Label": "local.goldwidget.app",
            "ProgramArguments": [exec],
            "RunAtLoad": true,
            "KeepAlive": false,
            "ProcessType": "Interactive"
        ]

        do {
            let data = try PropertyListSerialization.data(
                fromPropertyList: plist, format: .xml, options: 0
            )
            let dir = (plistPath as NSString).deletingLastPathComponent
            try FileManager.default.createDirectory(
                atPath: dir, withIntermediateDirectories: true
            )
            try data.write(to: URL(fileURLWithPath: plistPath))
            return true
        } catch {
            return false
        }
    }
}
