import Foundation

/// UserDefaults-backed alert-trigger settings, mirroring `WatchlistStore`'s
/// pattern (injectable defaults, `onChange` closure, persist-on-mutate).
final class AlertStore {
    var onChange: (() -> Void)?

    private let defaults: UserDefaults
    /// Prefixed code ("sh600519") -> AlertTrigger.persistenceValue.
    private(set) var triggers: [String: String]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // New string-encoded storage; migrate the old Double-dict if present.
        if let stored = defaults.dictionary(forKey: "alertTriggers") as? [String: String] {
            self.triggers = stored
        } else if let legacy = defaults.dictionary(forKey: "alertThresholds") as? [String: Double] {
            self.triggers = legacy.mapValues { String($0) }
            defaults.set(self.triggers, forKey: "alertTriggers")
            defaults.removeObject(forKey: "alertThresholds")
        } else {
            self.triggers = [:]
        }
    }

    func trigger(for code: String) -> AlertTrigger? {
        triggers[code].flatMap(AlertTrigger.init(persistenceValue:))
    }

    /// `nil` clears the trigger for `code`.
    func setTrigger(_ trigger: AlertTrigger?, for code: String) {
        if let trigger {
            triggers[code] = trigger.persistenceValue
        } else {
            triggers.removeValue(forKey: code)
        }
        persist()
        onChange?()
    }

    private func persist() {
        defaults.set(triggers, forKey: "alertTriggers")
    }
}
