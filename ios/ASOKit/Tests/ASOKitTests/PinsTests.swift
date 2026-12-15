import XCTest
@testable import ASOKit

final class PinsTests: XCTestCase {
    func testToggleAddsThenRemoves() {
        let k = Pins.key(appId: 7, country: "US")
        XCTAssertEqual(k, "7|us")
        let once = Pins.toggle(k, in: ["1|us"])
        XCTAssertEqual(once, ["1|us", "7|us"])
        XCTAssertEqual(Pins.toggle(k, in: once), ["1|us"])
    }

    func testOrderPutsPinnedFirstInPinOrder() {
        let items = [1, 2, 3, 4]
        let r = Pins.order(items, pins: ["4|us", "2|us", "9|us"]) { Pins.key(appId: $0, country: "us") }
        XCTAssertEqual(r.pinned, [4, 2])
        XCTAssertEqual(r.others, [1, 3])
    }

    func testBackupKeepsPins() throws {
        let b = WorkspaceBackup(exportedAt: Date(timeIntervalSince1970: 0), apps: [], pinnedApps: ["1|us"])
        XCTAssertEqual(try WorkspaceBackup.decode(b.encoded()).pinnedApps, ["1|us"])
        let old = #"{"version":1,"exportedAt":"2024-01-01T00:00:00Z","apps":[]}"#
        XCTAssertNil(try WorkspaceBackup.decode(Data(old.utf8)).pinnedApps)
    }
}
