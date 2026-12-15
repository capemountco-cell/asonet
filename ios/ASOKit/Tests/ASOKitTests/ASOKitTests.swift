import XCTest
@testable import ASOKit

final class TextTests: XCTestCase {
    func testNormalize() {
        XCTAssertEqual(TextNormalizer.normalize("  Photo-Editor™: Café & FILTERS!! "), "photo editor cafe filters")
        XCTAssertEqual(TextNormalizer.tokenize("Hello,  World"), ["hello", "world"])
        XCTAssertEqual(TextNormalizer.tokenize("   "), [])
    }

    func testSingularAndSameWord() {
        XCTAssertEqual(TextNormalizer.singular("games"), "game")
        XCTAssertEqual(TextNormalizer.singular("stories"), "story")
        XCTAssertEqual(TextNormalizer.singular("glass"), "glass")
        XCTAssertEqual(TextNormalizer.singular("boxes"), "box")
        XCTAssertTrue(TextNormalizer.sameWord("filters", "filter"))
        XCTAssertFalse(TextNormalizer.sameWord("photo", "video"))
    }
}

final class ScoringTests: XCTestCase {
    private func app(_ name: String, ratings: Int?) -> StoreApp {
        StoreApp(id: Int.random(in: 1...999_999), name: name, developer: "Dev", ratingCount: ratings)
    }

    func testRatingStrength() {
        XCTAssertEqual(Scoring.ratingStrength(0), 0)
        XCTAssertEqual(Scoring.ratingStrength(500), 0)
        XCTAssertEqual(Scoring.ratingStrength(1_000), 0, accuracy: 1e-9)
        XCTAssertEqual(Scoring.ratingStrength(31_623), 0.5, accuracy: 0.001)
        XCTAssertEqual(Scoring.ratingStrength(1_000_000), 1, accuracy: 1e-9)
        XCTAssertEqual(Scoring.ratingStrength(50_000_000), 1)
    }

    func testTitleTargets() {
        XCTAssertTrue(Scoring.titleTargets("Photo Editor - Filters", keyword: "photo editor"))
        XCTAssertTrue(Scoring.titleTargets("Best Photo Editors", keyword: "photo editor"))
        XCTAssertFalse(Scoring.titleTargets("Editor for Photo", keyword: "photo editor"))
        XCTAssertFalse(Scoring.titleTargets("Anything", keyword: ""))
    }

    func testDifficulty() {
        XCTAssertEqual(Scoring.difficulty(top10: [], keyword: "x"), 0)
        // Weak page, no targeting -> base only.
        let weak = (0..<10).map { _ in app("Random", ratings: 100) }
        XCTAssertEqual(Scoring.difficulty(top10: weak, keyword: "photo editor"), 13)
        // Max strength, full targeting -> 13 + 40 + 26 = 79.
        let strong = (0..<10).map { _ in app("Photo Editor Pro", ratings: 2_000_000) }
        XCTAssertEqual(Scoring.difficulty(top10: strong, keyword: "photo editor"), 79)
    }

    func testReachAndUntyped() {
        XCTAssertEqual(Scoring.reachScore(.hit(prefixLength: 1, position: 1)), 6.8)
        XCTAssertEqual(Scoring.reachScore(.hit(prefixLength: 20, position: 1)), 1.6)
        XCTAssertEqual(Scoring.reachScore(.listed(position: 3)), 1)
        XCTAssertEqual(Scoring.reachScore(.absent), 0.9)
        XCTAssertNil(Scoring.reachScore(.unavailable))
        XCTAssertEqual(Scoring.untypedShare(.hit(prefixLength: 3, position: 1), keyword: "photo editor")!, 0.75, accuracy: 1e-9)
        XCTAssertEqual(Scoring.untypedShare(.absent, keyword: "x"), 0)
    }

    func testTrafficAndVolume() {
        let top = (0..<10).map { _ in app("Photo Editor", ratings: 1_000_000) }
        let popular = KeywordStats(keyword: "photo editor", resultCount: 200, top10: top, suggest: .hit(prefixLength: 2, position: 1))
        // 0.5*4.8 + 1.5*(1-2/12) + 1.1*1 + 1.9*1 = 2.4 + 1.25 + 3.0 = 6.65
        XCTAssertEqual(Scoring.traffic(popular), 6.65, accuracy: 0.001)
        XCTAssertEqual(Scoring.volume(popular), 67)

        let absent = KeywordStats(keyword: "photo editor", resultCount: 200, top10: top, suggest: .absent)
        XCTAssertEqual(Scoring.traffic(absent), 1.5, accuracy: 1e-9)

        let thin = KeywordStats(keyword: "zzqx", resultCount: 3, top10: top, suggest: .hit(prefixLength: 1, position: 1))
        XCTAssertEqual(Scoring.traffic(thin), 1)

        let none = KeywordStats(keyword: "zzqx", resultCount: 0, top10: [], suggest: .absent)
        XCTAssertEqual(Scoring.traffic(none), 0)
    }

    func testOpportunity() {
        XCTAssertEqual(Scoring.opportunity(volume: 30, difficulty: 20), 80)
        XCTAssertEqual(Scoring.opportunity(volume: 90, difficulty: 100), 0)
        XCTAssertEqual(Scoring.opportunity(volume: 0, difficulty: 0), 0)
        XCTAssertEqual(Scoring.opportunity(volume: 15, difficulty: 0), Int(pow(0.5, 1.25) * 100))
    }

    func testVisibility() {
        XCTAssertEqual(Scoring.visibility([]), 0)
        XCTAssertEqual(Scoring.visibility([(volume: 50, position: 1)]), 100)
        XCTAssertEqual(Scoring.visibility([(volume: 50, position: nil)]), 0)
        XCTAssertEqual(Scoring.visibility([(volume: 50, position: 3)]), 50)
        XCTAssertEqual(Scoring.visibility([(volume: 50, position: 1), (volume: 50, position: nil)]), 50)
    }

    func testProbePrefixesAndPositions() {
        XCTAssertEqual(Scoring.probePrefixes(for: "Photo"), ["p", "ph", "pho", "phot", "photo"])
        let long = Scoring.probePrefixes(for: "photo editor app")
        XCTAssertEqual(long.count, 8) // 8 prefixes minus the one ending in a space, plus the full term
        XCTAssertEqual(long.last, "photo editor app")
        XCTAssertFalse(long.contains("photo "))
        XCTAssertEqual(Scoring.hintPosition(["photo booth", "Photo Editor"], keyword: "photo editor"), 2)
        XCTAssertNil(Scoring.hintPosition(["a"], keyword: "b"))
        let results = [StoreApp(id: 5, name: "A", developer: ""), StoreApp(id: 9, name: "B", developer: "")]
        XCTAssertEqual(Scoring.position(of: 9, in: results), 2)
        XCTAssertNil(Scoring.position(of: 1, in: results))
    }
}

final class MetadataTests: XCTestCase {
    func testParseAndPack() {
        let parsed = KeywordField.parse("photo, editor,Photo,,filters ")
        XCTAssertEqual(parsed.phrases, ["photo", "editor", "filters"])
        XCTAssertEqual(parsed.duplicatesRemoved, 1)
        XCTAssertEqual(KeywordField.chars(["ab", "cd"]), 5)
        let words = (0..<30).map { "word\($0)" }
        let packed = KeywordField.pack(words)
        XCTAssertLessThanOrEqual(KeywordField.chars(packed), 100)
        XCTAssertGreaterThan(packed.count, 10)
    }

    func testOptimize() {
        let out = KeywordField.optimize(field: "photo, editor, filters, filter, the, app, collage", title: "Snap Photo Editor", subtitle: "Pro filters", priority: ["retouch selfie"])
        XCTAssertEqual(out, "retouch,selfie,collage")
        XCTAssertFalse(out.contains(" "))
    }

    func testCoverage() {
        let indexed = Coverage.indexedWords(title: "Snap Photo Editor", subtitle: "Filters & Effects", keywordField: "collage,selfie")
        XCTAssertTrue(Coverage.isCovered("photo filter", indexed: indexed))
        XCTAssertTrue(Coverage.isCovered("selfie editor", indexed: indexed))
        XCTAssertFalse(Coverage.isCovered("video editor", indexed: indexed))
        XCTAssertEqual(Coverage.missingWords("video editor for photos", indexed: indexed), ["video"])
    }

    func testLint() {
        let issues = MetadataLint.lint(title: "Snap Photo Editor #1", subtitle: "Photo filters", keywordField: "photo, the, free, filter, filters, photo")
        let rules = Set(issues.map(\.rule))
        XCTAssertTrue(rules.contains("space-after-comma"))
        XCTAssertTrue(rules.contains("duplicate"))
        XCTAssertTrue(rules.contains("repeats-title"))
        XCTAssertTrue(rules.contains("stopword"))
        XCTAssertTrue(rules.contains("generic"))
        XCTAssertTrue(rules.contains("rank-claim"))
        XCTAssertEqual(issues.first?.severity, .warn) // no errors -> warnings first

        let long = MetadataLint.lint(title: String(repeating: "a", count: 31), subtitle: "", keywordField: "")
        XCTAssertTrue(long.contains { $0.rule == "over-limit" && $0.severity == .error })
        XCTAssertEqual(long.first?.severity, .error)
    }

    func testKeywordIdeasAndIDParser() {
        let ideas = KeywordIdeas.fromMetadata(name: "Snap Photo Editor", description: "Edit photos fast. Photo filters and photo filters for selfies. Collage maker.")
        XCTAssertTrue(ideas.contains("photo"))
        XCTAssertTrue(ideas.contains("photo filters"))
        XCTAssertEqual(AppIDParser.parse("284882215"), 284882215)
        XCTAssertEqual(AppIDParser.parse("https://apps.apple.com/us/app/facebook/id284882215?mt=8"), 284882215)
        XCTAssertNil(AppIDParser.parse("hello"))
    }
}

final class ParsingTests: XCTestCase {
    private func fixture(_ name: String) throws -> Data {
        let url = try XCTUnwrap(Bundle.module.url(forResource: name, withExtension: nil, subdirectory: "Fixtures"))
        return try Data(contentsOf: url)
    }

    func testSearchDecoding() throws {
        let apps = try AppStoreParsing.apps(fromSearch: try fixture("search.json"))
        XCTAssertGreaterThan(apps.count, 5)
        let first = try XCTUnwrap(apps.first)
        XCTAssertGreaterThan(first.id, 0)
        XCTAssertFalse(first.name.isEmpty)
        XCTAssertNotNil(first.iconURL)
        XCTAssertNotNil(first.ratingCount)
        XCTAssertNotNil(first.currentVersionReleaseDate)
    }

    func testHintsDecoding() throws {
        let hints = try AppStoreParsing.hints(fromPlist: try fixture("hints.plist"))
        XCTAssertGreaterThan(hints.count, 3)
        XCTAssertTrue(hints.allSatisfy { $0.lowercased().hasPrefix("photo") || $0.lowercased().contains("photo") })
    }

    func testChartDecoding() throws {
        let entries = try AppStoreParsing.chart(fromRSS: try fixture("chart.json"))
        XCTAssertEqual(entries.count, 5)
        XCTAssertEqual(entries.map(\.rank), [1, 2, 3, 4, 5])
        XCTAssertTrue(entries[0].iconURL?.absoluteString.hasSuffix("200x200bb.png") ?? false)
    }

    func testReviewsDecoding() throws {
        let reviews = try AppStoreParsing.reviews(fromRSS: try fixture("reviews.json"))
        XCTAssertEqual(reviews.count, 5)
        XCTAssertTrue(reviews.allSatisfy { (1...5).contains($0.rating) })
        XCTAssertNotNil(reviews[0].date)
    }

    func testChartURLPerCategory() {
        XCTAssertEqual(AppStoreClient.chartURL(.topGrossing, country: "us").absoluteString,
                       "https://itunes.apple.com/us/rss/topgrossingapplications/limit=100/json")
        XCTAssertEqual(AppStoreClient.chartURL(.topFree, country: "gb", limit: 50, categoryId: 6012).absoluteString,
                       "https://itunes.apple.com/gb/rss/topfreeapplications/limit=50/genre=6012/json")
        XCTAssertEqual(Set(AppCategory.all.map(\.id)).count, AppCategory.all.count)
        XCTAssertEqual(AppCategory.all.map(\.name), AppCategory.all.map(\.name).sorted())
    }

    func testUpscaleArtwork() {
        XCTAssertEqual(AppStoreParsing.upscaleArtwork("https://x/a/100x100bb.png", to: 200), "https://x/a/200x200bb.png")
        XCTAssertEqual(AppStoreParsing.upscaleArtwork("https://x/a.png", to: 200), "https://x/a.png")
    }
}

final class BackupTests: XCTestCase {
    func testRoundTrip() throws {
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        let backup = WorkspaceBackup(exportedAt: date, apps: [
            .init(appId: 1, country: "us", name: "App", developer: "Dev", iconURL: nil, addedAt: date, competitorIds: [2, 3],
                  draftTitle: "T", draftSubtitle: "S", draftKeywords: "a,b",
                  keywords: [.init(term: "photo", addedAt: date, volume: 40, difficulty: 30, opportunity: 50, resultCount: 200,
                                   competitorPositions: ["2": 4], snapshots: [.init(date: date, position: 7), .init(date: date, position: nil)])])
        ])
        let decoded = try WorkspaceBackup.decode(try backup.encoded())
        XCTAssertEqual(decoded, backup)
    }

    func testSyncRequestShape() throws {
        let client = CloudSyncClient(endpoint: URL(string: "https://example.com/fn")!, anonKey: "anon", deviceId: "dev", deviceSecret: "sec")
        let request = try client.makeRequest(action: "restore", payload: nil)
        XCTAssertEqual(request.httpMethod, "POST")
        XCTAssertEqual(request.value(forHTTPHeaderField: "apikey"), "anon")
        let body = try JSONSerialization.jsonObject(with: try XCTUnwrap(request.httpBody)) as? [String: Any]
        XCTAssertEqual(body?["action"] as? String, "restore")
        XCTAssertEqual(body?["deviceId"] as? String, "dev")
    }

    func testStorefront() {
        XCTAssertEqual(Storefront.forCode("GB").storefrontId, 143444)
        XCTAssertEqual(Storefront.forCode("zz").code, "us")
        XCTAssertEqual(Storefront.us.flag, "🇺🇸")
    }

    func testEveryAppStoreCountryIsListed() {
        let codes = Storefront.all.map(\.code)
        XCTAssertEqual(codes.count, 174)
        XCTAssertEqual(Set(codes).count, codes.count, "no duplicates")
        XCTAssertTrue(codes.allSatisfy { $0.count == 2 && $0 == $0.lowercased() })
        for code in ["us", "gb", "jp", "br", "ng", "vn", "kz", "fj", "zw"] { XCTAssertTrue(codes.contains(code), code) }
        let names = Storefront.all.map(\.name)
        XCTAssertEqual(names, names.sorted { $0.compare($1, options: [.caseInsensitive, .diacriticInsensitive]) == .orderedAscending }, "sorted by name")
        // Known storefront ids are unique; unknown ones are 0 and skip search suggestions.
        let ids = Storefront.all.map(\.storefrontId).filter { $0 > 0 }
        XCTAssertEqual(Set(ids).count, ids.count)
        XCTAssertEqual(Storefront.forCode("vn").storefrontId, 143471)
        XCTAssertFalse(Storefront.forCode("fj").hasSearchSuggestions)
        XCTAssertEqual(Storefront.forCode("fj").name, "Fiji")
    }

    func testHintsSkipStorefrontsWithoutAnId() async {
        do {
            _ = try await AppStoreClient().hints("photo", country: "fj")
            XCTFail("expected no suggestions for a storefront without an id")
        } catch {
            XCTAssertEqual(error as? AppStoreError, .emptyResponse)
        }
    }
}

final class ChartRankTests: XCTestCase {
    func testDecodeHistoryAndSeries() throws {
        let json = """
        {"ok":true,"range":"hour","bucket":"hour","genreId":6017,"watchingSince":"2026-12-07T14:20:14.575109+00:00","lastSampledAt":"2026-12-07T15:07:01.2+00:00",
         "points":[
          {"t":"2026-12-07T14:00:00+00:00","genreId":0,"best":24,"average":24,"latest":24,"samples":1},
          {"t":"2026-12-07T14:00:00+00:00","genreId":6017,"best":2,"average":2,"latest":2,"samples":1},
          {"t":"2026-12-07T15:00:00+00:00","genreId":0,"best":20,"average":21.5,"latest":21,"samples":2},
          {"t":"2026-12-07T15:00:00+00:00","genreId":6017,"best":1,"average":1,"latest":1,"samples":1}]}
        """
        let h = try ChartRankClient.decodeHistory(Data(json.utf8), range: .h48)
        XCTAssertEqual(h.genreId, 6017)
        XCTAssertNotNil(h.watchingSince, "microsecond timestamps parse")
        XCTAssertNotNil(h.lastSampledAt)
        XCTAssertEqual(h.overall.map(\.latest), [24, 21])
        XCTAssertEqual(h.category.map(\.latest), [2, 1])
        XCTAssertEqual(h.current(category: false), 21)
        XCTAssertEqual(h.change(category: false), 3, "24 -> 21 is up 3")
        XCTAssertEqual(h.change(category: true), 1)
        XCTAssertEqual(h.best(category: false), 20)
        XCTAssertFalse(h.isUnranked(category: true))
        XCTAssertEqual(h.overall.last?.value(for: .h24), 21)
        XCTAssertEqual(h.overall.last?.value(for: .d30), 21.5)
        XCTAssertEqual(h.windowChange(category: false), 3)
    }

    func testRangesMapToBuckets() {
        XCTAssertEqual(ChartRange.allCases.map(\.rawValue), ["24h", "48h", "72h", "7d", "30d", "90d", "1y"])
        XCTAssertEqual(ChartRange.h72.bucket, .hour)
        XCTAssertEqual(ChartRange.d7.bucket, .hour)
        XCTAssertEqual(ChartRange.d30.bucket, .day)
        XCTAssertEqual(ChartRange.y1.bucket, .week)
        XCTAssertEqual(ChartRange.h72.span, 72 * 3600)
        let p = ChartRankPoint(t: Date(), genreId: 0, best: 3, average: 4.5, latest: 5, samples: 2)
        XCTAssertEqual(p.value(for: .h24), 5)
        XCTAssertEqual(p.value(for: .d30), 4.5)
    }

    func testUnrankedAndErrors() throws {
        let h = try ChartRankClient.decodeHistory(Data(#"{"ok":true,"genreId":6017,"lastSampledAt":"2026-12-07T15:07:00+00:00","points":[]}"#.utf8), range: .d30)
        XCTAssertTrue(h.isUnranked(category: false))
        XCTAssertNil(h.change(category: true))
        XCTAssertThrowsError(try ChartRankClient.decodeHistory(Data(#"{"ok":false,"error":"Invalid request."}"#.utf8), range: .d30))
    }

    func testRequestShape() throws {
        let client = ChartRankClient(endpoint: URL(string: "https://example.com/aso-charts")!, anonKey: "pk")
        let req = try client.makeRequest(ChartRankClient.HistoryBody(appId: 1, country: "us", chart: ChartKind.topGrossing.serviceName, range: ChartRange.y1.rawValue, genreId: 6017))
        XCTAssertEqual(req.httpMethod, "POST")
        XCTAssertEqual(req.value(forHTTPHeaderField: "apikey"), "pk")
        let body = try JSONSerialization.jsonObject(with: req.httpBody!) as! [String: Any]
        XCTAssertEqual(body["action"] as? String, "history")
        XCTAssertEqual(body["chart"] as? String, "topgrossing")
        XCTAssertEqual(body["range"] as? String, "1y")
    }

    func testLookupParsesGenreId() throws {
        let url = Bundle.module.url(forResource: "search", withExtension: "json", subdirectory: "Fixtures")!
        let apps = try AppStoreParsing.apps(fromSearch: Data(contentsOf: url))
        XCTAssertEqual(apps.first?.genreId, 6008)
    }
}

final class ServerDataTests: XCTestCase {
    func testWhereDecodes() throws {
        let json = #"{"ok":true,"at":"2026-12-14T22:11:20.646+00:00","apps":{"389801252":{"us":{"topfree":18,"topgrossing":3,"category":{"topfree":2}},"gb":{"toppaid":7}}}}"#
        let w = try ChartRankClient.decodeWhere(Data(json.utf8))
        XCTAssertEqual(w[389801252]?.count, 2)
        XCTAssertEqual(w[389801252]?["us"]?.topfree, 18)
        XCTAssertEqual(w[389801252]?["us"]?.category?.topfree, 2)
        XCTAssertEqual(w[389801252]?["us"]?.headline?.rank, 18)
        XCTAssertEqual(w[389801252]?["gb"]?.headline?.kind, .topPaid)
        XCTAssertThrowsError(try ChartRankClient.decodeWhere(Data(#"{"ok":false,"error":"No valid apps."}"#.utf8)))
    }

    func testKeywordCheckDecodes() throws {
        let json = #"{"term":"photo editor","country":"us","provider":"serpapi","checkedAt":"2026-12-14T20:00:00.123456+00:00","cached":false,"total":200,"positions":{"1":4,"2":null},"top":[{"id":9,"title":"A","developer":"D","icon":"x","rating":4.8,"ratings":10}]}"#
        let c = try KeywordServerClient.decode(Data(json.utf8), as: KeywordServerClient.Check.self)
        XCTAssertEqual(c.position(of: 1), 4)
        XCTAssertNil(c.position(of: 2))
        XCTAssertNil(c.position(of: 3))
        XCTAssertEqual(c.top.first?.id, 9)
    }

    func testKeywordErrors() {
        XCTAssertThrowsError(try KeywordServerClient.decode(Data(#"{"error":"no_keys"}"#.utf8), status: 503, as: KeywordServerClient.Status.self)) {
            XCTAssertEqual($0 as? KeywordServerClient.KeywordError, .noKeys)
        }
        XCTAssertThrowsError(try KeywordServerClient.decode(Data(#"{"error":"daily_limit"}"#.utf8), status: 502, as: KeywordServerClient.Status.self)) {
            XCTAssertEqual($0 as? KeywordServerClient.KeywordError, .dailyLimit)
        }
    }

    func testTrendsAndVisibilityDecode() throws {
        let t = try KeywordServerClient.decode(Data(#"{"term":"x","range":"90d","points":[{"t":1700000000,"v":64}],"interest":64,"provider":"serpapi","fetchedAt":"2026-12-14T20:00:00Z","cached":true}"#.utf8), as: KeywordServerClient.Trends.self)
        XCTAssertEqual(t.points.first?.v, 64)
        let v = try KeywordServerClient.decode(Data(#"{"appId":1,"country":"us","score":42.5,"keywords":[{"term":"x","position":3,"checked":true,"interest":null}],"series":[{"day":"2026-12-14","score":42.5}]}"#.utf8), as: KeywordServerClient.Visibility.self)
        XCTAssertEqual(v.score, 42.5)
        XCTAssertEqual(v.keywords.first?.position, 3)
    }
}

final class ChartDepthTests: XCTestCase {
    func testDeviceNames() {
        XCTAssertEqual(ChartKind.topFree.serviceName(for: .ipad), "topfreeipad")
        XCTAssertEqual(ChartKind.topGrossing.serviceName(for: .iphone), "topgrossing")
        XCTAssertEqual(ChartKind.topPaid.feedName(for: .ipad), "toppaidipadapplications")
        XCTAssertTrue(AppStoreClient.chartURL(.topFree, country: "us", categoryId: 7012, device: .ipad).absoluteString
            .hasSuffix("/us/rss/topfreeipadapplications/limit=100/genre=7012/json"))
        XCTAssertEqual(ChartKind.topFree.depth, 200)
        XCTAssertEqual(ChartKind.topPaid.depth, 100)
    }

    func testGameSubcategories() {
        XCTAssertEqual(AppCategory.gameSubcategories.count, 18)
        XCTAssertEqual(AppCategory.find(7012)?.name, "Puzzle")
        XCTAssertTrue(AppCategory.find(7012)!.isGameSubcategory)
        XCTAssertEqual(AppCategory.find(6014)?.name, "Games")
        XCTAssertFalse(AppCategory.find(6014)!.isGameSubcategory)
    }

    func testDecodeChartAndRank() throws {
        let ids = (1...200).map { 1000 + $0 }
        let json = #"{"ok":true,"ids":\#(ids),"at":"2026-12-15T17:51:30.24+00:00","recorded":true}"#
        let r = try ChartRankClient.decodeChart(Data(json.utf8))
        XCTAssertEqual(r.ids.count, 200)
        XCTAssertNotNil(r.at)
        // An app at #140 keeps its rank even when an earlier id has no lookup result.
        var apps: [Int: StoreApp] = [:]
        for id in ids where id != 1005 {
            apps[id] = StoreApp(id: id, name: "App \(id)", developer: "Dev")
        }
        let entries = ChartEntry.ranked(ids: ids, apps: apps)
        XCTAssertEqual(entries.count, 199)
        XCTAssertEqual(entries.first { $0.id == 1140 }?.rank, 140)
        XCTAssertEqual(entries.last?.rank, 200)
    }

    func testWhereDecodesIpad() throws {
        let json = #"{"ok":true,"at":null,"apps":{"42":{"us":{"topfree":3,"topfreeipad":140}}}}"#
        let r = try ChartRankClient.decodeWhere(Data(json.utf8))
        XCTAssertEqual(r[42]?["us"]?.ipadRank(.topFree), 140)
        XCTAssertEqual(r[42]?["us"]?.rank(.topFree), 3)
    }
}
