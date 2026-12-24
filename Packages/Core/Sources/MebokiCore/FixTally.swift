import Foundation

/// How many fixes the user applied, per category (PLAN.md §6 "Value count"). Only numbers: no text, no app, no
/// dates. Kept in the app's settings on this Mac and shown back to the user (the trial toasts, the Trial ended
/// window, Settings › Licence); never sent anywhere.
public struct FixTally: Sendable, Equatable {
    public private(set) var counts: [FixCategory: Int]

    public init(_ counts: [FixCategory: Int] = [:]) {
        self.counts = counts.filter { $0.value > 0 }
    }

    public var total: Int { counts.values.reduce(0, +) }
    public var isEmpty: Bool { total == 0 }

    public func count(_ category: FixCategory) -> Int { counts[category] ?? 0 }

    /// The tally after the user applied fixes of these categories (one entry per fix).
    public func adding(_ categories: [FixCategory]) -> FixTally {
        var c = counts
        for cat in categories { c[cat, default: 0] += 1 }
        return FixTally(c)
    }

    /// The `n` largest categories with a count, largest first; ties in `FixCategory` order.
    public func top(_ n: Int) -> [(category: FixCategory, count: Int)] {
        let order = FixCategory.allCases
        return order.compactMap { cat in counts[cat].map { (category: cat, count: $0) } }
            .enumerated()
            .sorted { $0.element.count != $1.element.count ? $0.element.count > $1.element.count : $0.offset < $1.offset }
            .prefix(n)
            .map(\.element)
    }

    // MARK: Storage

    /// JSON for the settings: `{"grammar":61,"spelling":52}`. Keys are the categories' raw values.
    public var json: String {
        let dict = Dictionary(uniqueKeysWithValues: counts.map { ($0.key.rawValue, $0.value) })
        guard let data = try? JSONSerialization.data(withJSONObject: dict, options: [.sortedKeys]) else { return "{}" }
        return String(decoding: data, as: UTF8.self)
    }

    /// Reads `json`; unknown keys and values that aren't positive whole numbers are dropped, the rest is kept.
    /// Nil when the text isn't a JSON object at all.
    public init?(json: String) {
        guard let data = json.data(using: .utf8),
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        var c: [FixCategory: Int] = [:]
        for (key, value) in obj {
            guard let cat = FixCategory(rawValue: key), let n = value as? Int, n > 0 else { continue }
            c[cat] = n
        }
        self.init(c)
    }
}

/// When the count is shown (PLAN.md §6 "Value count"): from `threshold` fixes. Below it the notices keep their
/// plain wording, so the app never says "2 mistakes fixed".
public enum ValueCount {
    public static let threshold = 10

    public static func shows(_ tally: FixTally?) -> Bool { (tally?.total ?? 0) >= threshold }
}
