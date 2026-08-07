import Foundation
import UserNotifications

/// Thin wrapper around `UNUserNotificationCenter` for price alerts.
///
/// LSUIElement notes:
/// - Local notifications need no entitlements/provisioning; ad-hoc signing is
///   enough. But they DO need a real bundle identifier, so under `swift run`
///   (unbundled) every entry point is a no-op, mirroring `applyLaunchAtStartup`.
/// - The delegate is assigned weakly by the framework, so `AppState` must
///   retain this object (it does — `let notifier`).
final class AlertNotifier: NSObject, UNUserNotificationCenterDelegate {
    /// Lazy: `UNUserNotificationCenter.current()` crashes in a process with no
    /// bundle identifier (e.g. `swift run`). Every access path is guarded by a
    /// bundle check, so under an unbundled run the center is never created.
    private lazy var center = UNUserNotificationCenter.current()
    private var authState: UNAuthorizationStatus = .notDetermined

    override init() {
        super.init()
        if Bundle.main.bundleIdentifier != nil {
            center.delegate = self
        }
    }

    /// Read-only status refresh at launch — never prompts.
    func refreshAuthStatus() async {
        guard Bundle.main.bundleIdentifier != nil else { return }
        authState = await center.notificationSettings().authorizationStatus
    }

    /// Lazily prompt. Called on the first threshold set — the natural moment of
    /// user intent — never at launch. Returns the resulting status so callers
    /// can react to a denial (the OS won't re-prompt after denial).
    @discardableResult
    func ensureAuthorization() async -> UNAuthorizationStatus {
        guard Bundle.main.bundleIdentifier != nil else { return .notDetermined }
        let status = await center.notificationSettings().authorizationStatus
        switch status {
        case .notDetermined:
            let granted = (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
            authState = granted ? .authorized : .denied
        case .authorized, .provisional, .ephemeral:
            authState = status
        case .denied:
            authState = .denied
        @unknown default:
            break
        }
        return authState
    }

    /// Fresh read of the authorization status at post time. The cached
    /// `authState` can go stale when the user toggles the permission in System
    /// Settings while the app is running; re-reading avoids needing a relaunch.
    private func isAuthorizedNow() async -> Bool {
        guard Bundle.main.bundleIdentifier != nil else { return false }
        authState = await center.notificationSettings().authorizationStatus
        return authState == .authorized
    }

    func postAlert(code: String, name: String, price: Double?, percent: Double?, trigger: AlertTrigger) async {
        let content = UNMutableNotificationContent()
        content.title = name
        switch trigger {
        case .percent:
            // The movement verb follows the sign of the live percent (跌/涨).
            let movement = (percent ?? 0) < 0 ? "跌" : "涨"
            content.body = "现价 \(Self.price(price))，\(movement)幅 \(Self.percent(percent ?? 0))%。"
        case .limitUp:
            content.body = "现价 \(Self.price(price))，涨停。"
        case .limitDown:
            content.body = "现价 \(Self.price(price))，跌停。"
        }
        content.sound = .default

        // Unbundled runs (`swift run`) have no bundle identifier, so macOS
        // notifications are unavailable. Print the alert instead so the trigger
        // is still observable in the terminal during development.
        guard Bundle.main.bundleIdentifier != nil else {
            print("Gugu [dev] 提醒触发 \(code) \(name): \(content.body)")
            return
        }
        guard await isAuthorizedNow() else {
            print("Gugu: 提醒被跳过（通知权限未开启）\(code) \(name)")
            return
        }

        // A tiny positive interval defers delivery out of the current tick.
        let timeTrigger = UNTimeIntervalNotificationTrigger(timeInterval: 0.1, repeats: false)
        // Per-code identifier: posting with the same id replaces any pending
        // request, so duplicates can never stack in the center.
        let request = UNNotificationRequest(identifier: "alert-\(code)", content: content, trigger: timeTrigger)
        do {
            try await center.add(request)
        } catch {
            print("Gugu: notification post failed: \(error)")
        }
    }

    func removeAlert(for code: String) {
        guard Bundle.main.bundleIdentifier != nil else { return }
        let id = "alert-\(code)"
        center.removePendingNotificationRequests(withIdentifiers: [id])
        center.removeDeliveredNotifications(withIdentifiers: [id])
    }

    /// Without this, banners are dropped into Notification Center (not shown)
    /// while the app is active (e.g. the popover is open).
    func userNotificationCenter(_ center: UNUserNotificationCenter,
                                willPresent notification: UNNotification,
                                withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner, .sound])
    }

    // MARK: - Scheduled reminders

    /// Clear every scheduled reminder before re-adding, so a disabled reminder
    /// is fully gone and a changed custom reminder can't stack a second daily
    /// request. `removePendingNotificationRequests` tolerates identifiers that
    /// were never scheduled.
    func removeReminders() {
        guard Bundle.main.bundleIdentifier != nil else { return }
        var ids: [String] = []
        for id in Self.reminderIDs {
            ids.append(id)
            for weekday in 2...6 { ids.append("\(id)-wk\(weekday)") }
        }
        center.removePendingNotificationRequests(withIdentifiers: ids)
        center.removeDeliveredNotifications(withIdentifiers: ids)
    }

    /// Schedule a repeating calendar reminder.
    ///
    /// `weekdays` empty → fires every day; otherwise one repeating request per
    /// weekday (Gregorian: 2 = Mon … 6 = Fri). The `timeZone` is baked into the
    /// `DateComponents`, which pins the fire time to that zone:
    /// - Presets pass the exchange's fixed `Asia/Shanghai`, so the reminder
    ///   tracks the A-share market wherever the user is — 收盘提醒 stays at
    ///   Beijing 15:00 (= 16:00 JST) after a flight to Japan.
    /// - The custom reminder passes `.current` and is re-anchored on
    ///   `NSSystemTimeZoneDidChange`, so a 10:00 set in China fires at 10:00 in
    ///   whatever zone the device is in.
    func scheduleReminder(id: String, title: String, body: String,
                          hour: Int, minute: Int, weekdays: [Int], timeZone: TimeZone) {
        guard Bundle.main.bundleIdentifier != nil else {
            let when = String(format: "%02d:%02d (%@)", hour, minute, timeZone.abbreviation() ?? timeZone.identifier)
            print("Gugu [dev] 已排定提醒 \(title): \(when)\(weekdays.isEmpty ? "（每天）" : "（工作日）")")
            return
        }
        if weekdays.isEmpty {
            addReminder(id: id, hour: hour, minute: minute, weekday: nil, timeZone: timeZone, title: title, body: body)
        } else {
            for weekday in weekdays {
                addReminder(id: "\(id)-wk\(weekday)", hour: hour, minute: minute,
                            weekday: weekday, timeZone: timeZone, title: title, body: body)
            }
        }
    }

    private func addReminder(id: String, hour: Int, minute: Int, weekday: Int?, timeZone: TimeZone,
                             title: String, body: String) {
        var comps = DateComponents()
        comps.hour = hour
        comps.minute = minute
        comps.weekday = weekday
        comps.timeZone = timeZone
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default
        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: true)
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: trigger))
    }

    /// The canonical reminder request identifiers (`scheduleReminder` fans each
    /// weekday out to "\(id)-wk\(weekday)").
    private static let reminderIDs = ["reminder-marketOpen",
                                      "reminder-marketClose",
                                      "reminder-reverseRepo",
                                      "reminder-custom"]

    private static func percent(_ value: Double) -> String {
        abs(value).formatted(.number.precision(.fractionLength(2)))
    }

    /// Matches the price formatting used in the status-bar text; `--` when the
    /// quote carries no price (HK/US tickers can be missing one at alert time).
    private static func price(_ value: Double?) -> String {
        guard let value else { return "--" }
        return String(format: "%.2f", value)
    }
}
