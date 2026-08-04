import Foundation

final class WatchlistStore {
    var onChange: (() -> Void)?

    private let defaults: UserDefaults
    /// Prefixed codes, newest-first.
    private(set) var codes: [String]

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let stored = defaults.stringArray(forKey: "watchlist") {
            self.codes = stored
        } else {
            // First run: default to the Shanghai Composite Index.
            self.codes = ["sh000001"]
            defaults.set(self.codes, forKey: "watchlist")
        }
    }

    func contains(_ code: String) -> Bool {
        codes.contains(code)
    }

    func add(_ code: String) {
        guard !codes.contains(code) else { return }
        codes.insert(code, at: 0)
        persist()
        onChange?()
    }

    func remove(_ code: String) {
        guard let index = codes.firstIndex(of: code) else { return }
        codes.remove(at: index)
        persist()
        onChange?()
    }

    /// Moves a code to `row` (as reported by the table's drop operation).
    func move(_ code: String, to row: Int) {
        guard let fromIndex = codes.firstIndex(of: code) else { return }
        var newCodes = codes
        newCodes.remove(at: fromIndex)
        var target = row
        if fromIndex < target { target -= 1 } // index shifts after removal
        target = min(max(target, 0), newCodes.count)
        newCodes.insert(code, at: target)
        codes = newCodes
        persist()
        onChange?()
    }

    /// Exchanges a code with the item at `row` (drop-on-a-row behavior).
    func swap(_ code: String, withRow row: Int) {
        guard let fromIndex = codes.firstIndex(of: code),
              row >= 0, row < codes.count, fromIndex != row else { return }
        var newCodes = codes
        newCodes.swapAt(fromIndex, row)
        codes = newCodes
        persist()
        onChange?()
    }

    private func persist() {
        defaults.set(codes, forKey: "watchlist")
    }
}
