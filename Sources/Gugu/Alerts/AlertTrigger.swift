import Foundation

/// What triggers an alert for a stock: a signed percent move (positive = rise,
/// negative = drop) or an exact A-share daily limit. The limit cases use the
/// exchange's own limit price, so the percent-rounding quirk (a limit can land
/// at 9.87%–10.05%) never matters.
enum AlertTrigger: Equatable {
    case percent(Double)
    case limitUp
    case limitDown

    /// String form persisted in UserDefaults: "5"/"-5"/"limitUp"/"limitDown".
    var persistenceValue: String {
        switch self {
        case .percent(let p): return String(p)
        case .limitUp: return "limitUp"
        case .limitDown: return "limitDown"
        }
    }

    init?(persistenceValue: String) {
        switch persistenceValue {
        case "limitUp": self = .limitUp
        case "limitDown": self = .limitDown
        default:
            guard let p = Double(persistenceValue) else { return nil }
            self = .percent(p)
        }
    }
}
