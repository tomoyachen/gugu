import Foundation

/// Offline test for the one-shot alert gate: the first observation never fires
/// (launch / freshly-set threshold is not an alert — the user is looking at the
/// app), a fresh crossing fires, staying past does not re-fire, and a
/// drop-then-recross fires again. The caller disables the alert right after
/// firing, so this pure gate is the whole decision.
func runAlertGateSelfTest() -> Bool {
    // First observation (nil previous) never fires, in or out of the zone.
    guard !AlertGate.shouldFire(previousInZone: nil, currentInZone: true) else { return false }
    guard !AlertGate.shouldFire(previousInZone: nil, currentInZone: false) else { return false }
    // Fresh crossing fires.
    guard AlertGate.shouldFire(previousInZone: false, currentInZone: true) else { return false }
    // Staying past does not re-fire (the caller disables right after firing).
    guard !AlertGate.shouldFire(previousInZone: true, currentInZone: true) else { return false }
    // Dropping below then re-crossing fires again.
    guard AlertGate.shouldFire(previousInZone: false, currentInZone: true) else { return false }

    // Convenience shorthand for the in-zone checks below.
    func inZone(_ percent: Double?, _ price: Double?, _ limitUp: Double?, _ limitDown: Double?, _ trigger: AlertTrigger) -> Bool {
        AlertGate.isInZone(percent: percent, price: price, limitUp: limitUp, limitDown: limitDown, trigger: trigger)
    }

    // Direction is explicit: a rise alert never fires on a drop, and vice versa.
    // The value is a signed 涨跌幅 threshold (+5 = 涨至+5%, -5 = 跌至-5%).
    guard inZone(6.0, nil, nil, nil, .percent(value: 5.0, direction: .rise)) else { return false }
    guard !inZone(4.0, nil, nil, nil, .percent(value: 5.0, direction: .rise)) else { return false }
    guard inZone(-6.0, nil, nil, nil, .percent(value: -5.0, direction: .drop)) else { return false }
    guard !inZone(-4.0, nil, nil, nil, .percent(value: -5.0, direction: .drop)) else { return false }
    guard !inZone(-6.0, nil, nil, nil, .percent(value: 5.0, direction: .rise)) else { return false }
    guard !inZone(6.0, nil, nil, nil, .percent(value: -5.0, direction: .drop)) else { return false }

    // Zero threshold: direction decides which way the crossing fires; at exactly
    // 0 both are in zone (the boundary belongs to both sides).
    guard inZone(0.5, nil, nil, nil, .percent(value: 0, direction: .rise)) else { return false }
    guard !inZone(-0.5, nil, nil, nil, .percent(value: 0, direction: .rise)) else { return false }
    guard inZone(-0.5, nil, nil, nil, .percent(value: 0, direction: .drop)) else { return false }
    guard !inZone(0.5, nil, nil, nil, .percent(value: 0, direction: .drop)) else { return false }
    guard inZone(0.0, nil, nil, nil, .percent(value: 0, direction: .rise)) else { return false }
    guard inZone(0.0, nil, nil, nil, .percent(value: 0, direction: .drop)) else { return false }

    // A-share daily limit: detected by price, independent of percent rounding.
    // A stock whose limit price lands at 10.05 but +9.95% still triggers.
    guard inZone(nil, 10.05, 10.05, nil, .limitUp) else { return false }
    guard !inZone(nil, 10.04, 10.05, nil, .limitUp) else { return false }
    guard inZone(nil, 2.45, nil, 2.45, .limitDown) else { return false }
    guard !inZone(nil, 2.46, nil, 2.45, .limitDown) else { return false }

    // No limit data (HK/US): limit triggers are never in zone.
    guard !inZone(nil, 200.0, nil, nil, .limitUp) else { return false }
    guard !inZone(nil, 200.0, nil, nil, .limitDown) else { return false }

    // nil percent (suspended) never satisfies a percent trigger.
    guard !inZone(nil, nil, nil, nil, .percent(value: -5.0, direction: .drop)) else { return false }
    return true
}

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
        let alertPassed = runAlertGateSelfTest()
        print("SELFTEST alert gate: \(alertPassed ? "PASS" : "FAIL")")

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
                var line = "  \(q.code) \(q.name) pct=\(q.percent ?? -999)"
                if q.limitUp != nil {
                    line += " limitUp=\(q.limitUp!) limitDown=\(q.limitDown!)"
                }
                print(line)
            } else {
                print("  \(code) MISSING")
            }
        }
        // A-share limit prices must parse (the 涨停/跌停 alert depends on them);
        // HK/US must stay nil (their field 47/48 holds unrelated data).
        let hasAShareLimit = quotes["sh600519"]?.limitUp != nil
        let noForeignLimit = quotes["usAAPL"]?.limitUp == nil && quotes["hk00700"]?.limitUp == nil
        print("SELFTEST A-share limit parsed: \(hasAShareLimit), HK/US limit nil: \(noForeignLimit)")
        print("SELFTEST search 茅台 -> \(chinese.map { "\($0.name)(\($0.code))" }.prefix(3).joined(separator: ", "))")
        print("SELFTEST search apple -> \(english.map { "\($0.name)(\($0.code))" }.prefix(4).joined(separator: ", "))")

        passed = alertPassed
            && quotes.count >= 3
            && quotes["sh600519"]?.name == "贵州茅台"
            && hasAShareLimit
            && noForeignLimit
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
