import Foundation

/// Which way an alert fires: on a rise to the threshold, or a drop to it.
enum AlertDirection: String, Equatable {
    case rise = "rise"   // 涨至/涨超：percent >= value
    case drop = "drop"   // 跌至/跌破：percent <= value
}

/// What triggers an alert for a stock: a signed percent threshold (a 涨跌幅
/// level, e.g. +8 = 涨至+8%, -8 = 跌至-8%) crossed in an explicit direction,
/// or an exact A-share daily limit. The limit cases use the exchange's own
/// limit price, so the percent-rounding quirk (a limit can land at
/// 9.87%–10.05%) never matters.
enum AlertTrigger: Equatable {
    /// `value` is a signed threshold on the percent axis: the sign is the
    /// 涨跌幅 itself, not the direction. `direction` decides which way the
    /// crossing fires (rise: percent >= value, drop: percent <= value), so
    /// "涨至 -2%" (percent >= -2) and "跌至 -2%" (percent <= -2) are distinct.
    case percent(value: Double, direction: AlertDirection)
    case limitUp
    case limitDown

    /// Signed display of a threshold: "+8%"/"-8%"; 0 stays "0%".
    static func signedPercent(_ value: Double) -> String {
        value == 0 ? "0%" : String(format: "%+g", value) + "%"
    }

    /// String form persisted in UserDefaults: "rise:+8"/"drop:-8"/"limitUp"/
    /// "limitDown". The explicit sign on the value distinguishes the signed
    /// threshold from the legacy unsigned form ("rise:8"/"drop:8", magnitude +
    /// direction).
    var persistenceValue: String {
        switch self {
        case .percent(let value, let direction):
            return "\(direction.rawValue):\(String(format: "%+g", value))"
        case .limitUp: return "limitUp"
        case .limitDown: return "limitDown"
        }
    }

    init?(persistenceValue: String) {
        switch persistenceValue {
        case "limitUp": self = .limitUp
        case "limitDown": self = .limitDown
        default:
            let parts = persistenceValue.split(separator: ":")
            if parts.count == 2,
               let direction = AlertDirection(rawValue: String(parts[0])),
               let value = Double(parts[1]) {
                if parts[1].hasPrefix("+") || parts[1].hasPrefix("-") {
                    // New form: value is already the signed threshold.
                    self = .percent(value: value, direction: direction)
                } else if direction == .drop {
                    // Legacy "drop:8": 8 was a magnitude meaning percent <= -8.
                    self = .percent(value: -value, direction: .drop)
                } else {
                    // Legacy "rise:8": 8 was a magnitude meaning percent >= 8.
                    self = .percent(value: value, direction: .rise)
                }
            } else if let signed = Double(persistenceValue) {
                // Legacy signed form ("5"/"-5"): positive = rise, negative = drop.
                self = .percent(value: signed, direction: signed > 0 ? .rise : .drop)
            } else {
                return nil
            }
        }
    }
}
