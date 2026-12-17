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
        XCTAssertEqual(p.lines[0], 3)  // the ask rail gets every line it needs first
        XCTAssertEqual(p.shown(0), 9)
        XCTAssertEqual(p.rails.map(\.name), ["r0", "r1", KitchenLayout.otherStation])
        XCTAssertEqual(p.rails.last?.droids.count, 8)
        let roomy = KitchenLayout.plan(rails, perLine: 4, height: 400, lineHeight: 40)
        XCTAssertEqual(roomy.rails.count, 6)
        XCTAssertEqual(roomy.shown(0), 9)
        // With no room left after the needs-you tickets, stations are dropped and counted, never the reverse.
        let narrow = KitchenLayout.plan(rails, perLine: 1, height: 200, lineHeight: 40)
        XCTAssertEqual(narrow.rails.map(\.name), ["r0"])
        XCTAssertEqual(narrow.shown(0), 5)
        XCTAssertEqual(narrow.dropped, 10)
    }

    /// 296×445 compact: 12pt padding, footer room 32, 18pt rail labels, cards 32pt (48pt when the title
    /// wraps) plus a 5pt clip and 4pt gap.
    private func live(_ rails: [KitchenLayout.Rail], tall: Set<String> = []) -> KitchenLayout.Plan {
        KitchenLayout.plan(rails, perLine: 1, height: 445 - 24 - 32, railOverhead: 18) { tall.contains($0.id) ? 57 : 41 }
    }

    func testTwoWaitingAndFourBusyStationsAllShowAt296x445() {
        let waiting = [d("a1", .waiting, ws: "pay", last: 3), d("a2", .waiting, ws: "web", last: 1)]
        let busy = ["hud", "pay", "web", "ops"].flatMap { ws in (0..<3).map { d("\(ws)\($0)", .working, ws: ws, start: 10) } }
        let p = live(KitchenLayout.rails(waiting + busy + [d("x", .error, ws: "ops", last: 2)]), tall: ["a1"])
        XCTAssertEqual(p.rails.first?.kind, .ask)
        XCTAssertEqual(p.shown(0), 2)
        XCTAssertEqual(p.hidden(0), 0)
        XCTAssertEqual(p.rails.dropFirst().map(\.name), ["ops", "hud", "pay", "web"])
        XCTAssertTrue(p.rails.indices.allSatisfy { p.shown($0) >= 1 })
        XCTAssertEqual(p.dropped, 0)
    }

    func testNeedsYouIsNeverHiddenWhileAWorkingTicketShows() {
        let waiting = (0..<8).map { d("a\($0)", .waiting, last: Double($0)) }
        let busy = (0..<6).map { d("w\($0)", .working, ws: "hud", start: 10) }
        let p = live(KitchenLayout.rails(waiting + busy))
        XCTAssertEqual(p.shown(0), 8)
        let stationShown = p.rails.indices.dropFirst().reduce(0) { $0 + p.shown($1) }
        XCTAssertTrue(stationShown == 0 || p.hidden(0) == 0)
        XCTAssertEqual(stationShown + p.rails.indices.dropFirst().reduce(0) { $0 + p.hidden($1) } + p.dropped, 6)
    }

    func testQuietStationsAreThoseWithOnlyRestingDroids() {
        let list = [d("w", .working, ws: "busy"), d("i1", .idle, ws: "busy"), d("i2", .idle, ws: "prep"),
                    d("i3", .idle, ws: "prep"), d("i4", .idle, ws: "ops"), d("a", .waiting, ws: "ops"),
                    d("s", .done, ws: "ops")]
        XCTAssertEqual(KitchenLayout.quiet(list), [.init(name: "prep", resting: 2), .init(name: "ops", resting: 1)])
        XCTAssertEqual(KitchenLayout.footer(list), "4 resting · 1 served")
        XCTAssertEqual(KitchenLayout.footer(list, shown: 3), "1 more resting · 1 served")
    }

    /// The live fleet's calm shape at 296×445: one busy station with 12 cooking, five quiet ones.
    func testCalmFleetShowsEveryQuietStationAt296x445() {
        let busy = (0..<12).map { d("w\($0)", .working, ws: "droid-hud", start: Double($0)) }
        let resting = ["prep", "research", "security", "ops", "web"].enumerated().flatMap { i, ws in
            (0...i).map { d("\(ws)-\($0)", .idle, ws: ws) }
        }
        let all = busy + resting
        let quiet = KitchenLayout.quiet(all)
        XCTAssertEqual(quiet.count, 5)
        // Compact metrics: 12pt padding, 32pt one-line cards with 5pt clip and 4pt gap, 18pt labels,
        // 24pt footer plus 8pt spacing, no header on a calm day.
        let fit = KitchenLayout.fit(width: 296 - 24, minTicket: 200, gap: 4)
        XCTAssertEqual(fit.perLine, 1)
        let plan = KitchenLayout.plan(KitchenLayout.rails(all), perLine: fit.perLine, height: 445 - 24 - 24 - 8,
                                      lineHeight: 32 + 5 + 4, railOverhead: 18, quiet: quiet.count, quietHeight: 18)
        XCTAssertEqual(plan.rails.map(\.name), ["droid-hud"])
        XCTAssertEqual(plan.quiet, 5)
        XCTAssertGreaterThanOrEqual(plan.shown(0), 6)
        XCTAssertNil(KitchenLayout.footer(all, shown: quiet.reduce(0) { $0 + $1.resting }))
        // Short on room, quiet rows fold into the footer before the busy station loses its ticket.
        let tight = KitchenLayout.plan(KitchenLayout.rails(all), perLine: 1, height: 100, lineHeight: 41,
                                       railOverhead: 18, quiet: 5, quietHeight: 18)
        XCTAssertEqual(tight.shown(0), 1)
        XCTAssertEqual(tight.quiet, 2)
    }

    func testEveryDroidIsShownOrCountedAt0_1_12_60() {
        for n in [0, 1, 12, 60] {
            let all = ModeDroid.demo(count: n)
            let rails = KitchenLayout.rails(all)
            for (h, per) in [(40.0, 10), (200.0, 2), (520.0, 3)] {
                let p = KitchenLayout.plan(rails, perLine: per, height: h, lineHeight: 40)
                let counted = p.rails.indices.reduce(0) { $0 + p.shown($1) + p.hidden($1) } + p.dropped
                XCTAssertEqual(counted + KitchenLayout.pass(all).count + KitchenLayout.resting(all).count, n, "n=\(n) h=\(h)")
                for i in p.rails.indices { XCTAssertLessThanOrEqual(p.shown(i), p.lines[i] * p.perLine) }
            }
        }
    }
    /// The live window on real data: one busy station with 12 cooking (some titles wrap), five quiet
    /// stations, and nothing for the bottom line, so its room goes to tickets.
    func testNoRailShowsMoreWhileAnotherTicketFits() {
        let busy = (0..<12).map { d("w\($0)", .working, ws: "droid-hud", start: Double($0)) }
        let resting = [("sec", 7), ("none", 3), ("research", 2), ("migration", 1), ("local", 1)].flatMap { (s: (String, Int)) -> [ModeDroid] in
            (0..<s.1).map { d("\(s.0)-\($0)", .idle, ws: s.0) }
        }
        let all = busy + resting
        let quiet = KitchenLayout.quiet(all)
        let tall: Set<String> = ["w3", "w5", "w8"]
        func cost(_ x: ModeDroid) -> Double { tall.contains(x.id) ? 57 : 41 }
        let footerAlways = KitchenLayout.footer(all, shown: quiet.reduce(0) { $0 + $1.resting }) != nil
        XCTAssertFalse(footerAlways)
        for h in stride(from: 200.0, through: 700, by: 7) {
            let p = KitchenLayout.plan(KitchenLayout.rails(all), perLine: 1, height: h, railOverhead: 18,
                                       quiet: quiet.count, quietHeight: 22, footer: 32, footerAlways: footerAlways,
                                       lineHeight: cost)
            for i in p.rails.indices where p.hidden(i) > 0 {
                let next = p.rails[i].droids[p.shown(i)]
                XCTAssertLessThan(p.spare, cost(next), "h=\(h): +\(p.hidden(i)) with \(p.spare)pt left")
            }
            XCTAssertGreaterThanOrEqual(p.spare, 0, "h=\(h)")
        }
        // 296×445 live window: 401pt below the title bar, 12pt padding. Without a bottom line to reserve,
        // the station shows a ticket more than it did with 32pt held back.
        let live = KitchenLayout.plan(KitchenLayout.rails(all), perLine: 1, height: 401 - 24, railOverhead: 18,
                                      quiet: quiet.count, quietHeight: 22, footer: 32, lineHeight: cost)
        let reserved = KitchenLayout.plan(KitchenLayout.rails(all), perLine: 1, height: 401 - 24 - 32,
                                          railOverhead: 18, quiet: quiet.count, quietHeight: 22, lineHeight: cost)
        XCTAssertEqual(live.quiet, 5)
        XCTAssertGreaterThan(live.shown(0), reserved.shown(0))
    }

    func testBottomLineIsReservedOnlyWhenItShows() {
        let busy = (0..<12).map { d("w\($0)", .working, ws: "hud", start: Double($0)) }
        let quiet = (0..<6).map { d("q\($0)", .idle, ws: "q\($0)") }
        // Not every quiet row fits, so the bottom line will show and its room is held back.
        let p = KitchenLayout.plan(KitchenLayout.rails(busy + quiet), perLine: 1, height: 120, railOverhead: 18,
                                   quiet: 6, quietHeight: 22, footer: 32, lineHeight: { _ in 41 })
        XCTAssertLessThan(p.quiet, 6)
        XCTAssertLessThanOrEqual(18 + 41 * Double(p.shown(0)) + 22 * Double(p.quiet), 120 - 32)
        // A served droid always puts a bottom line up.
        let served = KitchenLayout.plan(KitchenLayout.rails(busy), perLine: 1, height: 200, railOverhead: 18,
                                        footer: 32, footerAlways: true, lineHeight: { _ in 41 })
        XCTAssertEqual(served.shown(0), 3)
    }
}
