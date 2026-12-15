import XCTest
@testable import ASOKit

final class MetaHistoryTests: XCTestCase {
    func testDecodesEveryKindOfChange() throws {
        let json = """
        {"appId":1,"country":"us","since":"2026-11-02T10:00:00.9323+00:00","checkedAt":"2026-12-15T12:14:16.962Z",
         "entries":[{"at":"2026-12-10T21:00:00Z","first":false,"snapshot":{"name":"B","developer":"D","iconUrl":"https://x/i.png/512x512bb.jpg",
           "iconHash":"00","description":"new","version":"2.0","releaseNotes":"Fixes","releasedAt":null,"genre":"Games","price":"Free",
           "screenshots":["https://x/2.png/392x696bb.jpg"],"ipadScreenshots":[]},
           "changes":[{"field":"name","before":"A","after":"B"},
                      {"field":"screenshots","before":["https://x/1.png/392x696bb.jpg"],"after":["https://x/2.png/392x696bb.jpg"]},
                      {"field":"version","before":"1.0","after":{"version":"2.0","notes":"Fixes"}},
                      {"field":"icon","before":null,"after":"https://x/i.png/512x512bb.jpg"}]},
          {"at":"2026-11-02T10:00:00.9323+00:00","first":true,"changes":[],"snapshot":{"name":"A","developer":"D","iconUrl":null,
           "iconHash":null,"description":"old","version":"1.0","releaseNotes":null,"releasedAt":null,"genre":"Games","price":"Free",
           "screenshots":[],"ipadScreenshots":[]}}]}
        """
        let h = try KeywordServerClient.decode(Data(json.utf8), as: MetaHistory.self)
        XCTAssertEqual(h.entries.count, 2)
        XCTAssertEqual(h.changeCount, 1)
        XCTAssertNotNil(h.since)
        let c = h.entries[0].changes
        XCTAssertEqual(c[0].before, .text("A"))
        XCTAssertEqual(c[1].after.images, ["https://x/2.png/392x696bb.jpg"])
        XCTAssertEqual(c[2].after, .version("2.0", notes: "Fixes"))
        XCTAssertEqual(c[3].before, .none)
        XCTAssertEqual(c[0].field.title, "Name changed")
    }

    func testStoreImageURLAsksForWidth() {
        XCTAssertEqual(storeImageURL("https://is1-ssl.mzstatic.com/image/thumb/P/1.png/392x696bb.jpg", width: 1200)?.absoluteString,
                       "https://is1-ssl.mzstatic.com/image/thumb/P/1.png/1200x0w.jpg")
    }

    func testLineAndWordDiff() {
        let l = TextDiff.lines("Fast\nFun\n\nFree", "Fast\nVery fun\nFree")
        XCTAssertEqual(l.removed, ["Fun"])
        XCTAssertEqual(l.added, ["Very fun"])
        let w = TextDiff.words("propel your interests today", "propel your curiosity today")
        XCTAssertEqual(w.map(\.text), ["propel your ", "interests", "curiosity", " today"])
        XCTAssertEqual(w.map(\.kind), [.same, .removed, .added, .same])
    }
}
