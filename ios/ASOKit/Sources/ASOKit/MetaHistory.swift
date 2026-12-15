import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// An app's App Store listing over time, from the `aso-meta` edge function: each entry says what changed
/// (icon, name, screenshots, description, version…) and holds the listing as it was then. The server
/// starts watching an app the first time anyone asks, so history begins at that point.
public struct MetaHistory: Codable, Hashable, Sendable {
    public var appId: Int
    public var country: String
    public var since: Date?
    public var checkedAt: Date?
    public var entries: [Entry]

    public struct Snapshot: Codable, Hashable, Sendable {
        public var name: String
        public var developer: String
        public var iconUrl: String?
        public var description: String
        public var version: String?
        public var releaseNotes: String?
        public var genre: String?
        public var price: String?
        public var screenshots: [String]
        public var ipadScreenshots: [String]
    }

    public enum Field: String, Codable, Hashable, Sendable {
        case icon, name, developer, description, version, screenshots, ipadScreenshots, price, genre

        public var title: String {
            switch self {
            case .icon: "New app icon"
            case .name: "Name changed"
            case .developer: "Developer changed"
            case .description: "Description updated"
            case .version: "New version"
            case .screenshots: "Screenshots changed"
            case .ipadScreenshots: "iPad screenshots changed"
            case .price: "Price changed"
            case .genre: "Category changed"
            }
        }
    }

    /// A before or after value: text, a list of image URLs, or a version with its release notes.
    public enum Value: Codable, Hashable, Sendable {
        case none
        case text(String)
        case images([String])
        case version(String?, notes: String?)

        private struct VersionBox: Codable { var version: String?; var notes: String? }

        public init(from decoder: Decoder) throws {
            let c = try decoder.singleValueContainer()
            if c.decodeNil() { self = .none }
            else if let s = try? c.decode(String.self) { self = .text(s) }
            else if let a = try? c.decode([String].self) { self = .images(a) }
            else if let v = try? c.decode(VersionBox.self) { self = .version(v.version, notes: v.notes) }
            else { self = .none }
        }

        public func encode(to encoder: Encoder) throws {
            var c = encoder.singleValueContainer()
            switch self {
            case .none: try c.encodeNil()
            case .text(let s): try c.encode(s)
            case .images(let a): try c.encode(a)
            case .version(let v, let n): try c.encode(VersionBox(version: v, notes: n))
            }
        }

        public var text: String {
            switch self {
            case .text(let s): s
            case .version(let v, _): v ?? ""
            default: ""
            }
        }

        public var images: [String] { if case .images(let a) = self { a } else { [] } }
    }

    public struct Change: Codable, Hashable, Sendable, Identifiable {
        public var field: Field
        public var before: Value
        public var after: Value
        public var id: Field { field }
    }

    public struct Entry: Codable, Hashable, Sendable, Identifiable {
        public var at: Date
        public var first: Bool
        public var changes: [Change]
        public var snapshot: Snapshot
        public var id: Date { at }
    }

    /// Entries that changed something (all but the one where tracking started).
    public var changeCount: Int { entries.filter { !$0.first }.count }
}

/// Apple's image service sizes images on request: ".../1.png/392x696bb.jpg" → ".../1.png/{w}x0w.jpg".
public func storeImageURL(_ raw: String, width: Int) -> URL? {
    guard let slash = raw.lastIndex(of: "/"), raw[raw.index(after: slash)...].contains(where: \.isNumber) else {
        return URL(string: raw)
    }
    return URL(string: String(raw[...slash]) + "\(width)x0w.jpg")
}

/// What a description rewrite touched.
public enum TextDiff {
    public struct Segment: Hashable, Sendable {
        public enum Kind: Hashable, Sendable { case same, removed, added }
        public var text: String
        public var kind: Kind
    }

    /// Paragraphs only in `before` and only in `after`, in order.
    public static func lines(_ before: String, _ after: String) -> (removed: [String], added: [String]) {
        func split(_ s: String) -> [String] {
            s.components(separatedBy: "\n").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        }
        let a = split(before), b = split(after)
        let inA = Set(a), inB = Set(b)
        return (a.filter { !inB.contains($0) }, b.filter { !inA.contains($0) })
    }

    /// Word-level diff (longest common subsequence), merged into runs; removals come before additions.
    public static func words(_ before: String, _ after: String) -> [Segment] {
        func tokens(_ s: String) -> [String] {
            var out: [String] = [], cur = "", space: Bool?
            for ch in s {
                let isSpace = ch.isWhitespace
                if let space, space != isSpace { out.append(cur); cur = "" }
                cur.append(ch); space = isSpace
            }
            if !cur.isEmpty { out.append(cur) }
            return out
        }
        let a = tokens(before), b = tokens(after)
        if a.count * b.count > 250_000 { return [.init(text: before, kind: .removed), .init(text: after, kind: .added)] }
        var L = Array(repeating: Array(repeating: 0, count: b.count + 1), count: a.count + 1)
        for i in stride(from: a.count - 1, through: 0, by: -1) {
            for j in stride(from: b.count - 1, through: 0, by: -1) {
                L[i][j] = a[i] == b[j] ? L[i + 1][j + 1] + 1 : max(L[i + 1][j], L[i][j + 1])
            }
        }
        var out: [Segment] = []
        func push(_ t: String, _ k: Segment.Kind) {
            if let last = out.last, last.kind == k { out[out.count - 1].text += t } else { out.append(.init(text: t, kind: k)) }
        }
        var i = 0, j = 0
        while i < a.count || j < b.count {
            if i < a.count, j < b.count, a[i] == b[j] { push(a[i], .same); i += 1; j += 1 }
            else if i < a.count, j >= b.count || L[i + 1][j] >= L[i][j + 1] { push(a[i], .removed); i += 1 }
            else { push(b[j], .added); j += 1 }
        }
        return out
    }
}

public struct MetaHistoryClient: Sendable {
    public var endpoint: URL
    public var anonKey: String
    var session: URLSession

    public init(endpoint: URL, anonKey: String, session: URLSession = .shared) {
        self.endpoint = endpoint; self.anonKey = anonKey; self.session = session
    }

    public func history(appId: Int, country: String) async throws -> MetaHistory {
        var request = URLRequest(url: endpoint, timeoutInterval: 60)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(anonKey)", forHTTPHeaderField: "Authorization")
        request.setValue(anonKey, forHTTPHeaderField: "apikey")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["action": "history", "appId": appId, "country": country])
        let (data, response) = try await session.data(for: request)
        return try KeywordServerClient.decode(data, status: (response as? HTTPURLResponse)?.statusCode ?? 200, as: MetaHistory.self)
    }
}
