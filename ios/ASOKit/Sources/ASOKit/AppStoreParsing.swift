import Foundation

/// Pure decoders for Apple's public App Store endpoints. Kept separate from the
/// network client so they can be unit-tested with recorded fixtures.
public enum AppStoreParsing {
    // MARK: iTunes Search / Lookup

    struct SearchResponse: Decodable {
        let resultCount: Int
        let results: [SearchItem]
    }

    struct SearchItem: Decodable {
        let trackId: Int?
        let trackName: String?
        let artistName: String?
        let sellerName: String?
        let bundleId: String?
        let artworkUrl512: String?
        let artworkUrl100: String?
        let averageUserRating: Double?
        let userRatingCount: Int?
        let primaryGenreName: String?
        let primaryGenreId: Int?
        let price: Double?
        let formattedPrice: String?
        let version: String?
        let description: String?
        let releaseNotes: String?
        let screenshotUrls: [String]?
        let trackViewUrl: String?
        let currentVersionReleaseDate: String?
        let releaseDate: String?
        let contentAdvisoryRating: String?
        let fileSizeBytes: String?
        let wrapperType: String?
        let kind: String?
    }

    static let isoFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    static func date(_ s: String?) -> Date? {
        guard let s else { return nil }
        return isoFormatter.date(from: s)
    }

    /// Decodes a Search or Lookup response into apps (non-software rows are dropped).
    public static func apps(fromSearch data: Data) throws -> [StoreApp] {
        let response = try JSONDecoder().decode(SearchResponse.self, from: data)
        return response.results.compactMap { item in
            guard let id = item.trackId, let name = item.trackName else { return nil }
            if let w = item.wrapperType, w != "software" { return nil }
            return StoreApp(
                id: id,
                name: name,
                developer: item.artistName ?? item.sellerName ?? "",
                bundleId: item.bundleId ?? "",
                iconURL: (item.artworkUrl512 ?? item.artworkUrl100).flatMap(URL.init(string:)),
                rating: item.averageUserRating,
                ratingCount: item.userRatingCount,
                genre: item.primaryGenreName,
                price: item.price,
                formattedPrice: item.formattedPrice,
                version: item.version,
                description: item.description,
                releaseNotes: item.releaseNotes,
                screenshotURLs: (item.screenshotUrls ?? []).compactMap(URL.init(string:)),
                storeURL: item.trackViewUrl.flatMap(URL.init(string:)),
                currentVersionReleaseDate: date(item.currentVersionReleaseDate),
                releaseDate: date(item.releaseDate),
                contentRating: item.contentAdvisoryRating,
                fileSizeBytes: item.fileSizeBytes.flatMap { Int64($0) },
                genreId: item.primaryGenreId
            )
        }
    }

    // MARK: Search hints (autocomplete, plist)

    public static func hints(fromPlist data: Data) throws -> [String] {
        let object = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        guard let dict = object as? [String: Any], let hints = dict["hints"] as? [[String: Any]] else { return [] }
        return hints.compactMap { $0["term"] as? String }
    }

    // MARK: RSS charts

    private struct Label: Decodable { let label: String }
    private struct ChartFeed: Decodable { let feed: Feed
        struct Feed: Decodable { let entry: [Entry]? }
        struct Entry: Decodable {
            let name: Label
            let artist: Label?
            let images: [Label]?
            let id: ID
            let category: Category?
            enum CodingKeys: String, CodingKey {
                case name = "im:name", artist = "im:artist", images = "im:image", id, category
            }
            struct ID: Decodable {
                let attributes: Attr
                struct Attr: Decodable { let id: String; enum CodingKeys: String, CodingKey { case id = "im:id" } }
            }
            struct Category: Decodable {
                let attributes: Attr
                struct Attr: Decodable { let label: String }
            }
        }
    }

    public static func chart(fromRSS data: Data) throws -> [ChartEntry] {
        let feed = try JSONDecoder().decode(ChartFeed.self, from: data)
        return (feed.feed.entry ?? []).enumerated().compactMap { index, e in
            guard let id = Int(e.id.attributes.id) else { return nil }
            let icon = e.images?.last.map { upscaleArtwork($0.label, to: 200) }
            return ChartEntry(id: id, rank: index + 1, name: e.name.label, developer: e.artist?.label ?? "",
                              iconURL: icon.flatMap(URL.init(string:)), genre: e.category?.attributes.label)
        }
    }

    /// Replaces the `/NNxNNbb.png` suffix of an mzstatic artwork URL with a larger size.
    public static func upscaleArtwork(_ url: String, to size: Int) -> String {
        guard let range = url.range(of: #"/\d+x\d+bb\.(png|jpg)$"#, options: .regularExpression) else { return url }
        return url.replacingCharacters(in: range, with: "/\(size)x\(size)bb.png")
    }

    // MARK: Reviews RSS

    private struct ReviewFeed: Decodable {
        let feed: Feed
        struct Feed: Decodable { let entry: [Entry]?
            init(from decoder: Decoder) throws {
                let c = try decoder.container(keyedBy: CodingKeys.self)
                // A single review is encoded as an object, several as an array.
                if let many = try? c.decode([Entry].self, forKey: .entry) {
                    entry = many
                } else if let one = try? c.decode(Entry.self, forKey: .entry) {
                    entry = [one]
                } else {
                    entry = nil
                }
            }
            enum CodingKeys: String, CodingKey { case entry }
        }
        struct Entry: Decodable {
            let author: Author?
            let updated: Label?
            let rating: Label?
            let version: Label?
            let id: Label
            let title: Label?
            let content: Label?
            enum CodingKeys: String, CodingKey {
                case author, updated, rating = "im:rating", version = "im:version", id, title, content
            }
            struct Author: Decodable { let name: Label }
        }
    }

    public static func reviews(fromRSS data: Data) throws -> [AppReview] {
        let feed = try JSONDecoder().decode(ReviewFeed.self, from: data)
        return (feed.feed.entry ?? []).compactMap { e in
            guard let ratingText = e.rating?.label, let rating = Int(ratingText) else { return nil }
            return AppReview(id: e.id.label, author: e.author?.name.label ?? "", title: e.title?.label ?? "",
                             body: e.content?.label ?? "", rating: rating, version: e.version?.label,
                             date: date(e.updated?.label))
        }
    }
}
