import XCTest
@testable import DroidHUDCore

final class KitchenLayoutTests: XCTestCase {
    let now = ModeDroid.demoNow
    func ago(_ m: Double) -> Date { now.addingTimeInterval(-m * 60) }
    func d(_ id: String, _ s: ModeStatus, ws: String? = nil, start: Double? = nil, last: Double? = nil) -> ModeDroid {
        ModeDroid(id: id, title: id, status: s, workstream: ws, startedAt: start.map(ago), lastActivity: last.map(ago))
    }

    func testAskRailLongestWaitFirstAndPassMostRecentFirst() {
        let list = [d("a", .waiting, last: 5), d("b", .waiting, last: 30), d("c", .done, last: 50), d("e", .done, last: 2)]
        XCTAssertEqual(KitchenLayout.ask(list).map(\.id), ["b", "a"])
        XCTAssertEqual(KitchenLayout.pass(list).map(\.id), ["e", "c"])
    }

    func testStationsGroupByWorkstreamWithErrorsFirst() {
        let list = [d("w1", .working, ws: "web", start: 10), d("w2", .working, ws: "web", start: 40),
                    d("i1", .idle, ws: "web", last: 1), d("x", .error, ws: "billing", last: 3),
                    d("n", .working, start: 5), d("y", .waiting, ws: "web")]
        let s = KitchenLayout.stations(list)
        XCTAssertEqual(s.map(\.name), ["billing", "web", "Prep"])
        XCTAssertEqual(s[1].droids.map(\.id), ["w2", "w1", "i1"])
        let rails = KitchenLayout.rails(list)
        XCTAssertEqual(rails.first?.kind, .ask)
        XCTAssertEqual(rails.first?.droids.map(\.id), ["y"])
    }

    func testTimerAndHeat() {
        XCTAssertEqual(KitchenLayout.timer(nil), "—")
        XCTAssertEqual(KitchenLayout.timer(42), "0:42")
        XCTAssertEqual(KitchenLayout.timer(12 * 60 + 5), "12:05")
        XCTAssertEqual(KitchenLayout.timer(3900), "1h05")
        XCTAssertEqual(KitchenLayout.timer(3 * 86_400), "3d")
        XCTAssertEqual(KitchenLayout.heat(15 * 60), 0.5, accuracy: 1e-9)
        XCTAssertEqual(KitchenLayout.heat(5 * 3600), 1)
        XCTAssertEqual(KitchenLayout.elapsed(d("w", .working, start: 10, last: 1), now: now)!, 600, accuracy: 1e-9)
        XCTAssertEqual(KitchenLayout.elapsed(d("y", .waiting, start: 60, last: 2), now: now)!, 120, accuracy: 1e-9)
    }

    func testPerLine() {
        XCTAssertEqual(KitchenLayout.perLine(width: 300, ticket: 70, gap: 6), 4)
        XCTAssertEqual(KitchenLayout.perLine(width: 50, ticket: 70, gap: 6), 1)
        XCTAssertEqual(KitchenLayout.perLine(width: 0, ticket: 70, gap: 6), 0)
    }

    func testPlanMergesRailsThatDoNotFitAndGrowsCrowdedOnes() {
        let rails = (0..<6).map { i in
            KitchenLayout.Rail(kind: i == 0 ? .ask : .station, name: "r\(i)",
                               droids: (0..<(i == 0 ? 9 : 2)).map { d("r\(i)-\($0)", i == 0 ? .waiting : .working) })
        }
        let p = KitchenLayout.plan(rails, perLine: 4, height: 200, lineHeight: 40)
        XCTAssertEqual(p.rails.count, 5)
        XCTAssertEqual(p.rails.last?.name, KitchenLayout.otherStation)
        XCTAssertEqual(p.rails.last?.droids.count, 4)
        XCTAssertEqual(p.lines, [1, 1, 1, 1, 1])
        let roomy = KitchenLayout.plan(rails, perLine: 4, height: 400, lineHeight: 40)
        XCTAssertEqual(roomy.rails.count, 6)
        XCTAssertEqual(roomy.lines[0], 3)  // the ask rail grows first
        XCTAssertEqual(roomy.shown(0), 9)
        XCTAssertEqual(roomy.hidden(0), 0)
    }

    func testEveryTicketIsShownOrCountedAt0_1_12_60() {
        for n in [0, 1, 12, 60] {
            let all = ModeDroid.demo(count: n)
            let rails = KitchenLayout.rails(all)
            for (h, per) in [(40.0, 10), (200.0, 4), (520.0, 5)] {
                let p = KitchenLayout.plan(rails, perLine: per, height: h, lineHeight: 40)
                let counted = p.rails.indices.reduce(0) { $0 + p.shown($1) + p.hidden($1) }
                XCTAssertEqual(counted + KitchenLayout.pass(all).count, n, "n=\(n) h=\(h)")
                for i in p.rails.indices { XCTAssertLessThanOrEqual(p.shown(i), p.lines[i] * p.perLine) }
            }
        }
    }

    func testPlatesAndTally() {
        XCTAssertEqual(KitchenLayout.plates(3, width: 100, plate: 14, gap: 4).hidden, 0)
        let many = KitchenLayout.plates(20, width: 100, plate: 14, gap: 4)
        XCTAssertEqual(many.shown + many.hidden, 20)
        XCTAssertEqual(many.shown, 4)
        XCTAssertEqual(KitchenLayout.tally([]), "Kitchen closed")
        XCTAssertEqual(KitchenLayout.tally([d("a", .waiting), d("b", .working), d("c", .done)]),
                       "1 ask chef · 1 on the line · 1 served")
    }
}
