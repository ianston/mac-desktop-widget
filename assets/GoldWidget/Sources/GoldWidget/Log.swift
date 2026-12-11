import Foundation

// 轻量文件日志，便于排查窗口位置/刷新时序问题
enum Log {
    private static let path = "/tmp/goldwidget.log"
    private static let queue = DispatchQueue(label: "gw.log")

    static func w(_ msg: String) {
        let ts = Self.fmt.string(from: Date())
        let line = "[\(ts)] \(msg)\n"
        queue.async {
            if let h = FileHandle(forWritingAtPath: path) {
                h.seekToEndOfFile()
                h.write(Data(line.utf8))
                try? h.close()
            } else {
                try? line.write(toFile: path, atomically: true, encoding: .utf8)
            }
        }
    }

    private static let fmt: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss.SSS"
        return f
    }()

    static func reset() {
        try? "".write(toFile: path, atomically: true, encoding: .utf8)
    }
}
