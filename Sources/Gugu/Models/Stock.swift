import Foundation

/// A stock search result.
struct Stock: Equatable {
    /// Prefixed quote key, e.g. "sh600519", "hk00700", "usTME".
    let code: String
    let name: String
    /// Market prefix: "sh" | "sz" | "bj" | "hk" | "us".
    let market: String

    var displayCode: String { String(code.dropFirst(2)) }
}
