import Foundation
import SwiftUI

@MainActor
final class AppState: ObservableObject {
    /// 主标（黄金）
    @Published var quote = Quote()
    /// A股指数，顺序同 DataSource.allIndices
    @Published var indices: [Quote] = []

    @Published var lastError: String?
    @Published var lastSuccess: Date?
    @Published var isStale = false
    @Published var source: DataSource

    /// 是否显示 A 股指数区块
    @Published var showIndices: Bool {
        didSet {
            UserDefaults.standard.set(showIndices, forKey: "show_indices")
            refresh()
        }
    }

    /// 刷新间隔（秒）
    @Published var interval: Double {
        didSet {
            UserDefaults.standard.set(interval, forKey: "interval")
            restartTimer()
        }
    }

    private var timer: Task<Void, Never>?
    /// 主标时间戳（判断黄金是否在跳动）
    private var lastPrimaryTime: String = ""
    private var lastTickAt: Date?
    private var wakeObserver: NSObjectProtocol?
    /// 防止慢请求堆积
    private var isFetching = false

    init() {
        let d = UserDefaults.standard
        let saved = d.double(forKey: "interval")
        self.interval = saved > 0 ? saved : 2.0
        let src = d.string(forKey: "source") ?? "london"
        self.source = src == "comex" ? .comex : .london
        // 默认显示指数
        if d.object(forKey: "show_indices") == nil {
            self.showIndices = true
            d.set(true, forKey: "show_indices")
        } else {
            self.showIndices = d.bool(forKey: "show_indices")
        }

        loadCache()
        start()

        // 合盖唤醒后立即刷新并重启定时器（睡眠会让定时器停摆）
        wakeObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.isStale = true
                self.restartTimer()
                self.refresh()
            }
        }
    }

    func setSource(_ s: DataSource) {
        guard s.sinaSymbol != source.sinaSymbol else { return }
        source = s
        UserDefaults.standard.set(s.sinaSymbol == "hf_GC" ? "comex" : "london", forKey: "source")
        lastPrimaryTime = ""
        refresh()
    }

    func toggleIndices() {
        showIndices.toggle()
    }

    func start() {
        restartTimer()
        refresh()
    }

    private func restartTimer() {
        timer?.cancel()
        let ns = UInt64(max(interval, 1.0) * 1_000_000_000)
        timer = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: ns)
                guard let self, !Task.isCancelled else { return }
                self.refresh()
            }
        }
    }

    func refresh() {
        guard !isFetching else { return }
        isFetching = true

        Task { [weak self] in
            guard let self else { return }
            let result = await QuoteService.shared.fetchBatch(
                primary: self.source, showIndices: self.showIndices
            )
            self.apply(result)
            self.isFetching = false
        }
    }

    private func apply(_ result: Result<QuoteSet, FetchError>) {
        switch result {
        case .success(let set):
            var q = set.primary
            if q.name.isEmpty { q.name = source.title }

            // 只有时间戳变化，才说明行情真的在推送新数据
            if q.time != lastPrimaryTime && !q.time.isEmpty {
                lastPrimaryTime = q.time
                lastTickAt = Date()
                isStale = false
            } else if let tick = lastTickAt, Date().timeIntervalSince(tick) > 60 {
                isStale = true
            } else if lastTickAt == nil {
                isStale = true
            }

            quote = q
            // 指数缺失时保留上一次的有效数据，避免列表闪烁
            let before = indices.count
            if !set.indices.isEmpty {
                indices = set.indices
            }

            lastError = nil
            lastSuccess = Date()
            saveCache(q, set.indices)

            // 指数条数变化（如显示/隐藏开关）后，窗口需要重新贴合内容
            if before != indices.count {
                WindowController.shared.fitToContent()
            }
        case .failure:
            if lastSuccess == nil {
                lastError = "无法连接行情源"
            }
            if let last = lastSuccess, Date().timeIntervalSince(last) > 30 {
                isStale = true
            }
        }
    }

    // MARK: 本地缓存，重启后立刻有数

    private func saveCache(_ q: Quote, _ idx: [Quote]) {
        let d = UserDefaults.standard
        d.set(q.price, forKey: "c_price")
        d.set(q.prevClose, forKey: "c_prev")
        d.set(q.open, forKey: "c_open")
        d.set(q.high, forKey: "c_high")
        d.set(q.low, forKey: "c_low")
        d.set(q.name, forKey: "c_name")
        d.set(q.time, forKey: "c_time")

        // 指数缓存：拍平成 [现价, 昨收, 高, 低, 名, 时间] × N
        var flat: [Double] = []
        var names: [String] = []
        var times: [String] = []
        for i in idx {
            flat += [i.price, i.prevClose, i.high, i.low]
            names.append(i.name)
            times.append(i.time)
        }
        d.set(flat, forKey: "c_idx_vals")
        d.set(names, forKey: "c_idx_names")
        d.set(times, forKey: "c_idx_times")
    }

    private func loadCache() {
        let d = UserDefaults.standard
        let p = d.double(forKey: "c_price")
        if p > 0 {
            var q = Quote()
            q.price = p
            q.prevClose = d.double(forKey: "c_prev")
            q.open = d.double(forKey: "c_open")
            q.high = d.double(forKey: "c_high")
            q.low = d.double(forKey: "c_low")
            q.name = d.string(forKey: "c_name") ?? "伦敦金"
            q.time = d.string(forKey: "c_time") ?? "--:--:--"
            quote = q
            isStale = true
        }

        if let flat = d.array(forKey: "c_idx_vals") as? [Double],
           let names = d.array(forKey: "c_idx_names") as? [String],
           let times = d.array(forKey: "c_idx_times") as? [String] {
            var list: [Quote] = []
            for (i, n) in names.enumerated() {
                let base = i * 4
                guard base + 3 < flat.count else { break }
                var q = Quote()
                q.price = flat[base]
                q.prevClose = flat[base + 1]
                q.high = flat[base + 2]
                q.low = flat[base + 3]
                q.name = n
                q.time = i < times.count ? times[i] : "--:--:--"
                if q.price > 0 { list.append(q) }
            }
            if !list.isEmpty { indices = list }
        }
    }
}
