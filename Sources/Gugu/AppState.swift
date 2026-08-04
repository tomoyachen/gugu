import Foundation
import ServiceManagement

/// Single source of truth: owns the stores, the API client, the quotes cache,
/// and the refresh timer. UI controllers observe it via small closures.
final class AppState {
    let watchlist = WatchlistStore()
    let settings = SettingsStore()
    let api = StockAPIClient()

    /// Keyed by prefixed code, e.g. "sh600519".
    private(set) var quotes: [String: Quote] = [:]

    private var timer: Timer?
    private var isFetching = false

    private var quotesObservers: [() -> Void] = []
    private var watchlistObservers: [() -> Void] = []
    private var settingsObservers: [() -> Void] = []

    func start() {
        watchlist.onChange = { [weak self] in self?.notifyWatchlist() }
        settings.onChange = { [weak self] in self?.notifySettings() }
        startTimer()
        refreshNow()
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
            } catch {
                // Keep stale quotes on network failure.
            }
            self.isFetching = false
            self.notifyQuotes()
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
        watchlist.remove(code)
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

    private func notifyQuotes() { quotesObservers.forEach { $0() } }
    private func notifyWatchlist() { watchlistObservers.forEach { $0() } }
    private func notifySettings() { settingsObservers.forEach { $0() } }
}
