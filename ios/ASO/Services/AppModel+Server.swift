import Foundation
import SwiftData
import ASOKit

/// Server-backed data shared by every screen: where apps chart in each country,
/// rank histories for any app (so they can be overlaid), and keyword ranks plus
/// Google Trends from SerpApi / SearchApi. Paid API keys stay in Supabase.
extension AppModel {
    var keywordClient: KeywordServerClient {
        KeywordServerClient(endpoint: Config.keywordsEndpoint, anonKey: Config.supabasePublishableKey)
    }

    var metaClient: MetaHistoryClient {
        MetaHistoryClient(endpoint: Config.metaEndpoint, anonKey: Config.supabasePublishableKey)
    }

    var seoClient: AppSEOClient {
        AppSEOClient(endpoint: Config.seoEndpoint, anonKey: Config.supabasePublishableKey)
    }

    /// True once the server reports a SerpApi or SearchApi key.
    var hasKeywordKey: Bool { keywordStatus?.hasKey == true }

    // MARK: Charts in every country

    /// Loads current chart positions in all 174 storefronts for these apps (12 per request).
    func loadCountryRanks(_ apps: [(id: Int, genreId: Int?)]) async {
        activeLoads += 1
        defer { activeLoads -= 1 }
        let unique = Dictionary(apps.map { ($0.id, $0.genreId) }, uniquingKeysWith: { a, b in a ?? b })
        let ids = Array(unique.keys).sorted()
        for start in stride(from: 0, to: ids.count, by: 12) {
            let chunk = Array(ids[start..<min(start + 12, ids.count)])
            var genres: [Int: Int] = [:]
            for id in chunk { if let g = unique[id] ?? nil { genres[id] = g } }
            if let found = try? await chartClient.whereRanked(appIds: chunk, genreIds: genres) {
                for id in chunk { countryRanks[id] = found[id] ?? [:] }
            }
        }
    }

    func loadCountryRanks(for apps: [TrackedApp]) async {
        var list = apps.map { (id: $0.appId, genreId: $0.genreId) }
        for app in apps { list += app.competitors.map { (id: $0.id, genreId: app.genreId) } }
        await loadCountryRanks(list)
    }

    /// The app's best chart position in one storefront, as (chart, rank).
    func headline(_ appId: Int, country: String) -> (kind: ChartKind, rank: Int)? {
        countryRanks[appId]?[country]?.headline
    }

    /// Number of storefronts where the app is in any top-100 chart.
    func chartingCountries(_ appId: Int) -> Int? {
        countryRanks[appId].map { $0.values.filter { $0.headline != nil }.count }
    }

    // MARK: Rank history for any app

    static func overlayKey(_ appId: Int, _ country: String, _ kind: ChartKind, _ range: ChartRange) -> String {
        "\(appId)-\(country)-\(kind.rawValue)-\(range.rawValue)"
    }

    func cachedOverlay(_ appId: Int, country: String, kind: ChartKind, range: ChartRange) -> ChartRankHistory? {
        overlayHistories[Self.overlayKey(appId, country, kind, range) + "-\(chartDevice.rawValue)"]
    }

    /// Chart history for any app. Registers its category with the recorder first so
    /// category ranks start filling in; overall ranks exist for every charting app.
    @discardableResult
    func loadOverlay(_ appId: Int, country: String, kind: ChartKind, range: ChartRange, genreId: Int?) async throws -> ChartRankHistory {
        activeLoads += 1
        defer { activeLoads -= 1 }
        if let genreId {
            try? await chartClient.watch([.init(appId: appId, country: country, genreId: genreId)])
        }
        let device = chartDevice
        let h = try await chartClient.history(appId: appId, country: country, chart: kind, device: device, range: range, genreId: genreId)
        overlayHistories[Self.overlayKey(appId, country, kind, range) + "-\(device.rawValue)"] = h
        return h
    }

    // MARK: Keywords (SerpApi / SearchApi)

    func loadKeywordStatus() async {
        if let s = try? await keywordClient.status() { keywordStatus = s }
    }

    static func termKey(_ term: String, _ country: String) -> String {
        "\(TextNormalizer.normalize(term))|\(country)"
    }

    func serverCheck(_ term: String, country: String) -> KeywordServerClient.Check? {
        serverChecks[Self.termKey(term, country)]
    }

    /// Asks the server where these apps rank for a search (reuses a check from the last 12 hours).
    @discardableResult
    func checkOnServer(_ term: String, country: String, appIds: [Int], fresh: Bool = false) async throws -> KeywordServerClient.Check {
        activeLoads += 1
        defer { activeLoads -= 1 }
        let c = try await keywordClient.check(term, country: country, appIds: appIds, fresh: fresh)
        serverChecks[Self.termKey(term, country)] = c
        return c
    }

    /// Checks one tracked keyword on the server and stores the result in its history.
    @discardableResult
    func checkOnServer(_ keyword: TrackedKeyword, in app: TrackedApp) async throws -> KeywordServerClient.Check {
        let rivals = app.competitors.map(\.id)
        let c = try await checkOnServer(keyword.term, country: app.country, appIds: [app.appId] + rivals)
        var positions: [Int: Int] = [:]
        for id in rivals { if let p = c.position(of: id) { positions[id] = p } }
        record(position: c.position(of: app.appId), competitors: positions, resultCount: c.total, for: keyword, at: c.checkedAt)
        return c
    }

    /// Server rank history for one app and search, oldest first.
    func keywordHistory(_ term: String, country: String, appId: Int, days: Int) async throws -> [KeywordServerClient.HistoryPoint] {
        activeLoads += 1
        defer { activeLoads -= 1 }
        return try await keywordClient.history(term, country: country, appId: appId, days: days)
    }

    static func trendsKey(_ term: String, _ country: String, _ range: String) -> String {
        "\(termKey(term, country))|\(range)"
    }

    func cachedTrends(_ term: String, country: String, range: String = "90d") -> KeywordServerClient.Trends? {
        trends[Self.trendsKey(term, country, range)]
    }

    /// Google Trends interest (0–100) for a search. The server caches it for days.
    @discardableResult
    func loadTrends(_ term: String, country: String, range: String = "90d") async throws -> KeywordServerClient.Trends {
        activeLoads += 1
        defer { activeLoads -= 1 }
        let t = try await keywordClient.trends(term, country: country, range: range)
        trends[Self.trendsKey(term, country, range)] = t
        return t
    }

    func cachedVisibility(_ app: TrackedApp) -> KeywordServerClient.Visibility? {
        visibility["\(app.appId)|\(app.country)"]
    }

    /// Visibility score: each keyword's search interest weighted by where the app ranks.
    @discardableResult
    func loadVisibility(_ app: TrackedApp) async throws -> KeywordServerClient.Visibility {
        activeLoads += 1
        defer { activeLoads -= 1 }
        let v = try await keywordClient.visibility(appId: app.appId, country: app.country, terms: app.sortedKeywords.map(\.term))
        visibility["\(app.appId)|\(app.country)"] = v
        return v
    }

    /// Plain-words reason a keyword call failed.
    static func keywordMessage(_ error: Error) -> String {
        switch error as? KeywordServerClient.KeywordError {
        case .noKeys?: return "Add a SerpApi or SearchApi key to the server to see search ranks for any app and Google Trends."
        case .dailyLimit?: return "Today's keyword checks are used up. They reset at midnight UTC."
        default: return error.localizedDescription
        }
    }
}

extension Error {
    /// True for a request that was cancelled because the screen moved on (a new
    /// chart, range or country was picked). These are never shown as errors.
    var isCancellation: Bool {
        if self is CancellationError { return true }
        if let u = self as? URLError, u.code == .cancelled { return true }
        let ns = self as NSError
        return ns.domain == NSURLErrorDomain && ns.code == NSURLErrorCancelled
    }
}
