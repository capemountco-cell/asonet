import XCTest
import SwiftData
import ASOKit
@testable import ASO

@MainActor
final class AppModelTests: XCTestCase {
    private func makeModel() throws -> AppModel {
        let schema = Schema(ASOSchema.models)
        let container = try ModelContainer(for: schema, configurations: ModelConfiguration(schema: schema, isStoredInMemoryOnly: true))
        let defaults = UserDefaults(suiteName: "aso.tests.\(UUID().uuidString)")!
        let model = AppModel(context: ModelContext(container), defaults: defaults, identity: DeviceIdentity.generate())
        model.autoBackup = false
        return model
    }

    private func storeApp(_ id: Int, _ name: String = "Snap Photo Editor") -> StoreApp {
        StoreApp(id: id, name: name, developer: "Dev", description: "Edit photos. Photo filters and collage maker. Photo filters for selfies.")
    }

    func testAddAppSeedsKeywordsAndDedupes() throws {
        let model = try makeModel()
        let app = model.addApp(storeApp(1), country: "us")
        XCTAssertFalse(app.keywords.isEmpty, "starter keywords from metadata")
        let again = model.addApp(storeApp(1), country: "us")
        XCTAssertEqual(app.persistentModelID, again.persistentModelID)
        XCTAssertEqual(model.apps().count, 1)
        model.addApp(storeApp(1), country: "gb")
        XCTAssertEqual(model.apps().count, 2, "same app in another country is tracked separately")
    }

    func testAddKeywordsNormalisesAndRejectsBadInput() throws {
        let model = try makeModel()
        let app = model.addApp(storeApp(1), country: "us", seedKeywords: false)
        let added = model.addKeywords(["Photo Editor", "photo editor", "  ", "a", "one two three four five six", "Collage!"], to: app)
        XCTAssertEqual(added, 2)
        XCTAssertEqual(Set(app.keywords.map(\.term)), ["photo editor", "collage"])
        XCTAssertEqual(AppModel.parseKeywordInput("a, b\nc;d"), ["a", "b", "c", "d"])
    }

    func testRecordRanksAndChange() throws {
        let model = try makeModel()
        let app = model.addApp(storeApp(42), country: "us", seedKeywords: false)
        model.addCompetitor(storeApp(7, "Rival"), to: app)
        model.addKeywords(["photo editor"], to: app)
        let keyword = try XCTUnwrap(app.keywords.first)
        let results = [storeApp(7, "Rival"), storeApp(3, "X"), storeApp(42)]
        let yesterday = Date().addingTimeInterval(-86_400)
        model.record(results: [storeApp(9)] + results + [storeApp(10)], for: keyword, in: app, at: yesterday)
        model.record(results: results, for: keyword, in: app)
        XCTAssertEqual(keyword.currentPosition, 3)
        XCTAssertEqual(keyword.change, 1, "moved from #4 to #3")
        XCTAssertEqual(keyword.competitorPositions[7], 1)
        // Re-checking the same day replaces the snapshot.
        model.record(results: [storeApp(42)], for: keyword, in: app)
        XCTAssertEqual(keyword.snapshots.count, 2)
        XCTAssertEqual(keyword.currentPosition, 1)
        XCTAssertGreaterThan(app.visibility, 0)
        XCTAssertEqual(app.visibilityHistory(days: 7).count, 2)
    }

    func testBackupRoundTrip() throws {
        let model = try makeModel()
        let app = model.addApp(storeApp(42), country: "us", seedKeywords: false)
        model.addCompetitor(storeApp(7, "Rival"), to: app)
        model.addKeywords(["photo editor", "collage"], to: app)
        app.draftKeywords = "filters,selfie"
        let keyword = try XCTUnwrap(app.keywords.first { $0.term == "photo editor" })
        model.record(results: [storeApp(7), storeApp(42)], for: keyword, in: app)
        model.apply(score: KeywordScore(volume: 50, difficulty: 40, opportunity: 60, resultCount: 200), to: keyword)

        let backup = model.makeBackup()
        let data = try backup.encoded()
        let other = try makeModel()
        other.importBackup(try WorkspaceBackup.decode(data))
        let restored = try XCTUnwrap(other.apps().first)
        XCTAssertEqual(restored.appId, 42)
        XCTAssertEqual(restored.draftKeywords, "filters,selfie")
        XCTAssertEqual(restored.competitors.map(\.id), [7])
        let rk = try XCTUnwrap(restored.keywords.first { $0.term == "photo editor" })
        XCTAssertEqual(rk.currentPosition, 2)
        XCTAssertEqual(rk.volume, 50)
        XCTAssertEqual(rk.competitorPositions[7], 1)
        XCTAssertEqual(other.makeBackup().apps.first?.keywords.count, 2)
    }

    func testRecoveryCodeParsing() {
        let id = DeviceIdentity.generate()
        XCTAssertEqual(DeviceIdentity.parse(recoveryCode: "  \(id.recoveryCode)\n"), id)
        XCTAssertNil(DeviceIdentity.parse(recoveryCode: "nope"))
        XCTAssertNil(DeviceIdentity.parse(recoveryCode: "ASO1-short.secret"))
    }

    func testDeleteAppCascades() throws {
        let model = try makeModel()
        let app = model.addApp(storeApp(1), country: "us", seedKeywords: false)
        model.addKeywords(["photo editor"], to: app)
        model.deleteApp(app)
        XCTAssertTrue(model.apps().isEmpty)
        XCTAssertEqual(try model.context.fetchCount(FetchDescriptor<TrackedKeyword>()), 0)
    }

    func testLaunchOptionsParsing() {
        let o = LaunchOptions.parse(["ASO", "-seedApps", "1, 2,x", "-seedKeywords", "learn spanish, language", "-screen", "app-metadata", "-seedCompetitors", "2", "-chartCategory", "6018", "-chartRange", "72H", "-research"])
        XCTAssertEqual(o.chartRange, "72H")
        XCTAssertEqual(o.seedApps, [1, 2])
        XCTAssertEqual(o.seedKeywords, ["learn spanish", "language"])
        XCTAssertEqual(o.screen, "app-metadata")
        XCTAssertEqual(o.seedCompetitors, 2)
        XCTAssertEqual(o.chartCategory, 6018)
        XCTAssertNil(o.research, "flag without a value is ignored")
        XCTAssertTrue(LaunchOptions.parse(["ASO"]).isEmpty)
    }

    func testMoversFiltersAndSorting() throws {
        let model = try makeModel()
        let app = model.addApp(storeApp(42), country: "us", seedKeywords: false)
        model.addKeywords(["alpha", "beta", "gamma"], to: app)
        let yesterday = Date().addingTimeInterval(-86_400)
        let k = Dictionary(uniqueKeysWithValues: app.keywords.map { ($0.term, $0) })
        let filler = (100..<130).map { storeApp($0, "Filler \($0)") }
        // alpha: #10 -> #2 (up 8); beta: #3 -> #20 (down 17); gamma: unranked both days.
        model.record(results: Array(filler.prefix(9)) + [storeApp(42)], for: k["alpha"]!, in: app, at: yesterday)
        model.record(results: [storeApp(1), storeApp(42)], for: k["alpha"]!, in: app)
        model.record(results: Array(filler.prefix(2)) + [storeApp(42)], for: k["beta"]!, in: app, at: yesterday)
        model.record(results: Array(filler.prefix(19)) + [storeApp(42)], for: k["beta"]!, in: app)
        model.record(results: filler, for: k["gamma"]!, in: app)

        let movers = model.movers()
        XCTAssertEqual(movers.up.map(\.keyword.term), ["alpha"])
        XCTAssertEqual(movers.up.first?.change, 8)
        XCTAssertEqual(movers.down.map(\.keyword.term), ["beta"])
        XCTAssertEqual(KeywordFilter.top10.apply(app.keywords).map(\.term), ["alpha"])
        XCTAssertEqual(KeywordFilter.unranked.apply(app.keywords).map(\.term), ["gamma"])
        XCTAssertEqual(Set(KeywordFilter.movers.apply(app.keywords).map(\.term)), ["alpha", "beta"])
        XCTAssertEqual(KeywordSort.apply(.rank, to: app.keywords).map(\.term), ["alpha", "beta", "gamma"])
        XCTAssertEqual(KeywordSort.apply(.change, to: app.keywords).first?.term, "alpha")
        XCTAssertEqual(k["beta"]!.previousSnapshot?.position, 3)
        XCTAssertEqual(app.averagePosition, 11)
    }

    func testOpenRoutesSwitchSection() throws {
        let model = try makeModel()
        let app = model.addApp(storeApp(42), country: "us", seedKeywords: false)
        let id = app.persistentModelID
        model.section = .explore
        model.openApp(app)
        XCTAssertEqual(model.section, .today)
        if DS.isMac {
            XCTAssertEqual(model.sidebarApp, id)
            XCTAssertEqual(model.path(for: .today), [])
        } else {
            XCTAssertEqual(model.path(for: .today), [.app(id)])
        }
        func stack() -> [AppModel.Route] { DS.isMac ? model.appPath : model.path(for: .today) }
        model.openApp(app, tab: .keywords)
        XCTAssertEqual(stack().last, .searches(id))
        model.openApp(app, tab: .metadata)
        XCTAssertEqual(stack().last, .appTab(id, .metadata))
        model.open(.keyword(id))
        XCTAssertEqual(stack().count, DS.isMac ? 2 : 3)
        model.open(.research("habit tracker"), in: .explore)
        XCTAssertEqual(model.section, .explore)
        XCTAssertNil(model.sidebarApp)
        XCTAssertEqual(model.path(for: .explore), [.research("habit tracker")])
        model.closeApp()
        XCTAssertEqual(model.path(for: .today), [])
    }

    func testSearchSummaryInPlainWords() throws {
        let model = try makeModel()
        let app = model.addApp(storeApp(7), country: "us", seedKeywords: false)
        XCTAssertNil(AppView.searchSummary([]))
        model.addKeywords(["alpha", "beta"], to: app)
        XCTAssertEqual(AppView.searchSummary(app.keywords), "2 to check · pull down to check now")
        let mine = storeApp(7)
        let byTerm = app.keywords.sorted { $0.term < $1.term }
        model.record(results: [mine], for: byTerm[0], in: app)
        model.record(results: [storeApp(1), mine], for: byTerm[1], in: app)
        XCTAssertEqual(AppView.searchSummary(app.keywords), "2 checked · all in the top 2")
        model.record(results: [storeApp(1)], for: byTerm[1], in: app)
        XCTAssertEqual(AppView.searchSummary(app.keywords), "2 checked · 1 in the top 10")
        XCTAssertEqual(RankWords.place(1), "First result")
        XCTAssertEqual(RankWords.place(7), "In the top 10")
        XCTAssertEqual(RankWords.place(nil), "Not in the top 200")
        XCTAssertEqual(RankWords.change(3), "Up 3 places")
        XCTAssertEqual(RankWords.change(-1), "Down 1 place")
        XCTAssertNil(RankWords.change(0))
    }

    func testCountryListSearch() {
        XCTAssertEqual(CountryList.matches("").count, 174)
        XCTAssertEqual(CountryList.matches("JP").map(\.code), ["jp"])
        XCTAssertEqual(CountryList.matches("cote").map(\.code), ["ci"], "accents don't matter")
        XCTAssertTrue(CountryList.matches("guinea").map(\.code).contains("pg"))
        XCTAssertTrue(CountryList.matches("zzz").isEmpty)
    }
}
