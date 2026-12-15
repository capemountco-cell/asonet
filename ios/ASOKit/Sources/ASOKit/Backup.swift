import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Portable snapshot of everything the user tracks. Stored on-device in SwiftData
/// and backed up to the ASO cloud endpoint (Supabase edge function).
public struct WorkspaceBackup: Codable, Equatable, Sendable {
    public static let currentVersion = 1

    public struct Snapshot: Codable, Equatable, Sendable {
        public var date: Date
        public var position: Int?
        public init(date: Date, position: Int?) { self.date = date; self.position = position }
    }

    public struct Keyword: Codable, Equatable, Sendable {
        public var term: String
        public var addedAt: Date
        public var volume: Int?
        public var difficulty: Int?
        public var opportunity: Int?
        public var resultCount: Int?
        public var competitorPositions: [String: Int]
        public var snapshots: [Snapshot]
        public init(term: String, addedAt: Date, volume: Int?, difficulty: Int?, opportunity: Int?, resultCount: Int?, competitorPositions: [String: Int], snapshots: [Snapshot]) {
            self.term = term; self.addedAt = addedAt; self.volume = volume; self.difficulty = difficulty
            self.opportunity = opportunity; self.resultCount = resultCount; self.competitorPositions = competitorPositions; self.snapshots = snapshots
        }
    }

    public struct App: Codable, Equatable, Sendable {
        public var appId: Int
        public var country: String
        public var name: String
        public var developer: String
        public var iconURL: String?
        public var addedAt: Date
        public var competitorIds: [Int]
        public var draftTitle: String
        public var draftSubtitle: String
        public var draftKeywords: String
        public var keywords: [Keyword]
        public init(appId: Int, country: String, name: String, developer: String, iconURL: String?, addedAt: Date, competitorIds: [Int], draftTitle: String, draftSubtitle: String, draftKeywords: String, keywords: [Keyword]) {
            self.appId = appId; self.country = country; self.name = name; self.developer = developer; self.iconURL = iconURL
            self.addedAt = addedAt; self.competitorIds = competitorIds; self.draftTitle = draftTitle
            self.draftSubtitle = draftSubtitle; self.draftKeywords = draftKeywords; self.keywords = keywords
        }
    }

    public var version: Int
    public var exportedAt: Date
    public var apps: [App]
    /// Saved Compare screens. Optional so older backups (and older app builds) still decode.
    public var compareViews: [SavedCompareView]?
    /// Pinned apps as "appId|country", first pinned first. Optional for older backups.
    public var pinnedApps: [String]?

    public init(version: Int = WorkspaceBackup.currentVersion, exportedAt: Date = Date(), apps: [App],
                compareViews: [SavedCompareView]? = nil, pinnedApps: [String]? = nil) {
        self.version = version; self.exportedAt = exportedAt; self.apps = apps
        self.compareViews = compareViews; self.pinnedApps = pinnedApps
    }

    public static let encoder: JSONEncoder = {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.sortedKeys]
        return e
    }()

    public static let decoder: JSONDecoder = {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }()

    public func encoded() throws -> Data { try Self.encoder.encode(self) }
    public static func decode(_ data: Data) throws -> WorkspaceBackup { try decoder.decode(WorkspaceBackup.self, from: data) }
}

/// Client for the `aso-sync` Supabase edge function.
/// The function holds the service-role key server-side; the app only sends its
/// random device id and device secret, so no secret key ships in the app.
public struct CloudSyncClient: Sendable {
    public enum SyncError: LocalizedError {
        case server(String)
        case notConfigured
        public var errorDescription: String? {
            switch self {
            case let .server(m): return m
            case .notConfigured: return "Cloud backup isn't configured."
            }
        }
    }

    public var endpoint: URL
    public var anonKey: String
    public var deviceId: String
    public var deviceSecret: String
    var session: URLSession

    public init(endpoint: URL, anonKey: String, deviceId: String, deviceSecret: String, session: URLSession = .shared) {
        self.endpoint = endpoint; self.anonKey = anonKey; self.deviceId = deviceId; self.deviceSecret = deviceSecret; self.session = session
    }

    struct Envelope: Codable {
        var action: String
        var deviceId: String
        var deviceSecret: String
        var payload: WorkspaceBackup?
    }

    struct Reply: Codable {
        var ok: Bool
        var error: String?
        var payload: WorkspaceBackup?
        var updatedAt: String?
    }

    func makeRequest(action: String, payload: WorkspaceBackup?) throws -> URLRequest {
        var request = URLRequest(url: endpoint, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(anonKey)", forHTTPHeaderField: "Authorization")
        request.setValue(anonKey, forHTTPHeaderField: "apikey")
        request.httpBody = try WorkspaceBackup.encoder.encode(Envelope(action: action, deviceId: deviceId, deviceSecret: deviceSecret, payload: payload))
        return request
    }

    private func send(action: String, payload: WorkspaceBackup?) async throws -> Reply {
        let (data, response) = try await session.data(for: try makeRequest(action: action, payload: payload))
        let reply = try? WorkspaceBackup.decoder.decode(Reply.self, from: data)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 200
        guard let reply, reply.ok, (200..<300).contains(status) else {
            throw SyncError.server(reply?.error ?? "Cloud backup failed (HTTP \(status)).")
        }
        return reply
    }

    public func backup(_ workspace: WorkspaceBackup) async throws {
        _ = try await send(action: "backup", payload: workspace)
    }

    /// Returns nil when no backup exists yet for this device.
    public func restore() async throws -> WorkspaceBackup? {
        try await send(action: "restore", payload: nil).payload
    }
}
