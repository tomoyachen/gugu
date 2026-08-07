import AppKit

final class PopoverViewController: NSViewController,
                                   NSSearchFieldDelegate,
                                   NSTableViewDataSource,
                                   NSTableViewDelegate,
                                   NSMenuDelegate {

    private enum Mode {
        case watchlist
        case search([Stock])
    }

    private let appState: AppState
    private let searchField = NSSearchField()
    private let tableView = NSTableView()
    private let settingsButton = MenuButton()

    private var mode: Mode = .watchlist
    private var searchTask: Task<Void, Never>?

    init(appState: AppState) {
        self.appState = appState
        super.init(nibName: nil, bundle: nil)
        appState.addQuotesObserver { [weak self] in self?.reloadIfNeeded() }
        appState.addWatchlistObserver { [weak self] in self?.reloadIfNeeded() }
        appState.addSettingsObserver { [weak self] in self?.syncMenuCheckmarks() }
        appState.addAlertsObserver { [weak self] in self?.reloadIfNeeded() }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func loadView() {
        // 4 columns at the default 17pt intercellSpacing need 303pt to fit
        // (100 name + 72 code + 24 alert + 24 remove + 3×17 spacing + 32 inset).
        view = NSView(frame: NSRect(x: 0, y: 0, width: 303, height: 320))
        preferredContentSize = NSSize(width: 303, height: 320)
        setupSubviews()
    }

    override func viewWillDisappear() {
        super.viewWillDisappear()
        searchTask?.cancel()
    }

    func focusSearchField() {
        view.window?.makeFirstResponder(searchField)
    }

    // MARK: - Setup

    private func setupSubviews() {
        searchField.delegate = self
        searchField.placeholderString = "搜索股票代码或名称"
        searchField.translatesAutoresizingMaskIntoConstraints = false

        let scrollView = NSScrollView()
        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.horizontalScrollElasticity = .none
        scrollView.translatesAutoresizingMaskIntoConstraints = false

        tableView.headerView = nil
        tableView.rowHeight = 24
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.action = #selector(tableClicked)
        tableView.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        tableView.autoresizingMask = [.width] // track the clip view so columns fit
        tableView.registerForDraggedTypes([.string])
        tableView.setDraggingSourceOperationMask(.move, forLocal: true)

        // First (name) column stretches to fill; code/remove are fixed-width so
        // the table never overflows into horizontal scrolling.
        let nameColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("name"))
        nameColumn.minWidth = 0
        nameColumn.width = 100
        nameColumn.resizingMask = .autoresizingMask
        let codeColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("code"))
        codeColumn.width = 72
        codeColumn.maxWidth = 72
        codeColumn.resizingMask = .userResizingMask
        let alertColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("alert"))
        alertColumn.width = 24
        alertColumn.maxWidth = 24
        alertColumn.resizingMask = .userResizingMask
        let removeColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("remove"))
        removeColumn.width = 24
        removeColumn.maxWidth = 24
        removeColumn.resizingMask = .userResizingMask
        tableView.addTableColumn(nameColumn)
        tableView.addTableColumn(codeColumn)
        tableView.addTableColumn(alertColumn)
        tableView.addTableColumn(removeColumn)

        settingsButton.image = NSImage(systemSymbolName: "gearshape", accessibilityDescription: "设置")
        settingsButton.imagePosition = .imageOnly
        settingsButton.isBordered = false
        settingsButton.menu = buildSettingsMenu()
        settingsButton.translatesAutoresizingMaskIntoConstraints = false

        view.addSubview(searchField)
        view.addSubview(scrollView)
        view.addSubview(settingsButton)

        NSLayoutConstraint.activate([
            searchField.topAnchor.constraint(equalTo: view.topAnchor, constant: 8),
            searchField.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 8),
            searchField.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -8),

            scrollView.topAnchor.constraint(equalTo: searchField.bottomAnchor, constant: 8),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),

            settingsButton.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -6),
            settingsButton.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -6),
            settingsButton.widthAnchor.constraint(equalToConstant: 24),
            settingsButton.heightAnchor.constraint(equalToConstant: 24),

            scrollView.bottomAnchor.constraint(equalTo: settingsButton.topAnchor, constant: -4),
        ])
    }

    // MARK: - Table data source

    func numberOfRows(in tableView: NSTableView) -> Int {
        switch mode {
        case .watchlist:
            return max(appState.watchlist.codes.count, 1)
        case .search(let results):
            return max(results.count, 1)
        }
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let columnID = tableColumn?.identifier.rawValue else { return nil }

        switch mode {
        case .watchlist:
            let codes = appState.watchlist.codes
            if codes.isEmpty {
                return columnID == "name"
                    ? Self.centeredCell(content: Self.makeLabel("暂无自选股，搜索添加", .secondaryLabelColor))
                    : NSTableCellView()
            }
            let code = codes[row]
            switch columnID {
            case "name":
                // Name stays neutral — the up/down color only applies to the
                // price/percent in the status-bar gains display.
                let quote = appState.quotes[code]
                return Self.centeredCell(content: Self.makeLabel(quote?.name ?? String(code.dropFirst(2)), nil))
            case "code":
                return Self.codeCell(code)
            case "alert":
                return alertCell(code)
            case "remove":
                let button = NSButton()
                button.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: "移除")
                button.imagePosition = .imageOnly
                button.isBordered = false
                button.target = self
                button.action = #selector(removeTapped(_:))
                button.tag = row
                return Self.trailingCell(content: button)
            default:
                return NSTableCellView()
            }
        case .search(let results):
            if results.isEmpty {
                return columnID == "name"
                    ? Self.centeredCell(content: Self.makeLabel("未找到相关股票", .secondaryLabelColor))
                    : NSTableCellView()
            }
            let stock = results[row]
            switch columnID {
            case "name":
                return Self.centeredCell(content: Self.makeLabel(stock.name, nil))
            case "code":
                return Self.codeCell(stock.code)
            case "remove":
                // Already in the watchlist → no "+" to add.
                guard !appState.watchlist.contains(stock.code) else { return NSTableCellView() }
                let button = NSButton()
                button.image = NSImage(systemSymbolName: "plus", accessibilityDescription: "添加")
                button.imagePosition = .imageOnly
                button.isBordered = false
                button.target = self
                button.action = #selector(addTapped(_:))
                button.tag = row
                return Self.trailingCell(content: button)
            default:
                return NSTableCellView()
            }
        }
    }

    private static func makeLabel(_ text: String, _ color: NSColor?) -> NSTextField {
        let field = NSTextField(labelWithString: text)
        field.textColor = color ?? .labelColor
        field.lineBreakMode = .byTruncatingTail
        return field
    }

    /// Wraps a cell's content in an `NSTableCellView`, pinned to the row's
    /// vertical center so name / code / remove-button all share one midline.
    /// `leading` defaults to 8 so the name lines up with the search field's
    /// margin; the remove button mirrors it via `trailingCell`.
    private static func centeredCell(content: NSView, leading: CGFloat = 8) -> NSTableCellView {
        let cell = NSTableCellView()
        content.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(content)
        NSLayoutConstraint.activate([
            content.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            content.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: leading),
            content.trailingAnchor.constraint(lessThanOrEqualTo: cell.trailingAnchor, constant: -2),
        ])
        return cell
    }

    /// Pins content to the trailing edge (used for the remove button), mirroring
    /// the 8pt margin of the search field so the ✕ aligns with it.
    private static func trailingCell(content: NSView) -> NSTableCellView {
        let cell = NSTableCellView()
        content.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(content)
        NSLayoutConstraint.activate([
            content.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            content.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -8),
        ])
        return cell
    }

    /// Right-aligned, non-truncating label for the code column, with the market
    /// prefix (e.g. "SH 600519", "HK 00700", "US TME").
    private static func codeCell(_ code: String) -> NSTableCellView {
        let market = String(code.prefix(2)).uppercased()
        let text = "\(market) \(String(code.dropFirst(2)))"
        let field = NSTextField(labelWithString: text)
        field.alignment = .right
        field.textColor = .secondaryLabelColor
        field.lineBreakMode = .byClipping
        let cell = NSTableCellView()
        field.translatesAutoresizingMaskIntoConstraints = false
        cell.addSubview(field)
        NSLayoutConstraint.activate([
            field.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
            field.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -2),
            field.leadingAnchor.constraint(greaterThanOrEqualTo: cell.leadingAnchor, constant: 2),
        ])
        return cell
    }

    /// Bell button for the alert column. `MenuButton` pops the trigger menu on
    /// click; hollow + gray when unset, filled + tinted by the alert's up/down
    /// direction under the selected color scheme.
    private func alertCell(_ code: String) -> NSTableCellView {
        let button = MenuButton()
        let trigger = appState.alerts.trigger(for: code)
        button.image = NSImage(systemSymbolName: trigger == nil ? "bell" : "bell.fill",
                               accessibilityDescription: "涨跌幅提醒")
        button.imagePosition = .imageOnly
        button.isBordered = false
        button.contentTintColor = bellTint(for: trigger)
        button.toolTip = trigger.map(Self.alertTooltip)
        button.menu = makeAlertMenu(for: code)
        return Self.trailingCell(content: button)
    }

    /// Bell tint follows the alert's up/down direction under the selected color
    /// scheme; gray only when unset. When no up/down color applies (`.default`
    /// scheme) falls back to yellow so an active alert stays distinct from the
    /// unset bell.
    private func bellTint(for trigger: AlertTrigger?) -> NSColor {
        guard let trigger else { return .secondaryLabelColor }
        let rise: Bool
        switch trigger {
        case .limitUp:
            rise = true
        case .limitDown:
            rise = false
        case .percent(_, let direction):
            rise = direction == .rise
        }
        return appState.settings.colorScheme.alertColor(rise: rise) ?? .systemYellow
    }

    private static func alertTooltip(_ trigger: AlertTrigger) -> String {
        switch trigger {
        case .limitUp: return "涨停提醒"
        case .limitDown: return "跌停提醒"
        case .percent(let value, let direction):
            let verb = value == 0
                ? (direction == .rise ? "涨至" : "跌至")
                : (direction == .rise ? "涨超" : "跌超")
            return "\(verb) \(AlertTrigger.signedPercent(value)) 提醒"
        }
    }

    // MARK: - Table interaction

    /// Clicking a search-result row adds it to the watchlist.
    @objc private func tableClicked() {
        guard case .search(let results) = mode else { return }
        let row = tableView.clickedRow
        guard row >= 0, row < results.count else { return }
        addSearchResult(results[row])
    }

    private func addSearchResult(_ stock: Stock) {
        guard !appState.watchlist.contains(stock.code) else { return }
        appState.addToWatchlist(code: stock.code)
        searchTask?.cancel()
        searchField.stringValue = ""
        mode = .watchlist
        tableView.reloadData()
    }

    @objc private func removeTapped(_ sender: NSButton) {
        let codes = appState.watchlist.codes
        let row = sender.tag
        guard row >= 0, row < codes.count else { return }
        appState.removeFromWatchlist(code: codes[row])
    }

    /// "+" button in search results: adds the row's stock and clears the search.
    @objc private func addTapped(_ sender: NSButton) {
        guard case .search(let results) = mode else { return }
        let row = sender.tag
        guard row >= 0, row < results.count else { return }
        addSearchResult(results[row])
    }

    // MARK: - Drag reorder

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        guard case .watchlist = mode else { return nil }
        let codes = appState.watchlist.codes
        guard row < codes.count else { return nil }
        let item = NSPasteboardItem()
        item.setString(codes[row], forType: .string)
        return item
    }

    func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int, proposedDropOperation dropOperation: NSTableView.DropOperation) -> NSDragOperation {
        guard case .watchlist = mode else { return [] }
        return .move
    }

    func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
        guard case .watchlist = mode,
              let pbItem = info.draggingPasteboard.pasteboardItems?.first,
              let code = pbItem.string(forType: .string) else { return false }
        if dropOperation == .on {
            // Dropped onto a row → swap positions.
            appState.swapWatchlistItems(code: code, withRow: row)
        } else {
            // Dropped between rows → insert at that position.
            appState.moveWatchlistItem(code: code, toRow: row)
        }
        return true
    }

    // MARK: - Search

    func controlTextDidChange(_ obj: Notification) {
        searchTask?.cancel()
        let query = searchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else {
            mode = .watchlist
            tableView.reloadData()
            return
        }
        mode = .search([])
        tableView.reloadData()
        searchTask = Task { @MainActor [weak self] in
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard let self, !Task.isCancelled else { return }
            let results = await self.appState.search(query)
            // Drop stale responses that arrive after the user typed something else.
            guard !Task.isCancelled,
                  self.searchField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines) == query
            else { return }
            self.mode = .search(results)
            self.tableView.reloadData()
        }
    }

    /// Reload the table only in watchlist mode, so live quote updates never
    /// stomp on in-progress search results.
    func reloadIfNeeded() {
        if case .watchlist = mode {
            tableView.reloadData()
        }
    }

    // MARK: - Settings menu

    private func buildSettingsMenu() -> NSMenu {
        let menu = NSMenu()
        menu.delegate = self

        let intervalItem = NSMenuItem(title: "刷新间隔", action: nil, keyEquivalent: "")
        let intervalMenu = NSMenu()
        for (title, interval) in [("0.5 秒", 0.5), ("1 秒", 1.0), ("5 秒", 5.0)] {
            let item = NSMenuItem(title: title, action: #selector(setRefreshInterval(_:)), keyEquivalent: "")
            item.representedObject = interval
            item.target = self
            intervalMenu.addItem(item)
        }
        intervalItem.submenu = intervalMenu
        menu.addItem(intervalItem)

        let launchItem = NSMenuItem(title: "开机启动", action: nil, keyEquivalent: "")
        let launchMenu = NSMenu()
        for (title, on) in [("是", true), ("否", false)] {
            let item = NSMenuItem(title: title, action: #selector(setLaunchAtStartup(_:)), keyEquivalent: "")
            item.representedObject = on
            item.target = self
            launchMenu.addItem(item)
        }
        launchItem.submenu = launchMenu
        menu.addItem(launchItem)

        let styleItem = NSMenuItem(title: "展示样式", action: nil, keyEquivalent: "")
        let styleMenu = NSMenu()
        for (title, style) in [("默认", DisplayStyle.full),
                               ("简洁", DisplayStyle.concise),
                               ("隐蔽", DisplayStyle.subtle)] {
            let item = NSMenuItem(title: title, action: #selector(setDisplayStyle(_:)), keyEquivalent: "")
            item.representedObject = style.rawValue
            item.target = self
            styleMenu.addItem(item)
        }
        styleItem.submenu = styleMenu
        menu.addItem(styleItem)

        let colorItem = NSMenuItem(title: "涨跌颜色", action: nil, keyEquivalent: "")
        let colorMenu = NSMenu()
        for (title, scheme) in [("默认", ColorScheme.default),
                                ("红涨绿跌", ColorScheme.redUp),
                                ("绿涨红跌", ColorScheme.greenUp)] {
            let item = NSMenuItem(title: title, action: #selector(setColorScheme(_:)), keyEquivalent: "")
            item.representedObject = scheme.rawValue
            item.target = self
            colorMenu.addItem(item)
        }
        colorItem.submenu = colorMenu
        menu.addItem(colorItem)

        let remindItem = NSMenuItem(title: "提醒我", action: nil, keyEquivalent: "")
        let remindMenu = NSMenu()
        for preset in PresetReminder.allCases {
            let item = NSMenuItem(title: preset.title, action: #selector(togglePresetReminder(_:)), keyEquivalent: "")
            item.representedObject = preset.rawValue
            item.target = self
            remindMenu.addItem(item)
        }
        remindMenu.addItem(.separator())
        let customItem = NSMenuItem(title: "自定义提醒", action: #selector(editCustomReminder(_:)), keyEquivalent: "")
        customItem.target = self
        remindMenu.addItem(customItem)
        // Hidden unless a custom reminder has been set (mirrors the alert menu's
        // 关闭提醒, which only appears when a trigger exists). The menu is built
        // once, so menuWillOpen re-syncs the visibility on every open.
        let customOff = NSMenuItem(title: "关闭自定义提醒", action: #selector(clearCustomReminder), keyEquivalent: "")
        customOff.target = self
        customOff.isHidden = !appState.reminders.customEnabled
        remindMenu.addItem(customOff)
        remindItem.submenu = remindMenu
        menu.addItem(remindItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "退出", action: #selector(quitApp), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        return menu
    }

    @objc private func setRefreshInterval(_ sender: NSMenuItem) {
        guard let interval = sender.representedObject as? Double else { return }
        appState.setRefreshInterval(interval)
    }

    @objc private func setColorScheme(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let scheme = ColorScheme(rawValue: raw) else { return }
        appState.setColorScheme(scheme)
    }

    @objc private func setDisplayStyle(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let style = DisplayStyle(rawValue: raw) else { return }
        appState.setDisplayStyle(style)
    }

    @objc private func setLaunchAtStartup(_ sender: NSMenuItem) {
        guard let on = sender.representedObject as? Bool else { return }
        appState.setLaunchAtStartup(on)
    }

    // MARK: - Reminders

    @objc private func togglePresetReminder(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let preset = PresetReminder(rawValue: raw) else { return }
        appState.setPresetReminder(preset, enabled: !appState.reminders.isPresetEnabled(preset))
    }

    @objc private func clearCustomReminder() {
        appState.clearCustomReminder()
    }

    /// Dialog for the custom reminder: a local-time "HH:mm" field plus content.
    /// A new reminder is enabled immediately; re-opening edits the existing one.
    @objc private func editCustomReminder(_ sender: NSMenuItem) {
        let alert = NSAlert()
        alert.messageText = "设置自定义提醒"
        alert.informativeText = "输入提醒时间和内容，每天重复提醒。"

        let timeField = NSTextField(frame: NSRect(x: 0, y: 28, width: 80, height: 24))
        timeField.placeholderString = "10:00"
        if let hour = appState.reminders.customHour, let minute = appState.reminders.customMinute {
            timeField.stringValue = String(format: "%02d:%02d", hour, minute)
        } else {
            timeField.stringValue = "09:00"
        }
        let contentField = NSTextField(frame: NSRect(x: 0, y: 0, width: 220, height: 24))
        contentField.stringValue = appState.reminders.customContent
        contentField.placeholderString = "提醒内容，如：记得申购逆回购"

        let accessory = NSView(frame: NSRect(x: 0, y: 0, width: 220, height: 52))
        accessory.addSubview(timeField)
        accessory.addSubview(contentField)
        alert.accessoryView = accessory
        alert.addButton(withTitle: "确定")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        guard let parsed = ReminderStore.parseTime(timeField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            presentInvalidTimeAlert()
            return
        }
        let content = contentField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        appState.setCustomReminder(hour: parsed.hour, minute: parsed.minute,
                                   content: content.isEmpty ? "自定义提醒" : content)
    }

    private func presentInvalidTimeAlert() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = "时间格式不正确"
        alert.informativeText = "请输入 HH:mm 格式的本地时间，如 10:00。"
        alert.addButton(withTitle: "确定")
        alert.runModal()
    }

    @objc private func quitApp() {
        NSApp.terminate(nil)
    }

    func menuWillOpen(_ menu: NSMenu) {
        syncMenuCheckmarks()
    }

    private func syncMenuCheckmarks() {
        guard let menu = settingsButton.menu else { return }
        for item in menu.items {
            guard let submenu = item.submenu else { continue }
            if item.title == "提醒我" {
                // Mixed item kinds: preset toggles + custom opener + disable.
                for subItem in submenu.items {
                    if let raw = subItem.representedObject as? String,
                       let preset = PresetReminder(rawValue: raw) {
                        subItem.state = appState.reminders.isPresetEnabled(preset) ? .on : .off
                    } else if subItem.title == "自定义提醒" {
                        subItem.state = appState.reminders.customEnabled ? .on : .off
                    } else if subItem.title == "关闭自定义提醒" {
                        // Only offer the disable option when a reminder exists.
                        subItem.isHidden = !appState.reminders.customEnabled
                    }
                }
                continue
            }
            let matchesCurrent: (NSMenuItem) -> Bool
            switch item.title {
            case "刷新间隔":
                matchesCurrent = { ($0.representedObject as? Double) == self.appState.settings.refreshInterval }
            case "开机启动":
                matchesCurrent = { ($0.representedObject as? Bool) == self.appState.settings.launchAtStartup }
            case "展示样式":
                matchesCurrent = { ($0.representedObject as? String) == self.appState.settings.displayStyle.rawValue }
            case "涨跌颜色":
                matchesCurrent = { ($0.representedObject as? String) == self.appState.settings.colorScheme.rawValue }
            default:
                continue
            }
            for subItem in submenu.items {
                subItem.state = matchesCurrent(subItem) ? .on : .off
            }
        }
    }

    // MARK: - Price alerts

    /// Carries the code through menu actions; `trigger` is nil for the
    /// "自定义…" and "关闭提醒" items (the former uses a different action).
    private struct AlertMenuTarget {
        let code: String
        let trigger: AlertTrigger?
    }

    /// "↗+8%" for a rise threshold, "↘-8%" for a drop: the arrow carries the
    /// direction while the sign is the 涨跌幅 value itself, so a custom "跌至
    /// -2" reads "↘-2%" and its sign is never flipped by the direction.
    private static func percentTitle(value: Double, direction: AlertDirection) -> String {
        let arrow = direction == .rise ? "↗" : "↘"
        return "\(arrow) \(AlertTrigger.signedPercent(value))"
    }

    private func makeAlertMenu(for code: String) -> NSMenu {
        let menu = NSMenu()
        let current = appState.alerts.trigger(for: code)

        // 涨停/跌停 form their own group at the top (they only exist for
        // A-shares, which have a daily limit; HK/US have none).
        let isAShare = StockAPIClient.isAShare(code: code)

        if isAShare {
            for (title, trigger) in [("涨停", AlertTrigger.limitUp), ("跌停", AlertTrigger.limitDown)] {
                let item = NSMenuItem(title: title, action: #selector(setAlertTrigger(_:)), keyEquivalent: "")
                item.target = self
                item.representedObject = AlertMenuTarget(code: code, trigger: trigger)
                item.state = current == trigger ? .on : .off
                menu.addItem(item)
            }
            menu.addItem(.separator())
        }

        // Presets as signed values; the sign picks the direction (< 0 → drop,
        // > 0 → rise) and 0% is contextual on the current price.
        let currentPercent = appState.quotes[code]?.percent
        var added: [(value: Double, direction: AlertDirection)] = []

        func addPercentItem(_ value: Double, _ direction: AlertDirection) {
            added.append((value, direction))
            let trigger = AlertTrigger.percent(value: value, direction: direction)
            let item = NSMenuItem(title: Self.percentTitle(value: value, direction: direction),
                                  action: #selector(setAlertTrigger(_:)),
                                  keyEquivalent: "")
            item.target = self
            item.representedObject = AlertMenuTarget(code: code, trigger: trigger)
            item.state = current == trigger ? .on : .off
            menu.addItem(item)
        }

        for signed in [8.0, 5.0, 3.0, 0.0, -3.0, -5.0, -8.0] {
            if signed < 0 {
                addPercentItem(signed, .drop)
            } else if signed > 0 {
                addPercentItem(signed, .rise)
            } else {
                // 0%: direction follows the current price — above zero → watch
                // for a drop to 0 ("↘0%"), below zero → a rise to 0 ("↗0%"). At
                // exactly zero (or no quote) there's no direction to pick, so
                // show "-" disabled.
                if let currentPercent, currentPercent != 0 {
                    addPercentItem(0, currentPercent > 0 ? .drop : .rise)
                } else {
                    let placeholder = NSMenuItem(title: "-", action: nil, keyEquivalent: "")
                    placeholder.isEnabled = false
                    menu.addItem(placeholder)
                }
            }
        }

        menu.addItem(.separator())

        // A custom trigger not in the presets (and not the 0 row) stays visible
        // and checked in the 自定义 group, above the 自定义 opener.
        if case .percent(let value, let direction) = current,
           value != 0,
           !added.contains(where: { $0.value == value && $0.direction == direction }) {
            let trigger = AlertTrigger.percent(value: value, direction: direction)
            let item = NSMenuItem(title: Self.percentTitle(value: value, direction: direction),
                                  action: #selector(setAlertTrigger(_:)),
                                  keyEquivalent: "")
            item.target = self
            item.representedObject = AlertMenuTarget(code: code, trigger: trigger)
            item.state = .on
            menu.addItem(item)
        }

        let custom = NSMenuItem(title: "自定义", action: #selector(customAlertThreshold(_:)), keyEquivalent: "")
        custom.target = self
        custom.representedObject = AlertMenuTarget(code: code, trigger: nil)
        menu.addItem(custom)

        if current != nil {
            menu.addItem(.separator())
            let off = NSMenuItem(title: "关闭提醒", action: #selector(setAlertTrigger(_:)), keyEquivalent: "")
            off.target = self
            off.representedObject = AlertMenuTarget(code: code, trigger: nil)
            menu.addItem(off)
        }
        return menu
    }

    @objc private func setAlertTrigger(_ sender: NSMenuItem) {
        guard let target = sender.representedObject as? AlertMenuTarget else { return }
        appState.setAlertTrigger(target.trigger, for: target.code)
    }

    @objc private func customAlertThreshold(_ sender: NSMenuItem) {
        guard let target = sender.representedObject as? AlertMenuTarget else { return }

        let alert = NSAlert()
        alert.messageText = "设置涨跌幅提醒阈值"
        alert.informativeText = "请选择方向，并输入涨跌幅阈值（正数或负数均可，如 8、-8）。"

        let directionPopup = NSPopUpButton(frame: NSRect(x: 0, y: 0, width: 64, height: 24), pullsDown: false)
        directionPopup.addItems(withTitles: ["涨至", "跌至"])
        let valueField = NSTextField(frame: NSRect(x: 72, y: 0, width: 90, height: 24))
        if case .percent(let value, let direction) = appState.alerts.trigger(for: target.code) {
            valueField.stringValue = String(format: "%g", value)
            directionPopup.selectItem(at: direction == .rise ? 0 : 1)
        }

        let accessory = NSView(frame: NSRect(x: 0, y: 0, width: 160, height: 24))
        accessory.addSubview(directionPopup)
        accessory.addSubview(valueField)
        alert.accessoryView = accessory
        alert.addButton(withTitle: "确定")
        alert.addButton(withTitle: "取消")
        guard alert.runModal() == .alertFirstButtonReturn else { return }

        let text = valueField.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let threshold = Double(text) else { return }
        let direction: AlertDirection = directionPopup.indexOfSelectedItem == 0 ? .rise : .drop
        appState.setAlertTrigger(.percent(value: threshold, direction: direction), for: target.code)
    }
}

/// An NSButton that pops up its menu on left click.
final class MenuButton: NSButton {
    override func mouseDown(with event: NSEvent) {
        if let menu = menu {
            NSMenu.popUpContextMenu(menu, with: event, for: self)
        } else {
            super.mouseDown(with: event)
        }
    }
}
