import Foundation

/// Diagnostic: run `Gugu --selftest` to exercise the real data pipeline headlessly
/// (search + cross-market quote fetch through AppState), then exit.
///
/// The test runs inside a MainActor task while the top level pumps the main run
/// loop, so both MainActor work and URLSession callbacks get a chance to run.
func runSelfTest() {
    let deadline = Date().addingTimeInterval(30)
    var finished = false
    var passed = false

    Task { @MainActor in
        let appState = AppState()
        for code in ["sh600519", "hk00700", "usAAPL", "usTME"] {
            appState.watchlist.add(code)
        }
        appState.refreshNow()

        // Poll until quotes arrive (no blocking — Task.sleep suspends the actor).
        var quotes: [String: Quote] = [:]
        while Date() < deadline {
            quotes = appState.quotes
            if quotes.count >= 3 { break }
            try? await Task.sleep(nanoseconds: 200_000_000)
        }

        let chinese = await appState.search("茅台")
        let english = await appState.search("apple")

        print("SELFTEST quotes count: \(quotes.count)")
        for code in ["sh600519", "hk00700", "usAAPL", "usTME"] {
            if let q = quotes[code] {
                print("  \(q.code) \(q.name) pct=\(q.percent ?? -999)")
            } else {
                print("  \(code) MISSING")
            }
        }
        print("SELFTEST search 茅台 -> \(chinese.map { "\($0.name)(\($0.code))" }.prefix(3).joined(separator: ", "))")
        print("SELFTEST search apple -> \(english.map { "\($0.name)(\($0.code))" }.prefix(4).joined(separator: ", "))")

        passed = quotes.count >= 3
            && quotes["sh600519"]?.name == "贵州茅台"
            && quotes["hk00700"] != nil
            && quotes["usAAPL"] != nil
            && chinese.contains { $0.code == "sh600519" }
            && english.contains { $0.code == "usAAPL" }
        finished = true
    }

    while !finished && Date() < deadline {
        RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.1))
    }
    print("SELFTEST \(passed ? "PASS" : (finished ? "FAIL" : "TIMEOUT"))")
    exit(passed ? 0 : 1)
}
