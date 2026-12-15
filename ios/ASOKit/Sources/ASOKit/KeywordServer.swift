import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Client for the `aso-keywords` edge function: App Store search ranks (top 200, iPhone) and
/// Google Trends interest, read through SerpApi with SearchApi as fallback. The provider keys live
/// in the function's secrets, never in the app.
public struct KeywordServerClient: Sendable {
    public struct Status: Codable, Hashable, Sendable {
        public var serpapi: Bool
        public var searchapi: Bool
        public var usedToday: Int
        public var dailyLimit: Int
        public var hasKey: Bool { serpapi || searchapi }
    }

    public struct Hit: Codable, Hashable, Sendable, Identifiable {
        public var id: Int
        public var title: String
        public var developer: String
        public var icon: String
        public var rating: Double?
        public var ratings: Int?
    }

    public struct Check: Codable, Hashable, Sendable {
        public var term: String
        public var country: String
        public var provider: String
        public var checkedAt: Date
        public var cached: Bool
        public var total: Int
        public var positions: [String: Int?]
        public var top: [Hit]
        public func position(of appId: Int) -> Int? { positions[String(appId)] ?? nil }
    }

    public struct HistoryPoint: Codable, Hashable, Sendable {
        public var at: Date
        public var position: Int?
    }

    public struct TrendPoint: Codable, Hashable, Sendable {
        /// Unix seconds.
        public var t: Double
        /// Google Trends interest, 0–100.
        public var v: Double
        public var date: Date { Date(timeIntervalSince1970: t) }
    }

    public struct Trends: Codable, Hashable, Sendable {
        public var term: String
        /// What Google Trends was asked: the term plus "app" ("shop app"), for app-search intent.
        public var query: String?
        public var range: String
        public var points: [TrendPoint]
        public var interest: Double?
    }

    public struct Visibility: Codable, Hashable, Sendable {
        public struct Keyword: Codable, Hashable, Sendable {
            public var term: String
            public var position: Int?
            public var checked: Bool
            public var interest: Double?
        }
        public struct Day: Codable, Hashable, Sendable {
            public var day: String
            public var score: Double
        }
        public var score: Double
        public var keywords: [Keyword]
        public var series: [Day]
    }

    public enum KeywordError: LocalizedError, Equatable {
        case noKeys, dailyLimit, server(String)
        public var errorDescription: String? {
            switch self {
            case .noKeys: return "Keyword ranks need a SerpApi or SearchApi key on the server."
            case .dailyLimit: return "Today's keyword checks are used up. They start again tomorrow."
            case let .server(m): return m
            }
        }
    }

    public var endpoint: URL
    public var anonKey: String
    var session: URLSession

    public init(endpoint: URL, anonKey: String, session: URLSession = .shared) {
        self.endpoint = endpoint; self.anonKey = anonKey; self.session = session
    }

    private struct ErrorReply: Decodable { var error: String? }

    private func send<T: Decodable>(_ body: [String: Any], as: T.Type) async throws -> T {
        var request = URLRequest(url: endpoint, timeoutInterval: 60)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(anonKey)", forHTTPHeaderField: "Authorization")
        request.setValue(anonKey, forHTTPHeaderField: "apikey")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await session.data(for: request)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 200
        return try Self.decode(data, status: status, as: T.self)
    }

    /// Decodes a reply, turning the server's error messages into `KeywordError` (exposed for tests).
    public static func decode<T: Decodable>(_ data: Data, status: Int = 200, as: T.Type) throws -> T {
        if !(200..<300).contains(status) {
            let message = (try? JSONDecoder().decode(ErrorReply.self, from: data))?.error ?? "HTTP \(status)"
            if message == "no_keys" { throw KeywordError.noKeys }
            if message == "daily_limit" { throw KeywordError.dailyLimit }
            throw KeywordError.server(message)
        }
        return try ChartRankHistory.decoder.decode(T.self, from: data)
    }

    public func status() async throws -> Status { try await send(["action": "status"], as: Status.self) }

    public func check(_ term: String, country: String, appIds: [Int], fresh: Bool = false) async throws -> Check {
        try await send(["action": "check", "term": term, "country": country, "appIds": appIds, "fresh": fresh], as: Check.self)
    }

    public func history(_ term: String, country: String, appId: Int, days: Int = 90) async throws -> [HistoryPoint] {
        struct R: Decodable { var points: [HistoryPoint] }
        return try await send(["action": "history", "term": term, "country": country, "appId": appId, "days": days], as: R.self).points
    }

    public func trends(_ term: String, country: String, range: String = "90d") async throws -> Trends {
        try await send(["action": "trends", "term": term, "country": country, "range": range], as: Trends.self)
    }

    public func visibility(appId: Int, country: String, terms: [String], days: Int = 30) async throws -> Visibility {
        try await send(["action": "visibility", "appId": appId, "country": country, "terms": terms, "days": days], as: Visibility.self)
    }
}
