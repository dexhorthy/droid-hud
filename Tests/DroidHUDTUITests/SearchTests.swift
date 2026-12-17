import DroidHUDCore
import XCTest
@testable import DroidHUDTUI

final class SearchTests: XCTestCase {
    func render(_ m: TopModel, _ w: Int = 140, _ h: Int = 40) -> ScreenBuffer {
        TopRenderer(model: m, width: w, height: h, now: Fixture.now).render()
    }

    func type(_ m: inout TopModel, _ s: String) { for c in s { _ = m.handle(.char(c), now: Fixture.now) } }

    func testSearchFlowAgainstTheDemoClient() async throws {
        var (m, client) = try await Fixture.model()
        _ = m.handle(.char("f"), now: Fixture.now)
        XCTAssertEqual(m.mode, .search(SearchState()))
        XCTAssertEqual(m.handle(.enter, now: Fixture.now), [], "an empty query does nothing")
        type(&m, "checkout")
        XCTAssertTrue(render(m).plainText.contains("› checkout"))
        let effects = m.handle(.enter, now: Fixture.now)
        XCTAssertEqual(effects, [.search("checkout")])
        XCTAssertTrue(render(m).plainText.contains("Searching…"))

        let results = try await client.search("checkout", limit: 20)
        XCTAssertFalse(results.isEmpty)
        m.searchFinished(query: "older query", results: [], error: "nope")
        guard case .search(let stillLoading) = m.mode else { return XCTFail() }
        XCTAssertTrue(stillLoading.loading, "a stale result must not replace the current search")

        m.searchFinished(query: "checkout", results: results, error: nil)
        let text = render(m).plainText
        let first = try XCTUnwrap(m.snapshot.session(results[0].sessionId))
        XCTAssertTrue(text.contains(String(first.title.prefix(20))), text)
        XCTAssertTrue(text.contains("POST /api/v0/sessions/search"))

        XCTAssertEqual(m.handle(.enter, now: Fixture.now), [.loadMessages(first.id)])
        XCTAssertEqual(m.mode, .detail(first.id))
    }

    func testResultOutsideTheSnapshotOpensFactory() async throws {
        var (m, _) = try await Fixture.model()
        var s = SearchState(query: "old")
        s.editing = false
        let json = #"{"sessions":[{"sessionId":"ffffffff-0000-4000-8000-000000000000","updatedAt":1799900000000,"hits":[{"messageId":"m1","snippet":"an <b>old</b> thing"}]}]}"#
        s.results = try JSONDecoder().decode(SearchResponse.self, from: Data(json.utf8)).sessions
        m.mode = .search(s)
        let text = render(m).plainText
        XCTAssertTrue(text.contains("ffffffff  (not in the current list)"), text)
        XCTAssertFalse(text.contains("<b>"), "snippets are cleaned")
        let effects = m.handle(.enter, now: Fixture.now)
        guard case .open(let url)? = effects.first else { return XCTFail("\(effects)") }
        XCTAssertTrue(url.absoluteString.hasSuffix("ffffffff-0000-4000-8000-000000000000"))
    }

    func testFailedSearchSaysSoAndCanBeRetried() async throws {
        var (m, _) = try await Fixture.model()
        _ = m.handle(.char("f"), now: Fixture.now)
        type(&m, "x")
        _ = m.handle(.enter, now: Fixture.now)
        m.searchFinished(query: "x", results: [], error: "The API key was rejected (401)")
        XCTAssertTrue(render(m).plainText.contains("Search failed: The API key was rejected (401)"))
        _ = m.handle(.char("f"), now: Fixture.now)
        guard case .search(let s) = m.mode else { return XCTFail() }
        XCTAssertTrue(s.editing)
        XCTAssertEqual(s.query, "x")
        _ = m.handle(.escape, now: Fixture.now)
        XCTAssertEqual(m.mode, .normal)
    }

    func testSearchModalFitsEverySize() async throws {
        var (m, client) = try await Fixture.model()
        var s = SearchState(query: "the")
        s.editing = false
        s.results = try await client.search("the", limit: 20)
        m.mode = .search(s)
        for (w, h) in [(160, 45), (100, 30), (80, 24), (60, 18), (40, 12)] {
            let buf = render(m, w, h)
            XCTAssertEqual(buf.plainLines.count, h)
            for l in buf.plainLines { XCTAssertEqual(TextWidth.of(l), w) }
        }
    }
}
