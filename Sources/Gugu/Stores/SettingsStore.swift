import AppKit

enum DisplayStyle: String {
    case full = "full"         // 默认：显示完整股票名
    case concise = "concise"   // 简洁：首字 + 价格 + 涨幅
    case subtle = "subtle"     // 隐蔽：只显示涨跌幅
}

enum ColorScheme: String {
    case `default` = "default" // 默认：中性色，不随涨跌
    case redUp = "redUp"       // 红涨绿跌
    case greenUp = "greenUp"   // 绿涨红跌

    /// The up/down color for a percent, or `nil` for the native monochrome
    /// look. Explicit colors keep their hue when the system dims the item on
    /// inactive displays; `nil` lets the system dim it to the same gray as
    /// other apps' status text.
    func color(forPercent pct: Double?) -> NSColor? {
        switch self {
        case .default:
            return nil
        case .redUp, .greenUp:
            guard let pct else { return nil }
            if pct > 0 { return self == .redUp ? .systemRed : .systemGreen }
            if pct < 0 { return self == .redUp ? .systemGreen : .systemRed }
            return nil
        }
    }

    /// The scheme's up/down color for an alert's direction: `rise` true → up
    /// color, false → down color. `nil` in the `.default` scheme (native
    /// monochrome), mirroring `color(forPercent:)`.
    func alertColor(rise: Bool) -> NSColor? {
        color(forPercent: rise ? 1 : -1)
    }
}

final class SettingsStore {
    var onChange: (() -> Void)?

    private let defaults: UserDefaults

    private(set) var refreshInterval: TimeInterval
    private(set) var colorScheme: ColorScheme
    private(set) var displayStyle: DisplayStyle
    private(set) var launchAtStartup: Bool
    private(set) var gainsModeOn: Bool

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        self.refreshInterval = (defaults.object(forKey: "refreshInterval") as? TimeInterval) ?? 1.0
        self.colorScheme = ColorScheme(rawValue: defaults.string(forKey: "colorScheme") ?? "") ?? .default
        self.displayStyle = DisplayStyle(rawValue: defaults.string(forKey: "displayStyle") ?? "") ?? .concise
        self.launchAtStartup = defaults.bool(forKey: "launchAtStartup")
        self.gainsModeOn = defaults.bool(forKey: "gainsMode")
    }

    func setRefreshInterval(_ value: TimeInterval) {
        refreshInterval = value
        defaults.set(value, forKey: "refreshInterval")
        onChange?()
    }

    func setColorScheme(_ value: ColorScheme) {
        colorScheme = value
        defaults.set(value.rawValue, forKey: "colorScheme")
        onChange?()
    }

    func setDisplayStyle(_ value: DisplayStyle) {
        displayStyle = value
        defaults.set(value.rawValue, forKey: "displayStyle")
        onChange?()
    }

    func setLaunchAtStartup(_ on: Bool) {
        launchAtStartup = on
        defaults.set(on, forKey: "launchAtStartup")
        onChange?()
    }

    func setGainsMode(_ on: Bool) {
        gainsModeOn = on
        defaults.set(on, forKey: "gainsMode")
        onChange?()
    }
}
