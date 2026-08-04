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
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func loadView() {
        view = NSView(frame: NSRect(x: 0, y: 0, width: 264, height: 320))
        preferredContentSize = NSSize(width: 264, height: 320)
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
        let removeColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("remove"))
        removeColumn.width = 24
        removeColumn.maxWidth = 24
        removeColumn.resizingMask = .userResizingMask
        tableView.addTableColumn(nameColumn)
        tableView.addTableColumn(codeColumn)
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
