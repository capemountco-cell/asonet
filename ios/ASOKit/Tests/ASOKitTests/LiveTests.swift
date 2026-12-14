import XCTest
@testable import ASOKit
/// Live checks against Apple and the aso-sync function. Skipped unless ASO_LIVE=1.
final class LiveTests: XCTestCase {
    override func setUpWithError() throws {
        try XCTSkipUnless(ProcessInfo.processInfo.environment["ASO_LIVE"] == "1")
    }

    func testAnalyze() async throws {
        let a = try await AppStoreClient().analyze("photo editor", country: "us")
        XCTAssertGreaterThan(a.score.resultCount, 10)
        print("LIVE", a.score, a.suggest)
    }

    func testCloudSyncRoundTrip() async throws {
        let id = "test-" + UUID().uuidString
        let client = CloudSyncClient(endpoint: URL(string: "https://qxicmbqqyedtggaowvrr.supabase.co/functions/v1/aso-sync")!,
                                     anonKey: ProcessInfo.processInfo.environment["ASO_ANON"] ?? "",
                                     deviceId: id, deviceSecret: UUID().uuidString + UUID().uuidString)
        let restoredEmpty = try await client.restore()
        XCTAssertNil(restoredEmpty)
        let backup = WorkspaceBackup(exportedAt: Date(timeIntervalSince1970: 1_700_000_000), apps: [
            .init(appId: 1, country: "us", name: "A", developer: "D", iconURL: nil, addedAt: Date(timeIntervalSince1970: 1_700_000_000),
                  competitorIds: [], draftTitle: "", draftSubtitle: "", draftKeywords: "", keywords: [])])
        try await client.backup(backup)
        let restored = try await client.restore()
        XCTAssertEqual(restored, backup)
        let wrong = CloudSyncClient(endpoint: client.endpoint, anonKey: client.anonKey, deviceId: id, deviceSecret: String(repeating: "x", count: 40))
        do { _ = try await wrong.restore(); XCTFail("should reject") } catch { print("LIVE rejected:", error.localizedDescription) }
        print("LIVE sync ok", id)
    }
}
