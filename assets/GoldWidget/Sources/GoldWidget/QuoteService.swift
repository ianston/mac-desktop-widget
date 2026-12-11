import Foundation

// MARK: - 行情抓取

actor QuoteService {
    static let shared = QuoteService()

    private let session: URLSession

    init() {
        let cfg = URLSessionConfiguration.ephemeral
        cfg.timeoutIntervalForRequest = 8
        cfg.requestCachePolicy = .reloadIgnoringLocalCacheData
        cfg.httpAdditionalHeaders = [
            "Referer": "https://finance.sina.com.cn",
            "User-Agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36"
        ]
        session = URLSession(configuration: cfg)
    }

    /// 一次请求批量拉取：主标 + 若干指数。
    /// 新浪支持逗号分隔多标的，返回多条 hq_str_xxx="..."
    func fetchBatch(primary: DataSource, showIndices: Bool) async -> Result<QuoteSet, FetchError> {
        let sources: [DataSource] = showIndices
            ? [primary] + DataSource.allIndices
            : [primary]
        let symbols = sources.map(\.sinaSymbol)

        guard let url = URL(string: "https://hq.sinajs.cn/list=" + symbols.joined(separator: ",")) else {
            return .failure(.badURL)
        }

        do {
            let (data, _) = try await session.data(from: url)
            let text = decodeGBK(data) ?? String(decoding: data, as: UTF8.self)
            var set = parseBatch(text, sources: sources)

            guard set.primary.price > 0 else {
                // 主标都没拿到 → 尝试 gold-api 兜底
                if let q = try? await fetchGoldAPI() {
                    set.primary = q
                    return .success(set)
                }
                return .failure(.parse)
            }
            return .success(set)
        } catch {
            if let q = try? await fetchGoldAPI() {
                var s = QuoteSet()
                s.primary = q
                return .success(s)
            }
            return .failure(.network)
        }
    }

    // MARK: 解析

    private func parseBatch(_ text: String, sources: [DataSource]) -> QuoteSet {
        var set = QuoteSet()

        // 按 hq_str_KEY="..." 逐条切分
        for src in sources {
            guard let body = extractBody(text, key: src.sinaSymbol) else { continue }
            let fields = body.components(separatedBy: ",")

            let q: Quote?
            switch src.format {
            case .globalFutures:
                q = parseGlobalFutures(fields, name: SymbolMeta.name(src.sinaSymbol))
            case .aShareIndex:
                q = parseAShareIndex(fields, name: SymbolMeta.name(src.sinaSymbol))
            }

            guard let quote = q, quote.price > 0 else { continue }

            if src.isPrimary {
                set.primary = quote
            } else {
                set.indices.append(quote)
            }
            set.times[src.sinaSymbol] = quote.time
        }

        return set
    }

    /// 从 "var hq_str_sh000001=\"...\"" 中取出引号内容
    private func extractBody(_ text: String, key: String) -> String? {
        let marker = "hq_str_\(key)=\""
        guard let start = text.range(of: marker) else { return nil }
        let rest = text[start.upperBound...]
        guard let end = rest.firstIndex(of: "\"") else { return nil }
        let body = String(rest[rest.startIndex..<end])
        return body.isEmpty ? nil : body
    }

    /// 外盘期货：0现价 1昨收 4最高 5最低 6时间 8今开 12日期 13名称
    private func parseGlobalFutures(_ f: [String], name: String) -> Quote? {
        guard f.count >= 14 else { return nil }
        func num(_ i: Int) -> Double { Double(f[i]) ?? 0 }

        var q = Quote()
        q.price = num(0)
        q.prevClose = num(1)
        q.high = num(4)
        q.low = num(5)
        q.time = f[6]
        if num(8) > 0 { q.open = num(8) }
        q.date = f[12]
        q.name = f[13].isEmpty ? name : f[13]

        if q.prevClose <= 0, q.open > 0 { q.prevClose = q.open }
        return q.price > 0 ? q : nil
    }

    /// A股指数：0名称 1今开 2昨收 3现价 4最高 5最低 30日期 31时间
    /// 注意字段总数会变化（33/34），不能用固定长度校验
    private func parseAShareIndex(_ f: [String], name: String) -> Quote? {
        guard f.count >= 32 else { return nil }
        func num(_ i: Int) -> Double { Double(f[i]) ?? 0 }

        var q = Quote()
        q.open = num(1)
        q.prevClose = num(2)
        q.price = num(3)
        q.high = num(4)
        q.low = num(5)
        q.date = f[30]
        q.time = f[31]
        q.name = f[0].isEmpty ? name : f[0]

        guard q.price > 0 else { return nil }
        if q.prevClose <= 0, q.open > 0 { q.prevClose = q.open }
        return q
    }

    private func decodeGBK(_ data: Data) -> String? {
        let gbk = CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)
        )
        return String(data: data, encoding: String.Encoding(rawValue: gbk))
    }

    // MARK: gold-api 兜底（仅黄金现价）

    private func fetchGoldAPI() async throws -> Quote {
        guard let url = URL(string: "https://api.gold-api.com/price/XAU") else {
            throw FetchError.badURL
        }
        let (data, _) = try await session.data(from: url)
        struct R: Decodable { let price: Double; let updatedAt: String }
        let r = try JSONDecoder().decode(R.self, from: data)

        var q = Quote()
        q.price = r.price
        q.prevClose = r.price
        q.name = "伦敦金"

        let iso = ISO8601DateFormatter()
        if let d = iso.date(from: r.updatedAt) {
            let out = DateFormatter()
            out.dateFormat = "HH:mm:ss"
            out.timeZone = TimeZone(identifier: "Asia/Shanghai")
            q.time = out.string(from: d)
        }
        return q
    }
}

enum FetchError: Error {
    case badURL, parse, network
}
