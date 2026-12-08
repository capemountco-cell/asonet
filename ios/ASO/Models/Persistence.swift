import Foundation
import SwiftData
import ASOKit

/// One value on a date, for charts.
struct ChartPoint: Identifiable, Hashable {
    var date: Date
    var value: Double
    var id: Date { date }
}

/// A competitor reference kept on a tracked app.
struct CompetitorRef: Codable, Hashable, Identifiable {
    var id: Int
    var name: String
    var developer: String
    var iconURL: String?
}

/// An app the user tracks keyword rankings for, in one country.
@Model
final class TrackedApp {
    var appId: Int
    var country: String
    var name: String
    var developer: String
    var iconURLString: String?
    var rating: Double?
    var ratingCount: Int?
    var genre: String?
    var version: String?
    var appDescription: String
    var releaseNotes: String?
    var storeURLString: String?
    var screenshotURLStrings: [String]
    var formattedPrice: String?
    var currentVersionDate: Date?
    /// Apple's primary genre id, for category top charts.
    var genreId: Int?
    var addedAt: Date
    var lastRefreshed: Date?
    var competitorsData: Data
    var draftTitle: String
    var draftSubtitle: String
    var draftKeywords: String
    var draftUpdatedAt: Date?

    @Relationship(deleteRule: .cascade, inverse: \TrackedKeyword.app)
    var keywords: [TrackedKeyword] = []

    init(app: StoreApp, country: String) {
        appId = app.id
        self.country = country
        name = app.name
        developer = app.developer
        iconURLString = app.iconURL?.absoluteString
        rating = app.rating
        ratingCount = app.ratingCount
        genre = app.genre
        version = app.version
        appDescription = app.description ?? ""
        releaseNotes = app.releaseNotes
        storeURLString = app.storeURL?.absoluteString
        screenshotURLStrings = app.screenshotURLs.map(\.absoluteString)
        formattedPrice = app.formattedPrice
        currentVersionDate = app.currentVersionReleaseDate
        genreId = app.genreId
        addedAt = Date()
        competitorsData = Data()
        draftTitle = String(app.name.prefix(MetadataLimits.title))
        draftSubtitle = ""
        draftKeywords = ""
    }

    func update(from app: StoreApp) {
        name = app.name
        developer = app.developer
        iconURLString = app.iconURL?.absoluteString ?? iconURLString
        rating = app.rating
        ratingCount = app.ratingCount
        genre = app.genre
        version = app.version
        appDescription = app.description ?? appDescription
        releaseNotes = app.releaseNotes
        storeURLString = app.storeURL?.absoluteString ?? storeURLString
        screenshotURLStrings = app.screenshotURLs.isEmpty ? screenshotURLStrings : app.screenshotURLs.map(\.absoluteString)
        formattedPrice = app.formattedPrice
        currentVersionDate = app.currentVersionReleaseDate
        genreId = app.genreId ?? genreId
    }

    var iconURL: URL? { iconURLString.flatMap(URL.init(string:)) }
    var storeURL: URL? { storeURLString.flatMap(URL.init(string:)) ?? URL(string: "https://apps.apple.com/\(country)/app/id\(appId)") }
    var storefront: Storefront { Storefront.forCode(country) }

    /// Category name for chart labels ("Education").
    var categoryName: String {
        genreId.flatMap { id in AppCategory.all.first { $0.id == id }?.name } ?? genre ?? "Category"
    }

    /// The chart an app naturally competes in.
    var defaultChartKind: ChartKind {
        let p = (formattedPrice ?? "").lowercased()
        return p.isEmpty || p == "free" || p.hasPrefix("0") || p.contains("free") ? .topFree : .topPaid
    }

    var competitors: [CompetitorRef] {
        get { (try? JSONDecoder().decode([CompetitorRef].self, from: competitorsData)) ?? [] }
        set { competitorsData = (try? JSONEncoder().encode(newValue)) ?? Data() }
    }

    var sortedKeywords: [TrackedKeyword] { keywords.sorted { $0.addedAt < $1.addedAt } }

    var visibility: Double {
        Scoring.visibility(keywords.map { (volume: $0.volume, position: $0.currentPosition) })
    }

    var visibilityPoints: [ChartPoint] { visibilityHistory().map { ChartPoint(date: $0.date, value: $0.value) } }

    /// Visibility change between the last two days with data.
    var visibilityDelta: Int? {
        let h = visibilityHistory()
        guard h.count >= 2 else { return nil }
        return Int((h[h.count - 1].value - h[h.count - 2].value).rounded())
    }

    var averagePosition: Double? {
        let ranked = keywords.compactMap(\.currentPosition)
        return ranked.isEmpty ? nil : Double(ranked.reduce(0, +)) / Double(ranked.count)
    }

    var topTenCount: Int { keywords.filter { ($0.currentPosition ?? 999) <= 10 }.count }
    var rankedCount: Int { keywords.filter { $0.currentPosition != nil }.count }

    /// Visibility for each of the last `days` days, using each keyword's latest
    /// known position on or before that day.
    func visibilityHistory(days: Int = 30, now: Date = Date()) -> [(date: Date, value: Double)] {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        let earliest = keywords.flatMap(\.snapshots).map(\.date).min().map { cal.startOfDay(for: $0) }
        guard let earliest else { return [] }
        var out: [(Date, Double)] = []
        for offset in stride(from: days - 1, through: 0, by: -1) {
            guard let day = cal.date(byAdding: .day, value: -offset, to: today), day >= earliest,
                  let end = cal.date(byAdding: .day, value: 1, to: day) else { continue }
            let entries = keywords.compactMap { k -> (volume: Int?, position: Int?)? in
                guard let snap = k.snapshots.filter({ $0.date < end }).max(by: { $0.date < $1.date }) else { return nil }
                return (k.volume, snap.position)
            }
            if !entries.isEmpty { out.append((day, Scoring.visibility(entries))) }
        }
        return out
    }
}

/// A keyword tracked for an app.
@Model
final class TrackedKeyword {
    var term: String
    var addedAt: Date
    var volume: Int?
    var difficulty: Int?
    var opportunity: Int?
    var resultCount: Int?
    var scoredAt: Date?
    var lastChecked: Date?
    var lastError: String?
    var competitorPositionsData: Data
    var app: TrackedApp?

    @Relationship(deleteRule: .cascade, inverse: \RankSnapshot.keyword)
    var snapshots: [RankSnapshot] = []

    init(term: String) {
        self.term = term
        addedAt = Date()
        competitorPositionsData = Data()
    }

    var sortedSnapshots: [RankSnapshot] { snapshots.sorted { $0.date < $1.date } }
    var latestSnapshot: RankSnapshot? { snapshots.max { $0.date < $1.date } }
    var currentPosition: Int? { latestSnapshot?.position }

    /// Positive = moved up since the previous check on an earlier day.
    var change: Int? {
        let sorted = sortedSnapshots
        guard let last = sorted.last else { return nil }
        let cal = Calendar.current
        guard let previous = sorted.last(where: { !cal.isDate($0.date, inSameDayAs: last.date) }) else { return nil }
        switch (previous.position, last.position) {
        case let (p?, c?): return p - c
        case (nil, _?): return 201 - (last.position ?? 201)
        case (_?, nil): return (previous.position ?? 201) - 201
        default: return 0
        }
    }

    var bestPosition: Int? { snapshots.compactMap(\.position).min() }

    /// The latest check from an earlier day than the newest one.
    var previousSnapshot: RankSnapshot? {
        let sorted = sortedSnapshots
        guard let last = sorted.last else { return nil }
        return sorted.last { !Calendar.current.isDate($0.date, inSameDayAs: last.date) }
    }

    /// Rank history as chart points (nil positions dropped).
    var rankPoints: [ChartPoint] {
        sortedSnapshots.compactMap { s in s.position.map { ChartPoint(date: s.date, value: Double($0)) } }
    }

    var competitorPositions: [Int: Int] {
        get {
            let raw = (try? JSONDecoder().decode([String: Int].self, from: competitorPositionsData)) ?? [:]
            return Dictionary(uniqueKeysWithValues: raw.compactMap { k, v in Int(k).map { ($0, v) } })
        }
        set {
            let raw = Dictionary(uniqueKeysWithValues: newValue.map { (String($0.key), $0.value) })
            competitorPositionsData = (try? JSONEncoder().encode(raw)) ?? Data()
        }
    }

    var needsScore: Bool {
        guard let scoredAt else { return true }
        return Date().timeIntervalSince(scoredAt) > Config.rescoreAfter
    }
}

/// One ranking check.
@Model
final class RankSnapshot {
    var date: Date
    var position: Int?
    var keyword: TrackedKeyword?

    init(date: Date, position: Int?) {
        self.date = date
        self.position = position
    }
}

enum ASOSchema {
    static let models: [any PersistentModel.Type] = [TrackedApp.self, TrackedKeyword.self, RankSnapshot.self]
}
