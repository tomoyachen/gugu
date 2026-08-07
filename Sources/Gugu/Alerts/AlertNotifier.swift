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

    func postAlert(code: String, name: String, percent: Double?, trigger: AlertTrigger) async {
        let content = UNMutableNotificationContent()
        content.title = name
        switch trigger {
        case .percent(let value, let direction):
            // The threshold is a signed 涨跌幅 (+8 = 涨至+8%, -8 = 跌至-8%);
            // direction only picks the verb.
            let movement = (percent ?? 0) < 0 ? "跌" : "涨"
            let verb: String
            let label: String
            if value == 0 {
                verb = direction == .rise ? "已涨至" : "已跌破"
                label = "0%"
            } else {
                verb = direction == .rise ? "已超" : "已跌破"
                label = AlertTrigger.signedPercent(value)
            }
            content.body = "\(movement)幅 \(Self.percent(percent ?? 0))%，\(verb) \(label) 阈值"
        case .limitUp:
            content.body = "已涨停（涨幅 \(Self.percent(percent ?? 0))%）"
        case .limitDown:
            content.body = "已跌停（跌幅 \(Self.percent(percent ?? 0))%）"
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

    private static func percent(_ value: Double) -> String {
        abs(value).formatted(.number.precision(.fractionLength(2)))
    }
}
