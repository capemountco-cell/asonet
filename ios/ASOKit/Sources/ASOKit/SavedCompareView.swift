import Foundation

/// A Compare screen the user saved under a label to come back to later: which apps,
/// which metric, countries and chart. Opening it loads the latest ranks.
public struct SavedCompareView: Codable, Equatable, Sendable, Identifiable {
    public struct App: Codable, Equatable, Sendable, Hashable {
        public var id: Int
        public var name: String
        public var iconURL: String?
        public var genreId: Int?
        public init(id: Int, name: String, iconURL: String? = nil, genreId: Int? = nil) {
            self.id = id; self.name = name; self.iconURL = iconURL; self.genreId = genreId
        }
    }

    public var id: String
    public var label: String
    public var savedAt: Date
    /// "chart" (top-chart rank) or "keyword" (search rank).
    public var metric: String
    public var country: String
    public var extraCountries: [String]
    public var term: String?
    /// ChartKind raw value, e.g. "topFree".
    public var chartKind: String?
    public var category: Bool?
    /// ChartRange raw value, e.g. "30d".
    public var range: String?
    public var apps: [App]

    public init(id: String = UUID().uuidString.lowercased(), label: String, savedAt: Date = Date(), metric: String,
                country: String, extraCountries: [String] = [], term: String? = nil, chartKind: String? = nil,
                category: Bool? = nil, range: String? = nil, apps: [App]) {
        self.id = id; self.label = label; self.savedAt = savedAt; self.metric = metric; self.country = country
        self.extraCountries = extraCountries; self.term = term; self.chartKind = chartKind; self.category = category
        self.range = range; self.apps = apps
    }

    /// A label to start from: "frenzy vs PineDrama", "frenzy vs 6 others", or the search term.
    public static func suggestedLabel(appNames: [String], metric: String, term: String?) -> String {
        let names = appNames.map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let base: String
        switch names.count {
        case 0: base = "Comparison"
        case 1: base = names[0]
        case 2: base = "\(names[0]) vs \(names[1])"
        default: base = "\(names[0]) vs \(names.count - 1) others"
        }
        if metric == "keyword", let term = term?.trimmingCharacters(in: .whitespaces), !term.isEmpty {
            return "\(base) · “\(term)”"
        }
        return base
    }

    /// Cleans a typed label; falls back to the suggestion when empty. Max 80 characters.
    public static func cleanLabel(_ raw: String, fallback: String) -> String {
        let collapsed = raw.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let label = collapsed.isEmpty ? fallback : collapsed
        return String(label.prefix(80))
    }

    /// Newest first; a view saved with the same id replaces the older one.
    public static func upsert(_ view: SavedCompareView, into list: [SavedCompareView]) -> [SavedCompareView] {
        ([view] + list.filter { $0.id != view.id }).sorted { $0.savedAt > $1.savedAt }
    }

    /// Case-insensitive search over labels and app names.
    public static func filter(_ list: [SavedCompareView], query: String) -> [SavedCompareView] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return list }
        return list.filter { v in
            v.label.lowercased().contains(q) || v.apps.contains { $0.name.lowercased().contains(q) }
                || (v.term?.lowercased().contains(q) ?? false)
        }
    }
}
