import XCTest
@testable import DroidHUDCore

final class KitchenLayoutTests: XCTestCase {
    let now = ModeDroid.demoNow
    func ago(_ m: Double) -> Date { now.addingTimeInterval(-m * 60) }
    func d(_ id: String, _ s: ModeStatus, ws: String? = nil, start: Double? = nil, last: Double? = nil,
           title: String? = nil) -> ModeDroid {
        ModeDroid(id: id, title: title ?? id, status: s, workstream: ws, startedAt: start.map(ago), lastActivity: last.map(ago))
    }

    func testAskRailLongestWaitFirstAndPassMostRecentFirst() {
        let list = [d("a", .waiting, last: 5), d("b", .waiting, last: 30), d("c", .done, last: 50), d("e", .done, last: 2)]
        XCTAssertEqual(KitchenLayout.ask(list).map(\.id), ["b", "a"])
        XCTAssertEqual(KitchenLayout.pass(list).map(\.id), ["e", "c"])
    }

    func testOnlyCookingAndStuckDroidsAreTickets() {
        let list = [d("w1", .working, ws: "web", start: 10), d("w2", .working, ws: "web", start: 40),
                    d("i1", .idle, ws: "web", last: 1), d("x", .error, ws: "billing", last: 3),
                    d("n", .working, start: 5), d("y", .waiting, ws: "web"), d("i2", .idle, ws: "ops")]
        let s = KitchenLayout.stations(list)
        XCTAssertEqual(s.map(\.name), ["billing", "web", KitchenLayout.noStation])
        XCTAssertEqual(s[1].droids.map(\.id), ["w2", "w1"])
        let rails = KitchenLayout.rails(list)
        XCTAssertEqual(rails.first?.kind, .ask)
        XCTAssertEqual(rails.first?.droids.map(\.id), ["y"])
        XCTAssertFalse(rails.flatMap(\.droids).contains { $0.status == .idle })
        XCTAssertEqual(KitchenLayout.resting(list).count, 2)
    }

    func testNoAskRailWhenNobodyNeedsYou() {
        XCTAssertNil(KitchenLayout.rails([d("w", .working, ws: "a")]).first { $0.kind == .ask })
    }

    func testTicketTitlesDropASharedPrefixOnly() {
        let list = [d("a", .working, title: "Mac views: Radar, RTS"), d("b", .working, title: "Mac views: Subway"),
                    d("c", .working, title: "Fix: login"), d("e", .idle, title: "Plain title")]
        let t = KitchenLayout.ticketTitles(list)
        XCTAssertEqual(t["a"], "Radar, RTS")
        XCTAssertEqual(t["b"], "Subway")
        XCTAssertEqual(t["c"], "Fix: login")
        XCTAssertEqual(t["e"], "Plain title")
    }

    func testTimerAndTick() {
        XCTAssertEqual(KitchenLayout.timer(nil), "")
        XCTAssertEqual(KitchenLayout.timer(42), "0:42")
        XCTAssertEqual(KitchenLayout.timer(12 * 60 + 5), "12:05")
        XCTAssertEqual(KitchenLayout.timer(3900), "1h05")
        XCTAssertEqual(KitchenLayout.timer(3 * 86_400), "3d")
        XCTAssertEqual(KitchenLayout.elapsed(d("w", .working, start: 10, last: 1), now: now)!, 600, accuracy: 1e-9)
        XCTAssertEqual(KitchenLayout.elapsed(d("y", .waiting, start: 60, last: 2), now: now)!, 120, accuracy: 1e-9)
        XCTAssertEqual(KitchenLayout.tick([5000, 42]), 1)
        XCTAssertEqual(KitchenLayout.tick([5000, nil]), 60)
    }

    func testCalmKitchenSaysNoZeros() {
        let calm = [d("w", .working), d("i", .idle), d("i2", .idle)]
        XCTAssertEqual(KitchenLayout.headline(calm).map(\.word), ["cooking"])
        XCTAssertEqual(KitchenLayout.footer(calm), "2 resting")
        XCTAssertNil(KitchenLayout.footer([d("w", .working)]))
        XCTAssertEqual(KitchenLayout.summary(calm), "1 cooking, 2 resting")
        XCTAssertEqual(KitchenLayout.summary([]), "Kitchen closed")
        let busy = [d("a", .waiting), d("x", .error), d("x2", .error), d("f", .done)]
        XCTAssertEqual(KitchenLayout.headline(busy).map { "\($0.count) \($0.word)" }, ["1 ask chef", "2 errors"])
        XCTAssertEqual(KitchenLayout.footer(busy), "1 served")
    }

    func testFit() {
        let f = KitchenLayout.fit(width: 272, minTicket: 120, gap: 6)
        XCTAssertEqual(f.perLine, 2)
        XCTAssertEqual(f.ticket, 133, accuracy: 1e-9)
        XCTAssertEqual(KitchenLayout.fit(width: 100, minTicket: 120, gap: 6).perLine, 1)
        XCTAssertEqual(KitchenLayout.fit(width: 0, minTicket: 120, gap: 6).perLine, 0)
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
        let roomy = KitchenLayout.plan(rails, perLine: 4, height: 400, lineHeight: 40)
        XCTAssertEqual(roomy.rails.count, 6)
        XCTAssertEqual(roomy.lines[0], 3)  // the ask rail grows first
        XCTAssertEqual(roomy.shown(0), 9)
        // One ticket per line still shows a ticket; the overflow is only counted.
        let narrow = KitchenLayout.plan(rails, perLine: 1, height: 200, lineHeight: 40)
        XCTAssertEqual(narrow.shown(0), narrow.lines[0])
        XCTAssertEqual(narrow.hidden(0), 9 - narrow.lines[0])
    }

    func testEveryDroidIsShownOrCountedAt0_1_12_60() {
        for n in [0, 1, 12, 60] {
            let all = ModeDroid.demo(count: n)
            let rails = KitchenLayout.rails(all)
            for (h, per) in [(40.0, 10), (200.0, 2), (520.0, 3)] {
                let p = KitchenLayout.plan(rails, perLine: per, height: h, lineHeight: 40)
                let counted = p.rails.indices.reduce(0) { $0 + p.shown($1) + p.hidden($1) }
                XCTAssertEqual(counted + KitchenLayout.pass(all).count + KitchenLayout.resting(all).count, n, "n=\(n) h=\(h)")
                for i in p.rails.indices { XCTAssertLessThanOrEqual(p.shown(i), p.lines[i] * p.perLine) }
            }
        }
    }
}
