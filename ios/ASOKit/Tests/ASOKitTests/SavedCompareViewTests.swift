import XCTest
@testable import ASOKit

final class SavedCompareViewTests: XCTestCase {
    func testSuggestedLabel() {
        XCTAssertEqual(SavedCompareView.suggestedLabel(appNames: [], metric: "chart", term: nil), "Comparison")
        XCTAssertEqual(SavedCompareView.suggestedLabel(appNames: ["frenzy"], metric: "chart", term: nil), "frenzy")
        XCTAssertEqual(SavedCompareView.suggestedLabel(appNames: ["frenzy", "PineDrama"], metric: "chart", term: nil), "frenzy vs PineDrama")
        XCTAssertEqual(SavedCompareView.suggestedLabel(appNames: ["frenzy", "PineDrama", "Shop", "OMG"], metric: "chart", term: "x"), "frenzy vs 3 others")
        XCTAssertEqual(SavedCompareView.suggestedLabel(appNames: ["A", "B"], metric: "keyword", term: "photo"), "A vs B · “photo”")
    }

    func testCleanLabel() {
        XCTAssertEqual(SavedCompareView.cleanLabel("  Social   video \n US ", fallback: "x"), "Social video US")
        XCTAssertEqual(SavedCompareView.cleanLabel("   ", fallback: "frenzy vs 6 others"), "frenzy vs 6 others")
        XCTAssertEqual(SavedCompareView.cleanLabel(String(repeating: "a", count: 200), fallback: "").count, 80)
    }

    func testUpsertReplacesAndSortsNewestFirst() {
        let old = SavedCompareView(id: "a", label: "Old", savedAt: Date(timeIntervalSince1970: 100), metric: "chart", country: "us", apps: [])
        let other = SavedCompareView(id: "b", label: "Other", savedAt: Date(timeIntervalSince1970: 200), metric: "chart", country: "us", apps: [])
        var renamed = old
        renamed.label = "Renamed"
        renamed.savedAt = Date(timeIntervalSince1970: 300)
        let list = SavedCompareView.upsert(renamed, into: [other, old])
        XCTAssertEqual(list.map(\.id), ["a", "b"])
        XCTAssertEqual(list.first?.label, "Renamed")
    }

    func testFilterMatchesLabelAppsAndTerm() {
        let v = SavedCompareView(label: "Social video", metric: "keyword", country: "us", term: "wishlist",
                                 apps: [.init(id: 1, name: "GoWish")])
        XCTAssertEqual(SavedCompareView.filter([v], query: "SOCIAL").count, 1)
        XCTAssertEqual(SavedCompareView.filter([v], query: "gowish").count, 1)
        XCTAssertEqual(SavedCompareView.filter([v], query: "wishl").count, 1)
        XCTAssertEqual(SavedCompareView.filter([v], query: "camera").count, 0)
        XCTAssertEqual(SavedCompareView.filter([v], query: " ").count, 1)
    }

    func testBackupRoundTripsViewsAndDecodesOldBackups() throws {
        let view = SavedCompareView(id: "v1", label: "Mine", savedAt: Date(timeIntervalSince1970: 1_700_000_000), metric: "chart",
                                    country: "us", extraCountries: ["gb"], chartKind: "topGrossing", category: true, range: "30d",
                                    apps: [.init(id: 42, name: "frenzy", iconURL: "https://x/y.png", genreId: 6016)])
        let backup = WorkspaceBackup(exportedAt: Date(timeIntervalSince1970: 1_700_000_000), apps: [], compareViews: [view])
        let decoded = try WorkspaceBackup.decode(backup.encoded())
        XCTAssertEqual(decoded, backup)

        let old = #"{"version":1,"exportedAt":"2024-01-01T00:00:00Z","apps":[]}"#
        let legacy = try WorkspaceBackup.decode(Data(old.utf8))
        XCTAssertNil(legacy.compareViews)
        // The web app writes optional fields as null.
        let web = #"{"version":1,"exportedAt":"2024-01-01T00:00:00Z","apps":[],"compareViews":[{"id":"w","label":"Web","savedAt":"2024-01-01T00:00:00Z","metric":"keyword","country":"us","extraCountries":[],"term":"photo","chartKind":null,"category":null,"range":null,"apps":[{"id":1,"name":"A","iconURL":null,"genreId":null}]}]}"#
        XCTAssertEqual(try WorkspaceBackup.decode(Data(web.utf8)).compareViews?.first?.term, "photo")
    }
}
