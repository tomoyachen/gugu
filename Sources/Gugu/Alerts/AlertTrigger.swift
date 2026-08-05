import Foundation

/// Which way an alert fires: on a rise to the threshold, or a drop to it.
enum AlertDirection: String, Equatable {
    case rise = "rise"   // 涨至/涨超：percent >= value
    case drop = "drop"   // 跌至/跌破：percent <= -value
}

/// What triggers an alert for a stock: a percent move of `value` (a magnitude,
/// e.g. 5 = 5%) in an explicit direction, or an exact A-share daily limit. The
/// limit cases use the exchange's own limit price, so the percent-rounding
/// quirk (a limit can land at 9.87%–10.05%) never matters.
enum AlertTrigger: Equatable {
    case percent(value: Double, direction: AlertDirection)
    case limitUp
    case limitDown

    /// String form persisted in UserDefaults: "rise:5"/"drop:5"/"limitUp"/"limitDown".
    var persistenceValue: String {
        switch self {
        case .percent(let value, let direction): return "\(direction.rawValue):\(value)"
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
                self = .percent(value: value, direction: direction)
            } else if let signed = Double(persistenceValue) {
                // Legacy signed form ("5"/"-5"): positive = rise, negative = drop.
                self = .percent(value: abs(signed), direction: signed > 0 ? .rise : .drop)
            } else {
                return nil
            }
        }
    }
}
