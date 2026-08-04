import AppKit

/// Builds the menu-bar gains text.
struct GainsTitleBuilder {
    /// How many watchlist stocks to show in the menu bar (user chose top 3).
    var maxStocks = 3

    /// The plain, uncolored title (e.g. "上 3822.28 +0.33%"). Used with the
    /// default color scheme: a plain `button.title` dims to the same native
    /// gray as other apps' status text on inactive displays.
    func plainTitle(quotes: [String: Quote], codes: [String], displayStyle: DisplayStyle) -> String {
        var parts: [String] = []
        for code in codes.prefix(maxStocks) {
            guard let quote = quotes[code], let pct = quote.percent else { continue }
            var segments: [String] = []
            switch displayStyle {
            case .full:
                segments.append(quote.name)
            case .concise, .subtle:
                segments.append(String(quote.name.prefix(1)))
            }
            if displayStyle != .subtle, let price = quote.price {
                segments.append(String(format: "%.2f", price))
            }
            segments.append(String(format: "%+.2f%%", pct))
            parts.append(segments.joined(separator: " "))
        }
        if codes.count > maxStocks && !parts.isEmpty {
            parts.append("…")
        }
        return parts.joined(separator: "  ")
    }

    /// The attributed title used when a red/green color scheme is selected:
    /// the name stays native (dims to gray), while the price/percent keep
    /// their up/down color (dimming to a translucent tint on inactive displays).
    func attributedTitle(quotes: [String: Quote], codes: [String], colorScheme: ColorScheme, displayStyle: DisplayStyle) -> NSAttributedString {
        let font = NSFont.menuBarFont(ofSize: 0)
        let nativeAttrs: [NSAttributedString.Key: Any] = [.font: font]
        let result = NSMutableAttributedString()
        var appended = 0
        for code in codes.prefix(maxStocks) {
            guard let quote = quotes[code], let pct = quote.percent else { continue }
            let numberAttrs: [NSAttributedString.Key: Any] = colorScheme.color(forPercent: pct)
                .map { [.font: font, .foregroundColor: $0] } ?? nativeAttrs
            var segments: [(String, [NSAttributedString.Key: Any])] = []
            switch displayStyle {
            case .full:
                segments.append((quote.name, nativeAttrs))
            case .concise, .subtle:
                segments.append((String(quote.name.prefix(1)), nativeAttrs))
            }
            if displayStyle != .subtle, let price = quote.price {
                segments.append((" \(String(format: "%.2f", price))", numberAttrs))
            }
            let pctPrefix = segments.isEmpty ? "" : " "
            segments.append((pctPrefix + String(format: "%+.2f%%", pct), numberAttrs))

            if appended > 0 {
                result.append(NSAttributedString(string: "  ", attributes: nativeAttrs))
            }
            for (text, attrs) in segments {
                result.append(NSAttributedString(string: text, attributes: attrs))
            }
            appended += 1
        }
        if codes.count > maxStocks && appended > 0 {
            result.append(NSAttributedString(string: " …", attributes: nativeAttrs))
        }
        return result
    }
}
