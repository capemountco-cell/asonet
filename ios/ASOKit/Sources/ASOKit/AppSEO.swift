import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// App Store search data for one app from DataForSEO, through the `aso-seo` edge function:
/// the keywords it ranks for with their monthly search volume, how many of them it ranks for by
/// position band, and the apps that rank for the most of the same keywords. DataForSEO covers the
/// US App Store only and refreshes weekly. Its login stays in Supabase; the app never sees it.
public struct AppSEO: Codable, Hashable, Sendable {
    public var country: String
    public var at: Date?
    public var cached: Bool?
    public var metrics: Metrics?
    public var keywords: [Keyword]
    public var competitors: [Competitor]

    public struct Metrics: Codable, Hashable, Sendable {
        public var pos1: Int
        public var pos2to3: Int
        public var pos4to10: Int
        public var pos11to100: Int
        public var keywords: Int
        public var searchVolume: Int

        /// Keywords where the app shows in the top 10.
        public var top10: Int { pos1 + pos2to3 + pos4to10 }
    }

    public struct Keyword: Codable, Hashable, Sendable, Identifiable {
        public var keyword: String
        public var volume: Int?
        public var rank: Int?
        public var id: String { keyword }
    }

    public struct Competitor: Codable, Hashable, Sendable, Identifiable {
        public var appId: Int
        public var sharedKeywords: Int
        public var avgPosition: Double?
        public var keywords: Int
        public var searchVolume: Int
        public var id: Int { appId }
    }

    /// Volume of the keywords the app ranks in the top 10 for: a rough measure of how much search it can see.
    public var top10Volume: Int {
        keywords.filter { ($0.rank ?? .max) <= 10 }.reduce(0) { $0 + ($1.volume ?? 0) }
    }
}

public enum AppSEOError: Error, Equatable, LocalizedError {
    /// The DataForSEO account is out of credit.
    case noCredit
    case server(String)

    public var errorDescription: String? {
        switch self {
        case .noCredit: "SEO data is paused until the DataForSEO account is topped up."
        case .server(let m): m
        }
    }
}

public struct AppSEOClient: Sendable {
    public var endpoint: URL
    public var anonKey: String
    var session: URLSession

    public init(endpoint: URL, anonKey: String, session: URLSession = .shared) {
        self.endpoint = endpoint; self.anonKey = anonKey; self.session = session
    }

    public func app(_ appId: Int) async throws -> AppSEO {
        var request = URLRequest(url: endpoint, timeoutInterval: 90)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(anonKey)", forHTTPHeaderField: "Authorization")
        request.setValue(anonKey, forHTTPHeaderField: "apikey")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["action": "app", "appId": appId])
        let (data, response) = try await session.data(for: request)
        return try Self.decode(data, status: (response as? HTTPURLResponse)?.statusCode ?? 200)
    }

    public static func decode(_ data: Data, status: Int) throws -> AppSEO {
        struct Reply: Decodable { var code: String?; var error: String? }
        if !(200..<300).contains(status) {
            let r = try? JSONDecoder().decode(Reply.self, from: data)
            if r?.code == "no_credit" { throw AppSEOError.noCredit }
            throw AppSEOError.server(r?.error ?? "HTTP \(status)")
        }
        return try ChartRankHistory.decoder.decode(AppSEO.self, from: data)
    }
}
