import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

public enum AppStoreError: LocalizedError, Equatable {
    case badStatus(Int)
    case emptyResponse
    case notFound

    public var errorDescription: String? {
        switch self {
        case let .badStatus(code):
            return code == 403 || code == 429
                ? "The App Store is rate-limiting requests. Wait a minute and try again."
                : "The App Store returned an error (\(code)). Try again shortly."
        case .emptyResponse: return "The App Store sent an empty response. Try again shortly."
        case .notFound: return "That app wasn't found in this country's App Store."
        }
    }
}

/// Result of a full keyword analysis.
public struct KeywordAnalysis: Sendable, Hashable {
    public var keyword: String
    public var country: String
    public var score: KeywordScore
    public var suggest: SuggestReach
    public var topResults: [StoreApp]
    public var relatedSearches: [String]
    public var analyzedAt: Date
}

/// Talks to Apple's public, key-less App Store endpoints.
/// Requests to each host are spaced out to stay below Apple's rate limits.
public actor AppStoreClient {
    public static let shared = AppStoreClient()

    private let session: URLSession
    private var lastRequest: [String: Date] = [:]
    private let minInterval: TimeInterval
    private var hintCache: [String: [String]] = [:]

    /// Apple's Search API allows roughly 20 calls a minute per IP.
    private let hostIntervals: [String: TimeInterval]

    public init(session: URLSession = .shared, minInterval: TimeInterval = 0.3, searchInterval: TimeInterval = 3.0) {
        self.session = session
        self.minInterval = minInterval
        self.hostIntervals = ["itunes.apple.com": searchInterval]
    }

    // MARK: Low level

    private func throttle(host: String) async {
        if let last = lastRequest[host] {
            let wait = (hostIntervals[host] ?? minInterval) - Date().timeIntervalSince(last)
            if wait > 0 { try? await Task.sleep(nanoseconds: UInt64(wait * 1_000_000_000)) }
        }
        lastRequest[host] = Date()
    }

    private func fetch(_ url: URL, headers: [String: String] = [:], attempts: Int = 3) async throws -> Data {
        var lastError: Error = AppStoreError.emptyResponse
        for attempt in 0..<attempts {
            await throttle(host: url.host ?? "")
            var request = URLRequest(url: url, timeoutInterval: 20)
            request.setValue("application/json, text/xml, */*", forHTTPHeaderField: "Accept")
            for (k, v) in headers { request.setValue(v, forHTTPHeaderField: k) }
            do {
                let (data, response) = try await session.data(for: request)
                let status = (response as? HTTPURLResponse)?.statusCode ?? 200
                if status == 404 { throw AppStoreError.notFound }
                guard (200..<300).contains(status) else { throw AppStoreError.badStatus(status) }
                guard !data.isEmpty else { throw AppStoreError.emptyResponse }
                return data
            } catch AppStoreError.notFound {
                throw AppStoreError.notFound
            } catch {
                lastError = error
                if attempt < attempts - 1 {
                    let limited = (error as? AppStoreError).map { $0 == .badStatus(403) || $0 == .badStatus(429) } ?? false
                    let backoff = pow(2.0, Double(attempt)) * (limited ? 8 : 0.8)
                    try? await Task.sleep(nanoseconds: UInt64(backoff * 1_000_000_000))
                }
            }
        }
        throw lastError
    }

    private func url(_ base: String, _ items: [String: String]) -> URL {
        var c = URLComponents(string: base)!
        c.queryItems = items.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
        return c.url!
    }

    // MARK: Endpoints

    /// App Store search results in ranking order (up to 200).
    public func search(_ term: String, country: String, limit: Int = 200) async throws -> [StoreApp] {
        let u = url("https://itunes.apple.com/search", [
            "term": term, "country": country, "entity": "software", "limit": String(min(max(limit, 1), 200)),
        ])
        return try AppStoreParsing.apps(fromSearch: try await fetch(u))
    }

    public func lookup(id: Int, country: String) async throws -> StoreApp {
        let u = url("https://itunes.apple.com/lookup", ["id": String(id), "country": country, "entity": "software"])
        guard let app = try AppStoreParsing.apps(fromSearch: try await fetch(u)).first else { throw AppStoreError.notFound }
        return app
    }

    public func lookup(ids: [Int], country: String) async throws -> [StoreApp] {
        guard !ids.isEmpty else { return [] }
        let u = url("https://itunes.apple.com/lookup", ["id": ids.map(String.init).joined(separator: ","), "country": country])
        return try AppStoreParsing.apps(fromSearch: try await fetch(u))
    }

    /// Apple search autocomplete suggestions for a prefix.
    public func hints(_ term: String, country: String) async throws -> [String] {
        let key = "\(country)|\(term.lowercased())"
        if let cached = hintCache[key] { return cached }
        // Without Apple's storefront id the endpoint would answer for another country; report it as unavailable.
        guard let store = Storefront.all.first(where: { $0.code == country.lowercased() }), store.hasSearchSuggestions else {
            throw AppStoreError.emptyResponse
        }
        let u = url("https://search.itunes.apple.com/WebObjects/MZSearchHints.woa/wa/hints", [
            "clientApplication": "Software", "term": term,
        ])
        let data = try await fetch(u, headers: ["X-Apple-Store-Front": "\(store.storefrontId)-1,29"], attempts: 2)
        let hints = try AppStoreParsing.hints(fromPlist: data)
        hintCache[key] = hints
        return hints
    }

    /// Finds the shortest prefix at which autocomplete offers the keyword.
    public func suggestReach(_ keyword: String, country: String) async -> SuggestReach {
        let prefixes = Scoring.probePrefixes(for: keyword)
        let full = keyword.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        var reachedAny = false
        for prefix in prefixes {
            guard let hints = try? await hints(prefix, country: country) else { continue }
            reachedAny = true
            if let position = Scoring.hintPosition(hints, keyword: keyword) {
                return prefix == full && prefix.count > Scoring.prefixProbeCap
                    ? .listed(position: position)
                    : .hit(prefixLength: prefix.count, position: position)
            }
        }
        return reachedAny ? .absent : .unavailable
    }

    /// Chart feed URL. With a category, Apple returns that category's own ranking (1…limit).
    public nonisolated static func chartURL(_ kind: ChartKind, country: String, limit: Int = 100, categoryId: Int? = nil,
                                            device: ChartDevice = .iphone) -> URL {
        let genre = categoryId.map { "/genre=\($0)" } ?? ""
        return URL(string: "https://itunes.apple.com/\(country)/rss/\(kind.feedName(for: device))/limit=\(min(max(limit, 1), 200))\(genre)/json")!
    }

    public func topChart(_ kind: ChartKind, country: String, limit: Int = 100, categoryId: Int? = nil,
                         device: ChartDevice = .iphone) async throws -> [ChartEntry] {
        try AppStoreParsing.chart(fromRSS: try await fetch(Self.chartURL(kind, country: country, limit: limit, categoryId: categoryId, device: device)))
    }

    /// Chart entries for app ids in rank order (as the chart service stores them), filled in from
    /// Apple's lookup 100 at a time. Apps the lookup no longer knows are skipped; ranks stay as listed.
    public func chartEntries(ids: [Int], country: String) async throws -> [ChartEntry] {
        var apps: [Int: StoreApp] = [:]
        for start in stride(from: 0, to: ids.count, by: 100) {
            let chunk = Array(ids[start..<min(start + 100, ids.count)])
            for app in try await lookup(ids: chunk, country: country) { apps[app.id] = app }
        }
        return ChartEntry.ranked(ids: ids, apps: apps)
    }

    public func reviews(appId: Int, country: String, page: Int = 1) async throws -> [AppReview] {
        let u = URL(string: "https://itunes.apple.com/\(country)/rss/customerreviews/page=\(page)/id=\(appId)/sortby=mostrecent/json")!
        return try AppStoreParsing.reviews(fromRSS: try await fetch(u))
    }

    /// Full keyword analysis: SERP, autocomplete reach, related searches and scores.
    public func analyze(_ keyword: String, country: String) async throws -> KeywordAnalysis {
        let term = keyword.trimmingCharacters(in: .whitespacesAndNewlines)
        let results = try await search(term, country: country)
        let reach = await suggestReach(term, country: country)
        let related = ((try? await hints(term, country: country)) ?? [])
            .filter { TextNormalizer.normalize($0) != TextNormalizer.normalize(term) }
        let stats = KeywordStats(keyword: term, resultCount: results.count, top10: Array(results.prefix(10)), suggest: reach)
        return KeywordAnalysis(keyword: term, country: country, score: Scoring.score(stats), suggest: reach,
                               topResults: Array(results.prefix(25)), relatedSearches: related, analyzedAt: Date())
    }
}
