import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var appState: AppState!
    private var statusBar: StatusBarController!

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.mainMenu = makeMainMenu()
        appState = AppState()
        appState.start()
        statusBar = StatusBarController(appState: appState)
    }

    /// A menu-bar/accessory app has no main menu, which breaks the standard
    /// editing shortcuts (⌘A / ⌘C / ⌘V / ⌘X / ⌘Z): AppKit dispatches those via
    /// the Edit menu's key equivalents, not through the text field itself. Give
    /// the app a minimal main menu so the field editor receives them. The menu
    /// bar only appears while the app is active (popover open).
    private func makeMainMenu() -> NSMenu {
        let mainMenu = NSMenu()

        // App menu: without it there is no ⌘Q to quit.
        let appMenuItem = NSMenuItem()
        mainMenu.addItem(appMenuItem)
        let appMenu = NSMenu(title: "Gugu")
        appMenuItem.submenu = appMenu
        appMenu.addItem(withTitle: "退出 Gugu",
                        action: #selector(NSApplication.terminate(_:)),
                        keyEquivalent: "q")

        // Edit menu: target is nil, so each action walks the responder chain to
        // the focused field editor (the search field's text view).
        let editMenuItem = NSMenuItem()
        mainMenu.addItem(editMenuItem)
        let editMenu = NSMenu(title: "编辑")
        editMenuItem.submenu = editMenu
        for (title, action, key) in [
            ("撤销",  Selector(("undo:")),          "z"),
            ("重做",  Selector(("redo:")),          "Z"),
            ("剪切",  #selector(NSText.cut(_:)),    "x"),
            ("拷贝",  #selector(NSText.copy(_:)),   "c"),
            ("粘贴",  #selector(NSText.paste(_:)),  "v"),
            ("全选",  #selector(NSText.selectAll(_:)), "a"),
        ] {
            editMenu.addItem(NSMenuItem(title: title, action: action, keyEquivalent: key))
        }

        return mainMenu
    }
}
