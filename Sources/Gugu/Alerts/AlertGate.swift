import Foundation

/// Pure decision for one-shot price alerts. The lifecycle is simple: alert on
/// a fresh crossing, then the caller disables the alert (notify once, turn it
/// off). The only state needed is whether the stock was past its threshold on
/// the previous tick.
///
/// A `nil` previous state marks the first observation this session — it never
/// fires, so launching the app (or setting a threshold) while a stock is
/// already past its threshold doesn't spam a notification when the user is
/// looking at the app.
enum AlertGate {
    /// Whether a quote is past an alert trigger:
    /// - `.percent(value, direction)`: rise alert when `percent >= value`, drop
    ///   alert when `percent <= value`. `value` is signed (+8 = 涨至+8%, -8 =
    ///   跌至-8%); a `value` of 0 fires at the zero crossing, with `direction`
    ///   deciding which way.
    /// - `.limitUp` / `.limitDown`: the price has reached the exchange's exact
    ///   daily-limit price (nil for HK/US, which have no daily limit).
    static func isInZone(percent: Double?, price: Double?,
                         limitUp: Double?, limitDown: Double?,
                         trigger: AlertTrigger) -> Bool {
        switch trigger {
        case .percent(let value, let direction):
            guard let percent else { return false }
            return direction == .rise ? percent >= value : percent <= value
        case .limitUp:
            guard let price, let limitUp, limitUp > 0 else { return false }
            return price >= limitUp
        case .limitDown:
            guard let price, let limitDown, limitDown > 0 else { return false }
            return price <= limitDown
        }
    }

    static func shouldFire(previousInZone: Bool?, currentInZone: Bool) -> Bool {
        guard let previous = previousInZone else { return false }
        return currentInZone && !previous
    }
}
