import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// How finely rank history is grouped.
public enum ChartBucket: String, Codable, Sendable {
    case hour, day, week
    /// "vs previous hour" etc.
    public var noun: String { rawValue }
}

/// Time window for top-chart rank history. Hourly windows plot every hourly sample;
/// longer windows group samples by day or week.
public enum ChartRange: String, CaseIterable, Codable, Sendable, Identifiable {
    case h24 = "24h", h48 = "48h", h72 = "72h", d7 = "7d", d30 = "30d", d90 = "90d", y1 = "1y"
    public var id: String { rawValue }

    /// Short label for pickers ("24H", "7D").
    public var title: String { rawValue.uppercased() }

    public var bucket: ChartBucket {
        switch self {
        case .h24, .h48, .h72, .d7: return .hour
        case .d30, .d90: return .day
        case .y1: return .week
        }
    }

    public var span: TimeInterval {
        switch self {
        case .h24: return 24 * 3600
        case .h48: return 48 * 3600
        case .h72: return 72 * 3600
        case .d7: return 7 * 86_400
        case .d30: return 30 * 86_400
        case .d90: return 90 * 86_400
        case .y1: return 365 * 86_400
        }
    }

    public var periodLabel: String {
        switch self {
        case .h24: return "last 24 hours"
        case .h48: return "last 48 hours"
        case .h72: return "last 72 hours"
        case .d7: return "last 7 days"
        case .d30: return "last 30 days"
        case .d90: return "last 90 days"
        case .y1: return "last 12 months"
        }
    }

    /// "Hourly", "Daily" or "Weekly" — the resolution of the points.
    public var resolutionTitle: String {
        switch bucket {
        case .hour: return "Hourly"
        case .day: return "Daily"
        case .week: return "Weekly"
        }
    }
}

extension ChartKind {
    /// Chart name used by the `aso-charts` service.
    public var serviceName: String { serviceName(for: .iphone) }

    /// "topfree", "topfreeipad", ...
    public func serviceName(for device: ChartDevice) -> String {
        let base: String
        switch self {
        case .topFree: base = "topfree"
        case .topPaid: base = "toppaid"
        case .topGrossing: base = "topgrossing"
        }
        return device == .ipad ? base + "ipad" : base
    }
}

/// One time bucket of an app's position in one chart scope.
public struct ChartRankPoint: Codable, Hashable, Sendable, Identifiable {
    public var t: Date
    /// 0 = overall chart, otherwise the category's genre id.
    public var genreId: Int
    public var best: Int
    public var average: Double
    public var latest: Int
    public var samples: Int
    public var id: String { "\(genreId)-\(t.timeIntervalSince1970)" }

    public init(t: Date, genreId: Int, best: Int, average: Double, latest: Int, samples: Int) {
        self.t = t; self.genreId = genreId; self.best = best; self.average = average; self.latest = latest; self.samples = samples
    }

    /// The rank plotted for a bucket: the latest sample for hourly, the average otherwise.
    public func value(for range: ChartRange) -> Double { range.bucket == .hour ? Double(latest) : average }
}

/// Rank history for one app in one chart (overall and its category).
public struct ChartRankHistory: Codable, Hashable, Sendable {
    public var range: ChartRange
    public var genreId: Int?
    public var watchingSince: Date?
    public var lastSampledAt: Date?
    public var points: [ChartRankPoint]

    public init(range: ChartRange, genreId: Int?, watchingSince: Date?, lastSampledAt: Date?, points: [ChartRankPoint]) {
        self.range = range; self.genreId = genreId; self.watchingSince = watchingSince; self.lastSampledAt = lastSampledAt; self.points = points
    }

    public var overall: [ChartRankPoint] { points.filter { $0.genreId == 0 }.sorted { $0.t < $1.t } }
    public var category: [ChartRankPoint] { points.filter { $0.genreId != 0 && $0.genreId == (genreId ?? $0.genreId) }.sorted { $0.t < $1.t } }

    public func series(category isCategory: Bool) -> [ChartRankPoint] { isCategory ? category : overall }

    /// Latest rank in the newest bucket.
    public func current(category isCategory: Bool) -> Int? { series(category: isCategory).last?.latest }

    /// Improvement versus the previous bucket (positive = moved up). Nil when there's no previous bucket.
    public func change(category isCategory: Bool) -> Int? {
        let s = series(category: isCategory)
        guard s.count >= 2 else { return nil }
        return s[s.count - 2].latest - s[s.count - 1].latest
    }

    /// Movement across the whole window: first bucket versus the latest (positive = moved up).
    public func windowChange(category isCategory: Bool) -> Int? {
        let s = series(category: isCategory)
        guard let first = s.first, let last = s.last, s.count >= 2 else { return nil }
        return first.latest - last.latest
    }

    public func best(category isCategory: Bool) -> Int? { series(category: isCategory).map(\.best).min() }

    /// Was the app sampled recently but missing from the chart? (Only meaningful when sampling has happened.)
    public func isUnranked(category isCategory: Bool) -> Bool { lastSampledAt != nil && series(category: isCategory).isEmpty }

    static func parseDate(_ raw: String) -> Date? {
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        if let d = plain.date(from: raw) { return d }
        // Postgres sends microseconds ("…14.575109+00:00"); trim to milliseconds.
        let frac = ISO8601DateFormatter()
        frac.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let dot = raw.firstIndex(of: "."), let zone = raw[dot...].firstIndex(where: { $0 == "+" || $0 == "-" || $0 == "Z" }) {
            let digits = raw[raw.index(after: dot)..<zone].prefix(3)
            return frac.date(from: String(raw[..<dot]) + "." + digits + raw[zone...])
        }
        return frac.date(from: raw)
    }

    public static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .custom { decoder in
            let c = try decoder.singleValueContainer()
            let raw = try c.decode(String.self)
            guard let date = parseDate(raw) else {
                throw DecodingError.dataCorruptedError(in: c, debugDescription: "Bad date \(raw)")
            }
            return date
        }
        return d
    }()
}

/// Client for the `aso-charts` edge function, which samples Apple's top charts
/// hourly on the server (Apple publishes no chart history).
public struct ChartRankClient: Sendable {
    public struct WatchedApp: Codable, Hashable, Sendable {
        public var appId: Int
        public var country: String
        public var genreId: Int
        public init(appId: Int, country: String, genreId: Int) { self.appId = appId; self.country = country; self.genreId = genreId }
    }

    public enum ChartError: LocalizedError {
        case server(String)
        public var errorDescription: String? { if case let .server(m) = self { return m }; return nil }
    }

    public var endpoint: URL
    public var anonKey: String
    var session: URLSession

    public init(endpoint: URL, anonKey: String, session: URLSession = .shared) {
        self.endpoint = endpoint; self.anonKey = anonKey; self.session = session
    }

    struct WatchBody: Encodable { var action = "watch"; var apps: [WatchedApp] }
    struct HistoryBody: Encodable { var action = "history"; var appId: Int; var country: String; var chart: String; var range: String; var genreId: Int? }
    struct Reply: Decodable {
        var ok: Bool
        var error: String?
        var genreId: Int?
        var watchingSince: Date?
        var lastSampledAt: Date?
        var points: [ChartRankPoint]?
    }

    public func makeRequest<Body: Encodable>(_ body: Body) throws -> URLRequest {
        var request = URLRequest(url: endpoint, timeoutInterval: 45)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(anonKey)", forHTTPHeaderField: "Authorization")
        request.setValue(anonKey, forHTTPHeaderField: "apikey")
        request.httpBody = try JSONEncoder().encode(body)
        return request
    }

    private func send<Body: Encodable>(_ body: Body) async throws -> Reply {
        let (data, response) = try await session.data(for: try makeRequest(body))
        let status = (response as? HTTPURLResponse)?.statusCode ?? 200
        let reply = try? ChartRankHistory.decoder.decode(Reply.self, from: data)
        guard let reply, reply.ok, (200..<300).contains(status) else {
            throw ChartError.server(reply?.error ?? "Chart history is unavailable right now (HTTP \(status)).")
        }
        return reply
    }

    /// Starts hourly sampling for these apps (and takes a first sample now).
    public func watch(_ apps: [WatchedApp]) async throws {
        guard !apps.isEmpty else { return }
        _ = try await send(WatchBody(apps: Array(apps.prefix(50))))
    }

    public func history(appId: Int, country: String, chart: ChartKind, device: ChartDevice = .iphone, range: ChartRange,
                        genreId: Int?) async throws -> ChartRankHistory {
        let r = try await send(HistoryBody(appId: appId, country: country, chart: chart.serviceName(for: device), range: range.rawValue, genreId: genreId))
        return Self.history(from: r, range: range)
    }

    struct ChartBody: Encodable { var action = "chart"; var country: String; var chart: String; var genreId: Int? }

    /// The latest recorded chart (app ids in rank order, to #200 for Top Free) and when it was read.
    /// Empty when the storefront or chart isn't recorded.
    public func chart(country: String, kind: ChartKind, device: ChartDevice = .iphone, genreId: Int? = nil) async throws -> (ids: [Int], at: Date?) {
        var request = try makeRequest(ChartBody(country: country, chart: kind.serviceName(for: device), genreId: genreId))
        request.timeoutInterval = 20
        let (data, _) = try await session.data(for: request)
        return try Self.decodeChart(data)
    }

    /// Decodes a raw `chart` reply (exposed for tests).
    public static func decodeChart(_ data: Data) throws -> (ids: [Int], at: Date?) {
        struct ChartReply: Decodable { var ok: Bool; var error: String?; var ids: [Int]?; var at: Date? }
        let r = try ChartRankHistory.decoder.decode(ChartReply.self, from: data)
        guard r.ok else { throw ChartError.server(r.error ?? "Chart is unavailable right now.") }
        return (r.ids ?? [], r.at)
    }

    static func history(from r: Reply, range: ChartRange) -> ChartRankHistory {
        ChartRankHistory(range: range, genreId: r.genreId, watchingSince: r.watchingSince, lastSampledAt: r.lastSampledAt, points: r.points ?? [])
    }

    struct WhereBody: Encodable { var action = "where"; var appIds: [Int]; var genreIds: [String: Int] }

    /// Each app's position right now in every recorded storefront (from the latest hourly samples).
    public func whereRanked(appIds: [Int], genreIds: [Int: Int] = [:]) async throws -> [Int: [String: CountryRanks]] {
        guard !appIds.isEmpty else { return [:] }
        var request = try makeRequest(WhereBody(appIds: Array(appIds.prefix(12)), genreIds: Dictionary(uniqueKeysWithValues: genreIds.map { (String($0.key), $0.value) })))
        request.timeoutInterval = 30
        let (data, _) = try await session.data(for: request)
        return try Self.decodeWhere(data)
    }

    /// Decodes a raw `where` reply (exposed for tests).
    public static func decodeWhere(_ data: Data) throws -> [Int: [String: CountryRanks]] {
        struct WhereReply: Decodable { var ok: Bool; var error: String?; var apps: [String: [String: CountryRanks]]? }
        let r = try JSONDecoder().decode(WhereReply.self, from: data)
        guard r.ok, let apps = r.apps else { throw ChartError.server(r.error ?? "Rankings are unavailable right now.") }
        var out: [Int: [String: CountryRanks]] = [:]
        for (k, v) in apps { if let id = Int(k) { out[id] = v } }
        return out
    }

    /// Decodes a raw `history` reply (exposed for tests).
    public static func decodeHistory(_ data: Data, range: ChartRange) throws -> ChartRankHistory {
        let r = try ChartRankHistory.decoder.decode(Reply.self, from: data)
        guard r.ok else { throw ChartError.server(r.error ?? "Chart history failed.") }
        return history(from: r, range: range)
    }
}

/// An app's top-chart positions in one country right now.
public struct CountryRanks: Codable, Hashable, Sendable {
    public struct Category: Codable, Hashable, Sendable {
        public var topfree: Int?
        public var toppaid: Int?
        public var topgrossing: Int?
    }
    public var topfree: Int?
    public var toppaid: Int?
    public var topgrossing: Int?
    public var topfreeipad: Int?
    public var toppaidipad: Int?
    public var topgrossingipad: Int?
    public var category: Category?

    public init(topfree: Int? = nil, toppaid: Int? = nil, topgrossing: Int? = nil, category: Category? = nil,
                topfreeipad: Int? = nil, toppaidipad: Int? = nil, topgrossingipad: Int? = nil) {
        self.topfree = topfree; self.toppaid = toppaid; self.topgrossing = topgrossing; self.category = category
        self.topfreeipad = topfreeipad; self.toppaidipad = toppaidipad; self.topgrossingipad = topgrossingipad
    }

    /// Position in the iPad chart of this kind.
    public func ipadRank(_ kind: ChartKind) -> Int? {
        switch kind {
        case .topFree: return topfreeipad
        case .topPaid: return toppaidipad
        case .topGrossing: return topgrossingipad
        }
    }

    public func rank(_ kind: ChartKind) -> Int? {
        switch kind {
        case .topFree: return topfree
        case .topPaid: return toppaid
        case .topGrossing: return topgrossing
        }
    }
    /// The first chart the app is in, free before paid before grossing.
    public var headline: (kind: ChartKind, rank: Int)? {
        for k in [ChartKind.topFree, .topPaid, .topGrossing] { if let r = rank(k) { return (k, r) } }
        return nil
    }
}
