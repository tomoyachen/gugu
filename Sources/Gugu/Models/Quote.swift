import Foundation

/// A parsed quote. Numeric fields are optional — Tencent emits "--" for
/// untraded/suspended fields, which fails to parse as a Double.
struct Quote {
    let code: String
    let name: String
    let price: Double?
    let prevClose: Double?
    let percent: Double?
    let change: Double?
    let high: Double?
    let low: Double?
    let time: String?
}
