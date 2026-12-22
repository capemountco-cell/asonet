import Foundation

/// Pinned apps on the home screen, stored as "appId|country" keys in pin order.
public enum Pins {
    public static func key(appId: Int, country: String) -> String { "\(appId)|\(country.lowercased())" }

    /// Pins the key (at the end) or unpins it if it is already pinned.
    public static func toggle(_ key: String, in pins: [String]) -> [String] {
        pins.contains(key) ? pins.filter { $0 != key } : pins + [key]
    }

    /// Pinned items first, in pin order, then the rest in their original order.
    public static func order<T>(_ items: [T], pins: [String], key: (T) -> String) -> (pinned: [T], others: [T]) {
        let rank = Dictionary(pins.enumerated().map { ($1, $0) }, uniquingKeysWith: { a, _ in a })
        let pinned = items.filter { rank[key($0)] != nil }.sorted { rank[key($0)]! < rank[key($1)]! }
        let others = items.filter { rank[key($0)] == nil }
        return (pinned, others)
    }
}
