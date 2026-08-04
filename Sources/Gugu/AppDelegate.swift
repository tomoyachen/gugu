import AppKit

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var appState: AppState!
    private var statusBar: StatusBarController!

    func applicationDidFinishLaunching(_ notification: Notification) {
        appState = AppState()
        appState.start()
        statusBar = StatusBarController(appState: appState)
    }
}
