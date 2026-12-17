import XCTest
@testable import DroidHUDCore

final class SolitaireLayoutTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_767_279_600)

    func card(_ id: String, _ status: SolitaireStatus, ws: String? = "droid-hud",
              startedAgo: TimeInterval = 600, activeAgo: TimeInterval = 60) -> SolitaireCardInput {
        SolitaireCardInput(id: id, status: status, workstream: ws,
                           startedAt: now.addingTimeInterval(-startedAgo),
                           lastActivity: now.addingTimeInterval(-activeAgo))
    }

    func fleet(_ n: Int) -> [SolitaireCardInput] {
        let statuses: [SolitaireStatus] = [.working, .waiting, .idle, .error, .done, .working]
        return (0..<n).map { i in
            card("d\(i)", statuses[i % statuses.count], ws: "ws\(i % 5)",
                 startedAgo: TimeInterval(60 * (i + 1) * 7), activeAgo: TimeInterval(60 * (i % 9) * 5))
        }
    }

    let sizes: [(SolitaireArrangement, CGSize)] = [
        (.strip, CGSize(width: 900, height: 60)), (.strip, CGSize(width: 1400, height: 120)),
        (.column, CGSize(width: 220, height: 700)), (.table, CGSize(width: 240, height: 240)),
        (.table, CGSize(width: 420, height: 520)), (.table, CGSize(width: 800, height: 600)),
    ]

    func testRankEncodesAge() {
        XCTAssertEqual(SolitaireRank.forAge(nil), 1)
        XCTAssertEqual(SolitaireRank.forAge(30), 1)
        XCTAssertEqual(SolitaireRank.forAge(60), 2)
        XCTAssertEqual(SolitaireRank.forAge(3600), 10)
        XCTAssertEqual(SolitaireRank.forAge(9 * 3600), 13)
        XCTAssertEqual(SolitaireRank.symbol(1), "A")
        XCTAssertEqual(SolitaireRank.symbol(7), "7")
        XCTAssertEqual(SolitaireRank.symbol(13), "K")
    }

    func testSuitIsStablePerWorkstream() {
        XCTAssertEqual(SolitaireSuit.of(workstream: "Droid-HUD"), SolitaireSuit.of(workstream: "droid-hud"))
        let suits = Set((0..<40).map { SolitaireSuit.of(workstream: "ws\($0)") })
        XCTAssertEqual(suits.count, 4, "hash spreads workstreams over every suit")
    }

    func testDoneDroidsBuildFoundationsFromAce() {
        let inputs = [card("a", .done, activeAgo: 300), card("b", .done, activeAgo: 10), card("c", .working)]
        let t = SolitaireLayout.layout(inputs, size: CGSize(width: 420, height: 520), arrangement: .table, now: now)
        let a = t.card("a")!, b = t.card("b")!
        XCTAssertTrue(a.place.isFoundation)
        XCTAssertEqual(a.rank, 1)
        XCTAssertEqual(b.rank, 2, "most recently finished lands on top")
        XCTAssertTrue(b.isTop)
        XCTAssertEqual(a.frame, b.frame)
        XCTAssertEqual(t.finishedCount, 2)
        XCTAssertEqual(t.card("c")!.place, .tableau(.working))
    }

    func testPileOrderPutsWhatMattersOnTop() {
        let waiting = [card("w-new", .waiting, activeAgo: 30), card("w-old", .waiting, activeAgo: 900)]
        XCTAssertEqual(SolitaireLayout.order(waiting, pile: .waiting, now: now).last?.id, "w-old")
        let working = [card("k-new", .working, activeAgo: 5), card("k-old", .working, activeAgo: 500)]
        XCTAssertEqual(SolitaireLayout.order(working, pile: .working, now: now).last?.id, "k-new")
        let idle = [card("fresh", .idle, activeAgo: 60), card("stale", .idle, activeAgo: 7200)]
        let ordered = SolitaireLayout.order(idle, pile: .idle, now: now)
        XCTAssertEqual(ordered.map(\.id), ["stale", "fresh"], "face-down cards sit at the bottom")
        XCTAssertTrue(SolitaireLayout.isFaceDown(idle[1], now: now))
        XCTAssertFalse(SolitaireLayout.isFaceDown(card("x", .error, activeAgo: 7200), now: now))
    }

    func testFanFitsWhenRoomy() {
        let fan = SolitaireLayout.fan(faceUp: [false, true, true], available: 300, card: 100,
                                      upStep: 24, downStep: 8, minStep: 10)
        XCTAssertEqual(fan.offsets, [0, 8, 32])
        XCTAssertEqual(fan.hidden, 0)
    }

    func testFanCompressesThenFolds() {
        let squeezed = SolitaireLayout.fan(faceUp: Array(repeating: true, count: 5), available: 160, card: 100,
                                           upStep: 24, downStep: 8, minStep: 10)
        XCTAssertEqual(squeezed.hidden, 0)
        XCTAssertEqual(squeezed.offsets.last!, 60, accuracy: 0.001)
        let folded = SolitaireLayout.fan(faceUp: Array(repeating: true, count: 40), available: 160, card: 100,
                                         upStep: 24, downStep: 8, minStep: 10)
        XCTAssertGreaterThan(folded.hidden, 0)
        XCTAssertEqual(folded.offsets.count, 40)
        XCTAssertLessThanOrEqual(folded.offsets.last!, 60.0001)
        XCTAssertEqual(folded.offsets[folded.hidden], 20, "first shown card starts after a two-step stub")
        XCTAssertEqual(SolitaireLayout.fan(faceUp: [], available: 10, card: 100, upStep: 1, downStep: 1, minStep: 1).offsets, [])
        XCTAssertEqual(SolitaireLayout.fan(faceUp: [true], available: 10, card: 100, upStep: 1, downStep: 1, minStep: 1).offsets, [0])
    }

    func testEveryCardStaysInsideTheViewAtEveryCountAndSize() {
        for n in [0, 1, 12, 60] {
            for (arrangement, size) in sizes {
                let t = SolitaireLayout.layout(fleet(n), size: size, arrangement: arrangement, now: now)
                XCTAssertEqual(t.cards.count, n)
                XCTAssertEqual(Set(t.cards.map(\.id)).count, n)
                let bounds = CGRect(origin: .zero, size: size).insetBy(dx: -0.5, dy: -0.5)
                for c in t.cards {
                    XCTAssertTrue(bounds.contains(c.frame), "\(arrangement) \(size) n=\(n) \(c.id) \(c.frame)")
                }
                for slot in t.tableau.values {
                    XCTAssertTrue(bounds.contains(slot.frame))
                    XCTAssertEqual(slot.labelFrame.isEmpty || bounds.contains(slot.labelFrame), true)
                }
                // Visible cards in a pile never stack exactly on top of each other.
                for pile in SolitairePile.allCases {
                    let shown = t.cards.filter { $0.place == .tableau(pile) && $0.visible }
                    XCTAssertEqual(Set(shown.map { $0.frame.origin.x * 10_000 + $0.frame.origin.y }).count, shown.count)
                }
            }
        }
    }

    func testPilesAndHomesDoNotOverlap() {
        for (arrangement, size) in sizes {
            let t = SolitaireLayout.layout(fleet(12), size: size, arrangement: arrangement, now: now)
            let rects = t.tableau.values.map(\.area) + t.foundations.values.map(\.frame)
            for i in rects.indices {
                for j in rects.indices where j > i {
                    XCTAssertFalse(rects[i].insetBy(dx: 0.5, dy: 0.5).intersects(rects[j]),
                                   "\(arrangement) \(size): \(rects[i]) vs \(rects[j])")
                }
            }
        }
    }

    func testArrangementFromShape() {
        XCTAssertEqual(SolitaireLayout.arrangement(width: 1200, height: 80), .strip)
        XCTAssertEqual(SolitaireLayout.arrangement(width: 220, height: 700), .column)
        XCTAssertEqual(SolitaireLayout.arrangement(width: 420, height: 520), .table)
    }

    func testFlightLandingAndArc() {
        let size = CGSize(width: 420, height: 520)
        let before = SolitaireLayout.layout([card("a", .working)], size: size, arrangement: .table, now: now)
        let after = SolitaireLayout.layout([card("a", .done)], size: size, arrangement: .table, now: now)
        let landings = SolitaireFlight.landings(from: before, to: after)
        XCTAssertEqual(landings["a"], before.card("a")!.frame)
        XCTAssertTrue(SolitaireFlight.landings(from: after, to: after).isEmpty)

        let from = CGPoint(x: 0, y: 100), to = CGPoint(x: 100, y: 0)
        XCTAssertEqual(SolitaireFlight.point(from: from, to: to, t: 0, lift: 30), from)
        XCTAssertEqual(SolitaireFlight.point(from: from, to: to, t: 1, lift: 30), to)
        XCTAssertLessThan(SolitaireFlight.point(from: from, to: to, t: 0.7, lift: 30).y, 0, "arcs above the target")
        XCTAssertEqual(SolitaireFlight.tilt(0), 0, accuracy: 1e-9)
        XCTAssertEqual(SolitaireFlight.tilt(1), 0, accuracy: 1e-9)
        XCTAssertEqual(SolitaireFlight.ease(1), 1)
        XCTAssertEqual(SolitaireFlight.progress(start: now, now: now.addingTimeInterval(10)), 1)
        XCTAssertNotNil(SolitaireFlight.ripple(landedAt: now, now: now.addingTimeInterval(0.1)))
        XCTAssertNil(SolitaireFlight.ripple(landedAt: now, now: now.addingTimeInterval(1)))
    }
}
