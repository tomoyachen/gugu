import Foundation

/// Free, keyless Tencent Finance endpoints. Both responses are GBK-encoded.
final class StockAPIClient {
    private let session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    // MARK: - Public

    /// Search stocks by name or code (A-share / HK / US).
    func search(query: String) async throws -> [Stock] {
        var components = URLComponents(string: "https://smartbox.gtimg.cn/s3/")
        components?.queryItems = [
            URLQueryItem(name: "q", value: query),
            URLQueryItem(name: "t", value: "all"),
        ]
        guard let url = components?.url else { return [] }
        let (data, _) = try await session.data(from: url)
        guard let text = Self.decodeText(data) else { return [] }
        return Self.parseSearchResponse(text)
    }

    /// Batch-fetch quotes for the given prefixed codes.
    func fetchQuotes(codes: [String]) async throws -> [String: Quote] {
        guard !codes.isEmpty else { return [:] }
        let url = URL(string: "https://qt.gtimg.cn/q=" + codes.joined(separator: ","))!
        let (data, _) = try await session.data(from: url)
        guard let text = Self.decodeText(data) else { return [:] }
        return Self.parseQuoteResponse(text)
    }

    // MARK: - Parsing

    static func parseSearchResponse(_ text: String) -> [Stock] {
        let allowed = Set(["sh", "sz", "bj", "hk", "us"])
        // smartbox encodes CJK names as \uXXXX escapes rather than raw GBK.
        let decoded = unescapeUnicode(text)
        // Strip the "v_hint=" prefix and the surrounding quotes.
        let body: String
        if let first = decoded.firstIndex(of: "\""), let last = decoded.lastIndex(of: "\"") {
            body = String(decoded[decoded.index(after: first)..<last])
        } else {
            body = decoded
        }
        var results: [Stock] = []
        for entry in body.components(separatedBy: "^") {
            let fields = entry.components(separatedBy: "~")
            // [0]=market [1]=code [2]=name [3]=pinyin [4]=type.
            guard fields.count >= 5,
                  allowed.contains(fields[0]),
                  Self.isSearchableType(fields[4]) else { continue }
            let market = fields[0]
            let rawCode = fields[1]
            let name = fields[2]
            let code: String
            if market == "us" {
                // smartbox returns e.g. "tme.n" / "tcehy.ps"; the quote API wants
                // the uppercase base symbol ("usTME").
                code = "us" + rawCode.split(separator: ".").first!.uppercased()
            } else {
                code = market + rawCode
            }
            results.append(Stock(code: code, name: name, market: market))
        }
        return results
    }

    static func parseQuoteResponse(_ text: String) -> [String: Quote] {
        var quotes: [String: Quote] = [:]
        let pattern = #"v_([^=]+)="([^"]*)""#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [:] }
        let ns = text as NSString
        for match in regex.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            guard let keyRange = Range(match.range(at: 1), in: text),
                  let payloadRange = Range(match.range(at: 2), in: text) else { continue }
            let key = String(text[keyRange])
            if key.hasPrefix("pv") { continue } // e.g. v_pv_none_match
            let fields = String(text[payloadRange]).components(separatedBy: "~")
            // Field layout is identical across A-share / HK / US: name, code, price,
            // prevClose at [1..4], time [30], change [31], percent [32], high [33],
            // low [34], and (A-shares only) limit-up [47] / limit-down [48].
            guard fields.count >= 35 else { continue }
            quotes[key] = Quote(
                code: key,
                name: fields[1],
                price: Double(fields[3]),
                prevClose: Double(fields[4]),
                percent: Double(fields[32]),
                change: Double(fields[31]),
                high: Double(fields[33]),
                low: Double(fields[34]),
                time: fields[30],
                // Fields 47/48 are the daily-limit prices only in the A-share
                // layout; for HK/US those indices hold unrelated data.
                limitUp: Self.isAShare(code: key) && fields.count > 48 ? Double(fields[47]) : nil,
                limitDown: Self.isAShare(code: key) && fields.count > 48 ? Double(fields[48]) : nil
            )
        }
        return quotes
    }

    // MARK: - Helpers

    /// Whether a smartbox entry type belongs in search results: stocks ("GP*"),
    /// exchange-traded funds/ETFs ("ETF"), and indices ("ZS", e.g. 上证指数).
    private static func isSearchableType(_ type: String) -> Bool {
        type.hasPrefix("GP") || type == "ETF" || type == "ZS"
    }

    /// A-share markets have exchange-computed daily limit prices; HK/US don't,
    /// and the limit fields hold unrelated data in their quote layout.
    static func isAShare(code: String) -> Bool {
        code.hasPrefix("sh") || code.hasPrefix("sz") || code.hasPrefix("bj")
    }

    private static func decodeText(_ data: Data) -> String? {
        let gbk = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(
            CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
        return String(data: data, encoding: gbk) ?? String(data: data, encoding: .utf8)
    }

    /// Replaces `\uXXXX` escape sequences with their Unicode characters.
    static func unescapeUnicode(_ string: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: #"\\u([0-9a-fA-F]{4})"#) else { return string }
        let ns = string as NSString
        let matches = regex.matches(in: string, range: NSRange(location: 0, length: ns.length))
        guard !matches.isEmpty else { return string }
        var result = string
        // Replace in reverse order so earlier ranges stay valid as the string shrinks.
        for match in matches.reversed() {
            let hex = ns.substring(with: match.range(at: 1))
            guard let value = UInt32(hex, radix: 16), let scalar = UnicodeScalar(value) else { continue }
            result = (result as NSString).replacingCharacters(in: match.range, with: String(scalar))
        }
        return result
    }
}
