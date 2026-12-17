import XCTest
@testable import DroidHUDCore

final class KanbanLayoutTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_768_478_400)
    func ago(_ m: Double) -> Date { now.addingTimeInterval(-m * 60) }

    func items(_ n: Int) -> [KanbanItem] {
        (0..<n).map { i in
            KanbanItem(id: String(format: "d%02d", i), status: KanbanStatus.flow[i % 5],
                       startedAt: ago(Double(10 + i * 7)), lastActivity: ago(Double(i * 3)))
        }
    }

    func placed(_ b: KanbanBoard) -> Set<String> {
        Set(b.slots.map(\.id)).union(b.lanes.flatMap(\.hidden))
    }

    /// Explicit edge comparison: corelibs-foundation's CGRect.contains(CGRect) disagrees with Apple's on Linux.
    func inside(_ r: CGRect, _ frame: CGRect, tolerance t: CGFloat = 0.5) -> Bool {
        r.minX >= frame.minX - t && r.maxX <= frame.maxX + t && r.minY >= frame.minY - t && r.maxY <= frame.maxY + t
    }

    func testSortOrderPerLane() {
        let w = [KanbanItem(id: "a", status: .waiting, lastActivity: ago(5)),
                 KanbanItem(id: "b", status: .waiting, lastActivity: ago(30)),
                 KanbanItem(id: "c", status: .waiting)]
        XCTAssertEqual(KanbanLayout.sorted(w, in: .waiting).map(\.id), ["b", "a", "c"])  // longest wait first
        let r = [KanbanItem(id: "x", status: .working, startedAt: ago(5)),
                 KanbanItem(id: "y", status: .working, startedAt: ago(50))]
        XCTAssertEqual(KanbanLayout.sorted(r, in: .working).map(\.id), ["y", "x"])  // oldest work on top
        let d = [KanbanItem(id: "p", status: .done, lastActivity: ago(50)),
                 KanbanItem(id: "q", status: .done, lastActivity: ago(5))]
        XCTAssertEqual(KanbanLayout.sorted(d, in: .done).map(\.id), ["q", "p"])  // most recent first
        XCTAssertEqual(KanbanLayout.sorted(d, in: .idle), [])
    }

    func testAging() {
        XCTAssertEqual(KanbanLayout.agingLevel(nil), 0)
        XCTAssertEqual(KanbanLayout.agingLevel(60), 0)
        XCTAssertEqual(KanbanLayout.agingLevel(10 * 60), 1)
        XCTAssertEqual(KanbanLayout.agingLevel(3 * 3600), 3)
        XCTAssertEqual(KanbanLayout.agingLevel(9 * 3600), 4)
        XCTAssertEqual(KanbanLayout.ageLabel(nil), "—")
        XCTAssertEqual(KanbanLayout.ageLabel(3), "now")
        XCTAssertEqual(KanbanLayout.ageLabel(42), "42s")
        XCTAssertEqual(KanbanLayout.ageLabel(720), "12m")
        XCTAssertEqual(KanbanLayout.ageLabel(3 * 86_400), "3d")
        let working = KanbanItem(id: "w", status: .working, startedAt: ago(60), lastActivity: ago(1))
        XCTAssertEqual(KanbanLayout.timeInLane(working, now: now)!, 3600, accuracy: 0.001)
    }

    func testColumnsCollapseEmptyLanesAndPlaceEveryone() {
        let few = [KanbanItem(id: "a", status: .working), KanbanItem(id: "b", status: .waiting)]
        let b = KanbanLayout.board(few, in: CGRect(x: 0, y: 0, width: 400, height: 300), arrangement: .columns)
        XCTAssertEqual(b.lanes.map(\.status), KanbanStatus.flow)
        XCTAssertEqual(b.lanes.filter(\.collapsed).map(\.status), [.idle, .error, .done])
        XCTAssertEqual(b.lane(.working)?.cards.first?.density, .card)
        XCTAssertEqual(placed(b), ["a", "b"])
        // Lanes stay inside the bounds.
        XCTAssertLessThanOrEqual(b.lanes.last!.frame.maxX, 400.5)
    }

    func testEmptyBoardHasNoCollapsedLanes() {
        let b = KanbanLayout.board([], in: CGRect(x: 0, y: 0, width: 400, height: 300), arrangement: .columns)
        XCTAssertTrue(b.lanes.allSatisfy { !$0.collapsed && $0.cards.isEmpty })
    }

    func testCrowdedLanesTaperAndNeverLoseADroid() {
        for arrangement in [KanbanArrangement.columns, .stack, .strip] {
            for n in [1, 12, 60] {
                let rect: CGRect = arrangement == .strip ? CGRect(x: 0, y: 0, width: 900, height: 52)
                    : arrangement == .stack ? CGRect(x: 0, y: 0, width: 196, height: 600)
                    : CGRect(x: 0, y: 0, width: 400, height: 400)
                let b = KanbanLayout.board(items(n), in: rect, arrangement: arrangement)
                XCTAssertEqual(placed(b).count, n, "\(arrangement) \(n)")
                for lane in b.lanes {
                    XCTAssertEqual(lane.cards.count + lane.hidden.count, lane.count)
                    for s in lane.cards {
                        XCTAssertTrue(inside(s.rect, lane.frame), "\(arrangement) \(n) \(lane.status)")
                    }
                }
            }
        }
    }

    func testRichestPlanFirst() {
        let m = KanbanMetrics()
        XCTAssertEqual(KanbanLayout.plan(2, body: CGSize(width: 120, height: 200), m), .init(card: 2))
        let p = KanbanLayout.plan(10, body: CGSize(width: 120, height: 200), m)!
        XCTAssertEqual(p.card + p.row + p.chip, 10)
        XCTAssertGreaterThan(p.card, 0)
        XCTAssertNil(KanbanLayout.plan(500, body: CGSize(width: 40, height: 40), m))
    }

    func testStackGivesNeedsYouFullCardsFirst() {
        var list = (0..<12).map { KanbanItem(id: "w\($0)", status: .working, startedAt: ago(Double($0))) }
        list += (0..<12).map { KanbanItem(id: "d\($0)", status: .done, lastActivity: ago(Double($0))) }
        list += [KanbanItem(id: "y1", status: .waiting), KanbanItem(id: "y2", status: .waiting)]
        let b = KanbanLayout.board(list, in: CGRect(x: 0, y: 0, width: 380, height: 420), arrangement: .stack)
        XCTAssertEqual(b.lane(.waiting)?.cards.map(\.density), [.card, .card])
        XCTAssertEqual(placed(b).count, list.count)
    }

    func testPriorityFill() {
        let h = KanbanLayout.priorityFill(available: 100, minimums: [10, 10, 10], desires: [60, 60, 20], order: [1, 0, 2],
                                          weights: [1, 1, 1])
        XCTAssertEqual(h, [30, 60, 10])
        let rich = KanbanLayout.priorityFill(available: 200, minimums: [10, 10], desires: [20, 20], order: [0, 1], weights: [1, 3])
        XCTAssertEqual(rich, [60, 140])
    }

    func testWaterFillRespectsMinimumsAndTotal() {
        let w = KanbanLayout.waterFill(available: 100, minimums: [10, 10], desires: [30, 80], weights: [1, 1])
        XCTAssertEqual(w.reduce(0, +), 100, accuracy: 0.001)
        XCTAssertTrue(w[0] >= 10 && w[1] >= 10)
        let squeezed = KanbanLayout.waterFill(available: 10, minimums: [10, 10], desires: [10, 10], weights: [1, 1])
        XCTAssertEqual(squeezed, [5, 5])
        let slack = KanbanLayout.waterFill(available: 100, minimums: [10, 10], desires: [20, 20], weights: [3, 1])
        XCTAssertEqual(slack[0], 20 + 60 * 0.75, accuracy: 0.001)
    }
}
