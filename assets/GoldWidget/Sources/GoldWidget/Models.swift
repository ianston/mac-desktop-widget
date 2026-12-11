import Foundation
import SwiftUI

// MARK: - 行情数据

struct Quote {
    var price: Double = 0
    var prevClose: Double = 0
    var open: Double = 0
    var high: Double = 0
    var low: Double = 0
    var time: String = "--:--:--"
    var date: String = ""
    var name: String = ""

    var change: Double {
        guard prevClose > 0 else { return 0 }
        return price - prevClose
    }

    var changePct: Double {
        guard prevClose > 0 else { return 0 }
        return (price / prevClose - 1) * 100
    }

    var isUp: Bool { change > 0.0000001 }
    var isDown: Bool { change < -0.0000001 }
}

// MARK: - 组合行情

/// 一次抓取得到的全部数据
struct QuoteSet {
    var primary = Quote()
    /// A股指数，按 DataSource.allIndices 顺序
    var indices: [Quote] = []
    /// 各标的的最后更新时间（用于判断是否在跳动）
    var times: [String: String] = [:]
}

// MARK: - 数字格式化

private let groupingFormatter: NumberFormatter = {
    let f = NumberFormatter()
    f.numberStyle = .decimal
    f.usesGroupingSeparator = true
    f.groupingSeparator = ","
    f.maximumFractionDigits = 2
    f.minimumFractionDigits = 0
    return f
}()

func fmt(_ value: Double, _ digits: Int = 2) -> String {
    if !value.isFinite { return "--" }
    let n = NSNumber(value: value)
    let saved = groupingFormatter.maximumFractionDigits
    let savedMin = groupingFormatter.minimumFractionDigits
    groupingFormatter.maximumFractionDigits = digits
    groupingFormatter.minimumFractionDigits = digits
    let s = groupingFormatter.string(from: n) ?? String(format: "%.\(digits)f", value)
    groupingFormatter.maximumFractionDigits = saved
    groupingFormatter.minimumFractionDigits = savedMin
    return s
}

func fmtSigned(_ value: Double, _ digits: Int = 2) -> String {
    let sign = value > 0 ? "+" : ""
    return sign + fmt(value, digits)
}

// MARK: - 主题色（遵循国内习惯：涨红跌绿）

enum Theme {
    static let up = Color(red: 1.00, green: 0.30, blue: 0.26)
    static let down = Color(red: 0.18, green: 0.84, blue: 0.44)
    static let flat = Color(white: 0.62)

    static func color(for q: Quote?) -> Color {
        guard let q else { return flat }
        if q.isUp { return up }
        if q.isDown { return down }
        return flat
    }
}

// MARK: - 数据源配置

/// 字段格式：新浪对不同品种返回的字段顺序不一样，必须分开解析
enum QuoteFormat {
    /// 外盘期货：0现价 1昨收 4最高 5最低 6时间 8今开 12日期 13名称
    case globalFutures
    /// A股指数：0名称 1今开 2昨收 3现价 4最高 5最低 30日期 31时间
    case aShareIndex
}

struct DataSource {
    /// 新浪标的代码
    let sinaSymbol: String
    /// 显示名
    let title: String
    /// 副标题/单位
    let unit: String
    let format: QuoteFormat
    /// 是否为窗口主显示的大标
    let isPrimary: Bool

    // 主标：黄金
    static let london = DataSource(
        sinaSymbol: "hf_XAU", title: "伦敦金", unit: "XAU/USD",
        format: .globalFutures, isPrimary: true
    )
    static let comex = DataSource(
        sinaSymbol: "hf_GC", title: "纽约黄金", unit: "COMEX",
        format: .globalFutures, isPrimary: true
    )

    // A股指数
    static let shIndex = DataSource(
        sinaSymbol: "sh000001", title: "上证指数", unit: "",
        format: .aShareIndex, isPrimary: false
    )
    static let szIndex = DataSource(
        sinaSymbol: "sz399001", title: "深证成指", unit: "",
        format: .aShareIndex, isPrimary: false
    )
    static let chiNext = DataSource(
        sinaSymbol: "sz399006", title: "创业板指", unit: "",
        format: .aShareIndex, isPrimary: false
    )
    static let star50 = DataSource(
        sinaSymbol: "sh000688", title: "科创50", unit: "",
        format: .aShareIndex, isPrimary: false
    )

    /// 全部指数（顺序即显示顺序）
    static let allIndices: [DataSource] = [.shIndex, .szIndex, .chiNext, .star50]

    /// 某个主标对应的完整请求列表
    static func symbols(primary: DataSource, showIndices: Bool) -> [String] {
        var list = [primary.sinaSymbol]
        if showIndices {
            list += allIndices.map(\.sinaSymbol)
        }
        return list
    }
}

// MARK: - 名称映射（避免依赖接口返回的名称字段）

enum SymbolMeta {
    static let names: [String: String] = [
        "hf_XAU": "伦敦金",
        "hf_GC": "纽约黄金",
        "sh000001": "上证指数",
        "sz399001": "深证成指",
        "sz399006": "创业板指",
        "sh000688": "科创50"
    ]

    static func name(_ symbol: String) -> String {
        names[symbol] ?? symbol
    }
}

