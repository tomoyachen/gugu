import AppKit

final class StatusBarController: NSObject, NSPopoverDelegate {
    private let appState: AppState
    private let statusItem: NSStatusItem
    private let popover = NSPopover()
    private let popoverVC: PopoverViewController

    private let iconSymbol = "chart.line.uptrend.xyaxis"
    /// Manual flag keeps toggle behavior deterministic despite transient-popover timing.
    private var isPopoverShown = false

    init(appState: AppState) {
        self.appState = appState
        self.popoverVC = PopoverViewController(appState: appState)
        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        super.init()

        if let button = statusItem.button {
            button.image = NSImage(systemSymbolName: iconSymbol, accessibilityDescription: "Gugu")
            button.image?.isTemplate = true
            button.target = self
            button.action = #selector(statusItemClicked)
            // Receive both left and right clicks on the status button.
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }

        popover.contentViewController = popoverVC
        popover.behavior = .transient
        popover.delegate = self

        // Closing another app's status item counts as an "outside click", but
        // clicking *other* apps' status items doesn't reach this popover (their
        // status windows sit above it). Close whenever the app stops being
        // active instead — this is how other menu-bar apps collapse on click.
        NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            self?.popover.performClose(nil)
        }

        appState.addQuotesObserver { [weak self] in self?.updateDisplay() }
        appState.addWatchlistObserver { [weak self] in self?.updateDisplay() }
        appState.addSettingsObserver { [weak self] in self?.updateDisplay() }
        updateDisplay()
    }

    // MARK: - Display

    func updateDisplay() {
        guard let button = statusItem.button else { return }
        if appState.settings.gainsModeOn && !appState.watchlist.codes.isEmpty {
            let builder = GainsTitleBuilder()
            if appState.settings.colorScheme == .default {
                // Plain `button.title`: the system renders it as native menu-bar
                // text and dims it to the same gray as other apps on inactive
                // displays (the "A 原生title" behavior).
                let text = builder.plainTitle(quotes: appState.quotes,
                                              codes: appState.watchlist.codes,
                                              displayStyle: appState.settings.displayStyle)
                if !text.isEmpty {
                    button.image = nil
                    button.title = text
                    return
                }
            } else {
                // Red/green scheme: attributed title (colored price/percent)
                // plus a zero-size image so the system still dims the tint.
                let title = builder.attributedTitle(quotes: appState.quotes,
                                                    codes: appState.watchlist.codes,
                                                    colorScheme: appState.settings.colorScheme,
                                                    displayStyle: appState.settings.displayStyle)
                if title.length > 0 {
                    button.title = ""
                    button.image = NSImage()
                    button.attributedTitle = title
                    return
                }
            }
        }
        // Icon mode (also the fallback when gains mode has no data yet).
        button.attributedTitle = NSAttributedString(string: "")
        button.title = ""
        button.image = NSImage(systemSymbolName: iconSymbol, accessibilityDescription: "Gugu")
        button.image?.isTemplate = true
    }

    // MARK: - Click routing

    @objc private func statusItemClicked() {
        if NSApp.currentEvent?.type == .rightMouseUp {
            // Close first so a right-click while open still toggles the mode.
            if popover.isShown {
                popover.performClose(nil)
                isPopoverShown = false
            }
            appState.toggleGainsMode()
        } else {
            togglePopover()
        }
    }

    private func togglePopover() {
        if isPopoverShown {
            popover.performClose(nil)
            isPopoverShown = false
        } else {
            showPopover()
        }
    }

    private func showPopover() {
        guard let button = statusItem.button else { return }
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        // Required for an LSUIElement/accessory app, otherwise the search field
        // never receives keystrokes.
        NSApp.activate(ignoringOtherApps: true)
        popoverVC.focusSearchField()
    }

    // MARK: - NSPopoverDelegate

    func popoverDidShow(_ notification: Notification) {
        isPopoverShown = true
    }

    func popoverDidClose(_ notification: Notification) {
        isPopoverShown = false
    }
}
