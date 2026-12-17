import XCTest
@testable import DroidHUDCore
#if canImport(CoreGraphics)
import CoreGraphics
#endif

final class BattleLayoutTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_000_000)

    func d(_ id: String, _ s: ModeStatus, ws: String? = nil, p: Double? = nil, tokens: Int? = nil, ago: Double = 0,
           started: Double? = nil) -> ModeDroid {
        ModeDroid(id: id, title: id.uppercased(), status: s, workstream: ws, startedAt: started.map { now.addingTimeInterval(-$0) },
                  lastActivity: now.addingTimeInterval(-ago), progress: p, tokens: tokens)
    }

    func testEmpty() {
        XCTAssertTrue(BattleLayout.party([], now: now).isEmpty)
        XCTAssertTrue(BattleLayout.enemies([], now: now).isEmpty)
        XCTAssertTrue(BattleLayout.log([], limit: 4).isEmpty)
    }

    func testHPAndMP() {
        XCTAssertEqual(BattleLayout.hp(d("a", .working, p: 0.4), now: now), 0.4)
        XCTAssertNil(BattleLayout.hp(d("a", .working), now: now))
        XCTAssertNil(BattleLayout.hp(d("a", .idle, started: 3600), now: now))
        XCTAssertEqual(BattleLayout.hp(d("a", .working, started: 3600), now: now), 0.5)
        XCTAssertEqual(BattleLayout.hp(d("a", .waiting, started: 99_999), now: now), 0.95)
        XCTAssertEqual(BattleLayout.hp(d("a", .done), now: now), 1)
        XCTAssertEqual(BattleLayout.hp(d("a", .working, p: 3), now: now), 1)
        XCTAssertEqual(BattleLayout.mp(tokens: 250_000), 0.5)
        XCTAssertEqual(BattleLayout.mp(tokens: 9_000_000), 1)
        XCTAssertEqual(BattleLayout.mp(tokens: nil), 0)
        XCTAssertEqual(BattleLayout.mpText(128_400), "128k")
        XCTAssertEqual(BattleLayout.mpText(1_250_000), "1.2M")
        XCTAssertEqual(BattleLayout.mpText(940), "940")
        XCTAssertEqual(BattleLayout.mpText(nil), "--")
    }

    func testPartyOrderPutsCommandsFirst() {
        let party = BattleLayout.party([d("w", .working), d("q2", .waiting, ago: 10), d("x", .error), d("q1", .waiting, ago: 300),
                                        d("f", .done), d("i", .idle)], now: now)
        XCTAssertEqual(party.map(\.id), ["q1", "q2", "x", "w", "i", "f"])
    }

    func testEnemiesGroupByWorkstream() {
        let es = BattleLayout.enemies([d("a", .working, ws: "web", p: 0.5), d("b", .waiting, ws: "web"), d("c", .done, ws: "ops"),
                                       d("e", .working, p: 0.2), d("f", .working, ws: "api", p: 0.9)], now: now)
        XCTAssertEqual(es.map(\.name), ["web", "api", BattleLayout.unassignedName, "ops"])
        let web = es[0]
        XCTAssertEqual(web.total, 2)
        XCTAssertEqual(web.remaining, 2)
        XCTAssertEqual(web.hp, 0.75, accuracy: 1e-9)
        XCTAssertEqual(web.droidIDs, ["b", "a"])
        XCTAssertTrue(es[3].defeated)
        XCTAssertEqual(es[3].hp, 0)
    }

    func testLogNewestFirst() {
        let lines = BattleLayout.log([d("old", .done, ago: 500), d("q", .waiting, ago: 5), d("w", .working, ws: "web", p: 0.42, ago: 50)],
                                     limit: 2)
        XCTAssertEqual(lines.map(\.droidID), ["q", "w"])
        XCTAssertEqual(lines[0].text, "Q awaits your command!")
        XCTAssertTrue(lines[0].urgent)
        XCTAssertEqual(lines[1].text, "W attacks WEB! 42% dealt.")
        XCTAssertFalse(lines[1].urgent)
        XCTAssertEqual(BattleLayout.log([d("a", .idle)], limit: 0).count, 0)
    }

    func testStateWords() {
        XCTAssertEqual(ModeStatus.allCases.map(BattleLayout.stateWord), ["ATK", "CMD?", "DEF", "KO", "WIN"])
    }

    func testGridOverflow() {
        let g = BattleLayout.grid(count: 7, cols: 2, rows: 3, in: CGRect(x: 0, y: 0, width: 100, height: 90))
        XCTAssertEqual(g.centers.count, 6)
        XCTAssertEqual(g.hidden, 1)
        XCTAssertEqual(Double(g.centers[0].x), 25, accuracy: 1e-9)
        XCTAssertEqual(Double(g.centers[3].y), 45, accuracy: 1e-9)
        XCTAssertEqual(BattleLayout.grid(count: 0, cols: 0, rows: 0, in: .zero).centers.count, 0)
    }

    func testSixtyDroids() {
        let ds = ModeDroid.demo(count: 60)
        XCTAssertEqual(BattleLayout.party(ds, now: ModeDroid.demoNow).count, 60)
        XCTAssertEqual(BattleLayout.enemies(ds, now: ModeDroid.demoNow).map(\.total).reduce(0, +), 60)
    }
}
