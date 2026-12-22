import XCTest
@testable import ASOKit

final class AppSEOTests: XCTestCase {
    func testDecodesReply() throws {
        let json = """
        {"ok":true,"cached":true,"at":"2026-12-22T10:00:00.000Z","country":"us",
         "metrics":{"pos1":3,"pos2to3":4,"pos4to10":10,"pos11to100":80,"keywords":97,"searchVolume":12345},
         "keywords":[{"keyword":"tiktok","volume":90500,"rank":1},{"keyword":"video","volume":null,"rank":7},{"keyword":"fun","volume":500,"rank":40}],
         "competitors":[{"appId":389801252,"sharedKeywords":120,"avgPosition":14.2,"keywords":500,"searchVolume":9000}]}
        """
        let seo = try AppSEOClient.decode(Data(json.utf8), status: 200)
        XCTAssertEqual(seo.metrics?.top10, 17)
        XCTAssertEqual(seo.keywords.count, 3)
        XCTAssertNil(seo.keywords[1].volume)
        XCTAssertEqual(seo.top10Volume, 90500)
        XCTAssertEqual(seo.competitors.first?.appId, 389801252)
        XCTAssertNotNil(seo.at)
    }

    func testNoCredit() {
        let body = Data(#"{"ok":false,"code":"no_credit","error":"paused"}"#.utf8)
        XCTAssertThrowsError(try AppSEOClient.decode(body, status: 402)) { XCTAssertEqual($0 as? AppSEOError, .noCredit) }
        let other = Data(#"{"ok":false,"error":"Nope"}"#.utf8)
        XCTAssertThrowsError(try AppSEOClient.decode(other, status: 502)) { XCTAssertEqual($0 as? AppSEOError, .server("Nope")) }
    }

    func testMissingMetrics() throws {
        let seo = try AppSEOClient.decode(Data(#"{"country":"us","metrics":null,"keywords":[],"competitors":[]}"#.utf8), status: 200)
        XCTAssertNil(seo.metrics)
        XCTAssertEqual(seo.top10Volume, 0)
    }
}
