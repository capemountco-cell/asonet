import Foundation

/// Time resolution for top-chart rank history.
public enum ChartRange: String, CaseIterable, Codable, Sendable, Identifiable {
    case hour, day, week
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .hour: return "Hourly"
        case .day: return "Daily"
        case .week: return "Weekly"
        }
    }
    /// How far back the server returns data.
    public var span: TimeInterval {
        switch self {
        case .hour: return 48 * 3600
        case .day: return 30 * 86_400
        case .week: return 26 * 7 * 86_400
        }
    }
    public var periodLabel: String {
        switch self {
        case .hour: return "last 48 hours"
        case .day: return "last 30 days"
        case .week: return "last 26 weeks"
        }
    }
}

extension ChartKind {
    /// Chart name used by the `aso-charts` service.
    public var serviceName: String {
        switch self {
        case .topFree: return "topfree"
        case .topPaid: return "toppaid"
        case .topGrossing: return "topgrossing"
        }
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
    public func value(for range: ChartRange) -> Double { range == .hour ? Double(latest) : average }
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

    public func history(appId: Int, country: String, chart: ChartKind, range: ChartRange, genreId: Int?) async throws -> ChartRankHistory {
        let r = try await send(HistoryBody(appId: appId, country: country, chart: chart.serviceName, range: range.rawValue, genreId: genreId))
        return Self.history(from: r, range: range)
    }

    static func history(from r: Reply, range: ChartRange) -> ChartRankHistory {
        ChartRankHistory(range: range, genreId: r.genreId, watchingSince: r.watchingSince, lastSampledAt: r.lastSampledAt, points: r.points ?? [])
    }

    /// Decodes a raw `history` reply (exposed for tests).
    public static func decodeHistory(_ data: Data, range: ChartRange) throws -> ChartRankHistory {
        let r = try ChartRankHistory.decoder.decode(Reply.self, from: data)
        guard r.ok else { throw ChartError.server(r.error ?? "Chart history failed.") }
        return history(from: r, range: range)
    }
}
