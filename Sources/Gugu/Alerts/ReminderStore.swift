import Foundation

/// Fixed reminders: fire at a preset time on weekdays, anchored to the A-share
/// market's home time zone.
///
/// Only the custom reminder takes user-entered time + content; these presets
/// are fixed at A-share defaults (09:30 open / 15:00 close, reverse-repo 15:00).
/// The exchange does not move when the user travels, so the fire time is pinned
/// to Beijing (`timeZone`); 收盘提醒 stays at Beijing 15:00 (16:00 JST in Japan)
/// instead of drifting to whatever 15:00 means in the current time zone.
/// `weekdays` uses the Gregorian numbering that `UNCalendarNotificationTrigger`
/// matches: 1 = Sunday … 7 = Saturday, so Mon–Fri is 2…6.
enum PresetReminder: String, CaseIterable {
    case marketOpen = "marketOpen"     // 开盘提醒
    case marketClose = "marketClose"   // 收盘提醒
    case reverseRepo = "reverseRepo"   // 国债逆回购提醒

    var title: String {
        switch self {
        case .marketOpen: return "开盘提醒"
        case .marketClose: return "收盘提醒"
        case .reverseRepo: return "国债逆回购"
        }
    }

    var hour: Int {
        switch self {
        case .marketOpen: return 9
        case .marketClose: return 15
        case .reverseRepo: return 15
        }
    }

    var minute: Int {
        switch self {
        case .marketOpen: return 30
        case .marketClose: return 0
        case .reverseRepo: return 0
        }
    }

    /// Mon–Fri (Gregorian weekday 2…6).
    var weekdays: [Int] { [2, 3, 4, 5, 6] }

    /// The A-share exchange's home zone (Beijing, UTC+8, no DST). The trigger
    /// bakes this in so the reminder tracks the market, not the user's location.
    var timeZone: TimeZone {
        TimeZone(identifier: "Asia/Shanghai") ?? .current
    }

    var body: String {
        switch self {
        case .marketOpen: return "市场已开盘"
        case .marketClose: return "市场已收盘"
        case .reverseRepo: return "记得申购国债逆回购"
        }
    }
}

/// UserDefaults-backed reminder settings, mirroring `AlertStore`'s pattern
/// (injectable defaults, `onChange` closure, persist-on-mutate).
final class ReminderStore {
    var onChange: (() -> Void)?

    private let defaults: UserDefaults

    /// Which fixed reminders are on.
    private(set) var presetEnabled: [PresetReminder: Bool]
    /// Custom reminder: hour/minute in device-local wall-clock time.
    private(set) var customHour: Int?
    private(set) var customMinute: Int?
    private(set) var customContent: String = ""
    private(set) var customEnabled: Bool

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        var enabled: [PresetReminder: Bool] = [:]
        for preset in PresetReminder.allCases {
            enabled[preset] = defaults.bool(forKey: "reminder-\(preset.rawValue)")
        }
        self.presetEnabled = enabled
        self.customHour = defaults.object(forKey: "customReminderHour") as? Int
        self.customMinute = defaults.object(forKey: "customReminderMinute") as? Int
        self.customContent = defaults.string(forKey: "customReminderContent") ?? ""
        self.customEnabled = defaults.bool(forKey: "customReminderEnabled")
    }

    func isPresetEnabled(_ preset: PresetReminder) -> Bool {
        presetEnabled[preset] == true
    }

    func setPreset(_ preset: PresetReminder, enabled: Bool) {
        presetEnabled[preset] = enabled
        defaults.set(enabled, forKey: "reminder-\(preset.rawValue)")
        onChange?()
    }

    func setCustom(hour: Int, minute: Int, content: String, enabled: Bool = true) {
        customHour = hour
        customMinute = minute
        customContent = content
        customEnabled = enabled
        defaults.set(hour, forKey: "customReminderHour")
        defaults.set(minute, forKey: "customReminderMinute")
        defaults.set(content, forKey: "customReminderContent")
        defaults.set(enabled, forKey: "customReminderEnabled")
        onChange?()
    }

    /// Keep the time/content but stop scheduling it. The dialog prefills from
    /// the stored values, so re-enabling is one click away.
    func clearCustom() {
        customEnabled = false
        defaults.set(false, forKey: "customReminderEnabled")
        onChange?()
    }

    /// Parse "H:mm"/"HH:mm" into (hour, minute), or nil if malformed or out of
    /// range. Pure local wall-clock time — no timezone is involved, which is
    /// the point: the scheduled trigger follows the device's timezone, so 10:00
    /// set in China fires at 10:00 local after flying to Japan.
    static func parseTime(_ text: String) -> (hour: Int, minute: Int)? {
        let parts = text.split(separator: ":", maxSplits: 1)
        guard parts.count == 2,
              let hour = Int(parts[0]),
              let minute = Int(parts[1]),
              (0...23).contains(hour),
              (0...59).contains(minute) else { return nil }
        return (hour, minute)
    }
}
