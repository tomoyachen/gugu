import AppKit
import Foundation
import ServiceManagement

/// Single source of truth: owns the stores, the API client, the quotes cache,
/// and the refresh timer. UI controllers observe it via small closures.
final class AppState {
    let watchlist = WatchlistStore()
    let settings = SettingsStore()
    let api = StockAPIClient()
    let alerts = AlertStore()
    let reminders = ReminderStore()
    let notifier = AlertNotifier()

    /// Keyed by prefixed code, e.g. "sh600519".
    private(set) var quotes: [String: Quote] = [:]

    /// Per-code "was past its threshold last tick" (in-memory only). A nil
    /// entry marks the first observation this session.
    private var alertStates: [String: Bool] = [:]

    private var timer: Timer?
    private var isFetching = false

    private var quotesObservers: [() -> Void] = []
    private var watchlistObservers: [() -> Void] = []
    private var settingsObservers: [() -> Void] = []
    private var alertsObservers: [() -> Void] = []

    func start() {
        watchlist.onChange = { [weak self] in self?.notifyWatchlist() }
        settings.onChange = { [weak self] in self?.notifySettings() }
        alerts.onChange = { [weak self] in self?.notifyAlerts() }
        reminders.onChange = { [weak self] in self?.rescheduleReminders() }
        Task { await notifier.refreshAuthStatus() }
        startTimer()
        refreshNow()
        // Rebuild the scheduled reminder requests: calendar triggers survive a
        // relaunch on their own, but re-adding is idempotent, clears anything
        // stale left by an interrupted toggle, and re-anchors the custom
        // reminder to the current time zone.
        rescheduleReminders()
        // A calendar trigger is pinned to the time zone baked into its
        // components. Presets pin Asia/Shanghai and are unaffected by travel;
        // the custom reminder is pinned to `.current`, so a timezone change (a
        // flight) must re-anchor it to the new local time.
        NotificationCenter.default.addObserver(forName: .NSSystemTimeZoneDidChange,
                                               object: nil, queue: .main) { [weak self] _ in
            self?.rescheduleReminders()
        }
        // Re-assert the login item in case the app bundle moved between launches.
        if settings.launchAtStartup {
            applyLaunchAtStartup(true)
        }
    }

    // MARK: - Refresh

    func startTimer() {
        timer?.invalidate()
        let interval = settings.refreshInterval
        let timer = Timer(timeInterval: interval, repeats: true) { [weak self] _ in
            self?.refreshNow()
        }
        RunLoop.main.add(timer, forMode: .common)
        self.timer = timer
        timer.fire()
    }

    func refreshNow() {
        guard !isFetching else { return }
        let codes = watchlist.codes
        guard !codes.isEmpty else {
            quotes = [:]
            notifyQuotes()
            return
        }
        isFetching = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            do {
                self.quotes = try await self.api.fetchQuotes(codes: codes)
                await self.evaluateAlerts()
            } catch {
                // Keep stale quotes on network failure.
            }
            self.isFetching = false
            self.notifyQuotes()
        }
    }

    /// Runs the alert state machine over the fresh quotes. Only codes with a
    /// threshold are considered; cheap (linear in watchlist size).
    ///
    /// `@MainActor` is essential: `postAlert` awaits on a background executor,
    /// and without it the continuation — and the `setTrigger(nil, ...)` →
    /// `onChange` → table `reloadData()` chain it runs — would resume on a
    /// background thread and crash AppKit with an autolayout threading violation.
    @MainActor
    private func evaluateAlerts() async {
        for code in watchlist.codes {
            guard let trigger = alerts.trigger(for: code),
                  let quote = quotes[code] else { continue }

            let inZone = AlertGate.isInZone(percent: quote.percent, price: quote.price,
                                            limitUp: quote.limitUp, limitDown: quote.limitDown,
                                            trigger: trigger)
            // `alertStates[code]` is nil on first observation (launch, or a
            // freshly-set trigger): AlertGate never fires then, because the
            // user is looking at the app — an already-past stock must not notify.
            if AlertGate.shouldFire(previousInZone: alertStates[code], currentInZone: inZone) {
                await notifier.postAlert(code: code, name: quote.name, price: quote.price, percent: quote.percent, trigger: trigger)
                // Notify once, then disable the alert for this stock.
                alerts.setTrigger(nil, for: code)
                alertStates.removeValue(forKey: code)
            } else {
                alertStates[code] = inZone
            }
        }
    }

    // MARK: - Actions

    func search(_ query: String) async -> [Stock] {
        (try? await api.search(query: query)) ?? []
    }

    func addToWatchlist(code: String) {
        watchlist.add(code)
        refreshNow()
    }

    func removeFromWatchlist(code: String) {
        alertStates.removeValue(forKey: code)
        watchlist.remove(code)
    }

    /// Sets (or, with `nil`, clears) the alert threshold for a code. The
    /// threshold itself is kept when a stock leaves the watchlist, so
    /// re-adding it restores the bell.
    func setAlertTrigger(_ trigger: AlertTrigger?, for code: String) {
        alerts.setTrigger(trigger, for: code)
        alertStates.removeValue(forKey: code) // re-arm: next eval seeds without firing
        if trigger == nil {
            notifier.removeAlert(for: code)
        } else {
            ensureNotificationAuth() // lazy prompt on first set
            Task { await evaluateAlerts() } // seed against cached quotes
        }
    }

    // MARK: - Reminders

    func setPresetReminder(_ preset: PresetReminder, enabled: Bool) {
        reminders.setPreset(preset, enabled: enabled)
        if enabled { ensureNotificationAuth() }
    }

    func setCustomReminder(hour: Int, minute: Int, content: String) {
        reminders.setCustom(hour: hour, minute: minute, content: content)
        ensureNotificationAuth()
    }

    func clearCustomReminder() {
        reminders.clearCustom()
    }

    /// Rebuild the pending reminder requests from the current settings. Called
    /// on every `ReminderStore` change, at launch, and on timezone change;
    /// `AlertNotifier` no-ops (printing for the dev pipeline) when unbundled.
    func rescheduleReminders() {
        notifier.removeReminders()
        for preset in PresetReminder.allCases where reminders.isPresetEnabled(preset) {
            notifier.scheduleReminder(id: "reminder-\(preset.rawValue)",
                                      title: preset.title,
                                      body: preset.body,
                                      hour: preset.hour,
                                      minute: preset.minute,
                                      weekdays: preset.weekdays,
                                      timeZone: preset.timeZone)
        }
        if reminders.customEnabled,
           let hour = reminders.customHour,
           let minute = reminders.customMinute {
            notifier.scheduleReminder(id: "reminder-custom",
                                      title: "自定义提醒",
                                      body: reminders.customContent,
                                      hour: hour,
                                      minute: minute,
                                      weekdays: [],
                                      timeZone: .current)
        }
    }

    private func ensureNotificationAuth() {
        Task {
            let status = await notifier.ensureAuthorization()
            if status == .denied {
                await MainActor.run { presentNotificationsDeniedAlert() }
            }
        }
    }

    /// Notification permission was denied (macOS won't re-prompt after a
    /// denial). Point the user at System Settings, otherwise the alert bell
    /// and reminders would fail silently forever.
    @MainActor
    private func presentNotificationsDeniedAlert() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "通知权限未开启"
        alert.informativeText = "涨跌幅提醒和定时提醒需要系统通知权限。请在「系统设置 → 通知 → Gugu」中开启通知，否则提醒无法送达。"
        alert.addButton(withTitle: "打开系统设置")
        alert.addButton(withTitle: "取消")
        if alert.runModal() == .alertFirstButtonReturn {
            if let url = URL(string: "x-apple.systempreferences:com.apple.Notifications-Settings.extension") {
                NSWorkspace.shared.open(url)
            }
        }
    }

    func moveWatchlistItem(code: String, toRow row: Int) {
        watchlist.move(code, to: row)
    }

    func swapWatchlistItems(code: String, withRow row: Int) {
        watchlist.swap(code, withRow: row)
    }

    func toggleGainsMode() {
        settings.setGainsMode(!settings.gainsModeOn)
    }

    func setRefreshInterval(_ interval: TimeInterval) {
        settings.setRefreshInterval(interval)
        startTimer()
    }

    func setColorScheme(_ scheme: ColorScheme) {
        settings.setColorScheme(scheme)
    }

    func setDisplayStyle(_ style: DisplayStyle) {
        settings.setDisplayStyle(style)
    }

    func setLaunchAtStartup(_ on: Bool) {
        settings.setLaunchAtStartup(on)
        applyLaunchAtStartup(on)
    }

    private func applyLaunchAtStartup(_ on: Bool) {
        // SMAppService requires a real .app bundle; when run unbundled
        // (e.g. `swift run`), skip silently.
        guard Bundle.main.bundleIdentifier != nil else { return }
        let status = SMAppService.mainApp.status
        if on {
            if status != .enabled {
                try? SMAppService.mainApp.register()
            }
        } else {
            if status == .enabled {
                try? SMAppService.mainApp.unregister()
            }
        }
    }

    // MARK: - Observers

    func addQuotesObserver(_ observer: @escaping () -> Void) { quotesObservers.append(observer) }
    func addWatchlistObserver(_ observer: @escaping () -> Void) { watchlistObservers.append(observer) }
    func addSettingsObserver(_ observer: @escaping () -> Void) { settingsObservers.append(observer) }
    func addAlertsObserver(_ observer: @escaping () -> Void) { alertsObservers.append(observer) }

    private func notifyQuotes() { quotesObservers.forEach { $0() } }
    private func notifyWatchlist() { watchlistObservers.forEach { $0() } }
    private func notifySettings() { settingsObservers.forEach { $0() } }
    private func notifyAlerts() { alertsObservers.forEach { $0() } }
}
