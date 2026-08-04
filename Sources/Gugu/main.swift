import AppKit

if CommandLine.arguments.contains("--selftest") {
    runSelfTest()
} else {
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.setActivationPolicy(.accessory)
    app.run()
}
