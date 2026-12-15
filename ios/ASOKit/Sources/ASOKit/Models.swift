import Foundation

/// An App Store listing as returned by the iTunes Search / Lookup API.
public struct StoreApp: Codable, Hashable, Identifiable, Sendable {
    public var id: Int
    public var name: String
    public var developer: String
    public var bundleId: String
    public var iconURL: URL?
    public var rating: Double?
    public var ratingCount: Int?
    public var genre: String?
    public var price: Double?
    public var formattedPrice: String?
    public var version: String?
    public var description: String?
    public var releaseNotes: String?
    public var screenshotURLs: [URL]
    public var storeURL: URL?
    public var currentVersionReleaseDate: Date?
    public var releaseDate: Date?
    public var contentRating: String?
    public var fileSizeBytes: Int64?
    /// Apple's primary genre id (e.g. 6017 = Education), used for category charts.
    public var genreId: Int?

    public init(
        id: Int, name: String, developer: String, bundleId: String = "", iconURL: URL? = nil,
        rating: Double? = nil, ratingCount: Int? = nil, genre: String? = nil, price: Double? = nil,
        formattedPrice: String? = nil, version: String? = nil, description: String? = nil,
        releaseNotes: String? = nil, screenshotURLs: [URL] = [], storeURL: URL? = nil,
        currentVersionReleaseDate: Date? = nil, releaseDate: Date? = nil, contentRating: String? = nil,
        fileSizeBytes: Int64? = nil, genreId: Int? = nil
    ) {
        self.id = id; self.name = name; self.developer = developer; self.bundleId = bundleId
        self.iconURL = iconURL; self.rating = rating; self.ratingCount = ratingCount; self.genre = genre
        self.price = price; self.formattedPrice = formattedPrice; self.version = version
        self.description = description; self.releaseNotes = releaseNotes; self.screenshotURLs = screenshotURLs
        self.storeURL = storeURL; self.currentVersionReleaseDate = currentVersionReleaseDate
        self.releaseDate = releaseDate; self.contentRating = contentRating; self.fileSizeBytes = fileSizeBytes
        self.genreId = genreId
    }
}

/// How early Apple's search autocomplete offers a keyword.
/// Mirrors AsoBeast's `SuggestReach`.
public enum SuggestReach: Codable, Hashable, Sendable {
    /// Offered after typing `prefixLength` characters, at `position` in the list.
    case hit(prefixLength: Int, position: Int)
    /// Not offered for a short prefix, but listed when the full term is typed.
    case listed(position: Int)
    /// Never offered by autocomplete.
    case absent
    /// Autocomplete could not be reached.
    case unavailable
}

/// Everything needed to score a keyword.
public struct KeywordStats: Sendable {
    public var keyword: String
    public var resultCount: Int
    public var top10: [StoreApp]
    public var suggest: SuggestReach

    public init(keyword: String, resultCount: Int, top10: [StoreApp], suggest: SuggestReach) {
        self.keyword = keyword; self.resultCount = resultCount; self.top10 = top10; self.suggest = suggest
    }
}

/// Display-scale keyword scores (0–100), like AppTweak's volume / difficulty.
public struct KeywordScore: Codable, Hashable, Sendable {
    public var volume: Int
    public var difficulty: Int
    public var opportunity: Int
    public var resultCount: Int

    public init(volume: Int, difficulty: Int, opportunity: Int, resultCount: Int) {
        self.volume = volume; self.difficulty = difficulty; self.opportunity = opportunity; self.resultCount = resultCount
    }
}

/// A top-chart entry.
public struct ChartEntry: Codable, Hashable, Identifiable, Sendable {
    public var id: Int
    public var rank: Int
    public var name: String
    public var developer: String
    public var iconURL: URL?
    public var genre: String?
    public init(id: Int, rank: Int, name: String, developer: String, iconURL: URL?, genre: String?) {
        self.id = id; self.rank = rank; self.name = name; self.developer = developer; self.iconURL = iconURL; self.genre = genre
    }

    /// Entries for ids in chart order; rank is the position in `ids`, and ids without an app are left out.
    public static func ranked(ids: [Int], apps: [Int: StoreApp]) -> [ChartEntry] {
        ids.enumerated().compactMap { i, id in
            apps[id].map { ChartEntry(id: id, rank: i + 1, name: $0.name, developer: $0.developer, iconURL: $0.iconURL, genre: $0.genre) }
        }
    }
}

/// A customer review from the App Store RSS feed.
public struct AppReview: Codable, Hashable, Identifiable, Sendable {
    public var id: String
    public var author: String
    public var title: String
    public var body: String
    public var rating: Int
    public var version: String?
    public var date: Date?
    public init(id: String, author: String, title: String, body: String, rating: Int, version: String?, date: Date?) {
        self.id = id; self.author = author; self.title = title; self.body = body; self.rating = rating; self.version = version; self.date = date
    }
}

public enum ChartKind: String, CaseIterable, Codable, Sendable, Identifiable {
    case topFree, topPaid, topGrossing
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .topFree: return "Free"
        case .topPaid: return "Paid"
        case .topGrossing: return "Grossing"
        }
    }
    var feedName: String { feedName(for: .iphone) }

    /// Apple's RSS feed name ("topfreeapplications", "topfreeipadapplications", ...).
    public func feedName(for device: ChartDevice) -> String {
        let base: String
        switch self {
        case .topFree: base = "topfree"
        case .topPaid: base = "toppaid"
        case .topGrossing: base = "topgrossing"
        }
        return base + (device == .ipad ? "ipad" : "") + "applications"
    }

    /// How deep the recorded chart goes: Top Free is read from the App Store's chart page (to #200);
    /// paid and grossing come from Apple's feeds, which stop at #100.
    public var depth: Int { self == .topFree ? 200 : 100 }
}

/// Which App Store the chart is from: iPhone or iPad charts differ.
public enum ChartDevice: String, CaseIterable, Codable, Sendable, Identifiable {
    case iphone, ipad
    public var id: String { rawValue }
    public var title: String { self == .iphone ? "iPhone" : "iPad" }
    public var systemImage: String { self == .iphone ? "iphone" : "ipad.landscape" }
}
