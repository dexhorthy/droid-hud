import XCTest
@testable import DroidHUDCore

final class InvadersLayoutTests: XCTestCase {
    private let sizes: [CGSize] = HUDSizePreset.allCases.compactMap { p in p.size.map { CGSize(width: $0.width, height: $0.height) } }

    func testEveryInvaderStaysInsideAtEveryStepAndDrop() {
        for size in sizes {
            for count in [0, 1, 12, 60] {
                let ws = ModeDroid.demo(count: count).map(\.workstream)
                let groups = InvadersLayout.groups(workstreams: ws, maxGroups: 6)
                let l = InvadersLayout.layout(groups: groups, in: size, bottom: 24)
                XCTAssertEqual(l.slots.count, count)
                for s in l.slots {
                    let right = s.center.x + l.stepSize * CGFloat(InvadersLayout.steps) + l.cell / 2
                    XCTAssertGreaterThanOrEqual(s.center.x - l.cell / 2, 0, "\(size) \(count)")
                    XCTAssertLessThanOrEqual(right, size.width + 0.001, "\(size) \(count)")
                    XCTAssertGreaterThanOrEqual(s.center.y - l.cell / 2, 0)
                    // Dropped by one cell, still above the cannon zone.
                    XCTAssertLessThanOrEqual(s.center.y + l.cell * 1.5, l.formationBottom + 0.001, "\(size) \(count)")
                }
            }
        }
    }

    func testEachDroidOnceAndNoTwoSlotsOverlap() {
        let groups = InvadersLayout.groups(workstreams: ModeDroid.demo(count: 60).map(\.workstream), maxGroups: 6)
        let l = InvadersLayout.layout(groups: groups, in: CGSize(width: 420, height: 520), bottom: 24)
        XCTAssertEqual(Set(l.slots.map(\.index)), Set(0..<60))
        for (a, s) in l.slots.enumerated() {
            for t in l.slots[(a + 1)...] {
                XCTAssertFalse(abs(s.center.x - t.center.x) < l.cell && abs(s.center.y - t.center.y) < l.cell)
            }
        }
    }

    func testGroupsKeepFirstAppearanceOrderAndMergeOverflow() {
        let g = InvadersLayout.groups(workstreams: ["b", nil, "a", "b", "c", ""], maxGroups: 3)
        XCTAssertEqual(g.map(\.name), ["b", InvadersLayout.unassigned, "other"])
        XCTAssertEqual(g[1].members, [1, 5])
        XCTAssertEqual(g[2].members, [2, 4])
    }

    func testCenteredFormationSitsMidHeight() {
        let l = InvadersLayout.layout(groups: [.init(name: "a", members: [0])], in: CGSize(width: 600, height: 52),
                                      maxCell: 12, centered: true)
        XCTAssertEqual(l.slots[0].center.y + l.cell / 2, 26, accuracy: 0.001)
    }

    func testNeedsYouDescendWithWaitAndNeverOverlapInAColumn() {
        let groups = [InvadersLayout.Group(name: "a", members: [0, 1, 2]), InvadersLayout.Group(name: "b", members: [3, 4])]
        let l = InvadersLayout.layout(groups: groups, in: CGSize(width: 776, height: 500), bottom: 22, maxCell: 40, share: 0.5)
        // 0 and 3 share a column; 3 has waited longer, so it sits lower.
        let d = InvadersLayout.descents(l, waiting: [(0, 60), (3, 600), (1, 10_000)])
        XCTAssertGreaterThan(d[3]!, d[0]!)
        XCTAssertGreaterThanOrEqual(d[3]! - d[0]!, l.cell * 1.4 - 0.001)
        // Waited past the full descent: right above the cannon zone.
        XCTAssertEqual(d[1]!, l.descent.upperBound - l.cell * 0.4, accuracy: 0.001)
        for y in d.values {
            XCTAssertGreaterThanOrEqual(y - l.cell * 0.4, l.descent.lowerBound - 0.001)
            XCTAssertLessThanOrEqual(y + l.cell * 0.5, l.formationBottom + 0.001)
        }
        // Below the whole formation.
        let formationBottom = l.slots.map(\.center.y).max()! + l.cell / 2
        XCTAssertGreaterThan(d[0]! - l.cell / 2, formationBottom)
    }

    func testWithoutRoomNeedsYouDropsOneCell() {
        let l = InvadersLayout.layout(groups: [.init(name: "a", members: [0, 1])], in: CGSize(width: 600, height: 52),
                                      maxCell: 12, centered: true)
        let d = InvadersLayout.descents(l, waiting: [(1, 9_999)])
        XCTAssertEqual(d[1]!, l.slots[1].center.y + l.cell, accuracy: 0.001)
    }

    func testOnlyRecentFinishedStayAndTheRestFoldIntoPlusN() {
        let now = Date(timeIntervalSince1970: 1000)
        let done: Set<Int> = [1, 2, 3, 4, 5]
        let g = InvadersLayout.formation([.init(name: "a", members: [0, 1, 2, 3, 4, 5, 6])],
                                         done: { done.contains($0) },
                                         lastActivity: { now.addingTimeInterval(Double($0)) })
        XCTAssertEqual(g[0].members, [0, 6, 5, 4, 3])
        XCTAssertEqual(g[0].collapsed, 2)
        let l = InvadersLayout.layout(groups: g, in: CGSize(width: 420, height: 400))
        XCTAssertNotNil(l.more[0])
        XCTAssertFalse(l.slots.contains { abs($0.center.x - l.more[0]!.x) < 0.001 && abs($0.center.y - l.more[0]!.y) < 0.001 })
    }

    func testStepIsNoFasterThanTheWorkingArc() {
        XCTAssertGreaterThanOrEqual(InvadersLayout.stepPeriod, 2.8)
        XCTAssertEqual(InvadersLayout.step(at: 2.7), 0)
        XCTAssertEqual(InvadersLayout.step(at: 2.9), 1)
    }

    func testStepWalksRightThenBack() {
        let seq = (0..<10).map { InvadersLayout.step(at: Double($0) * InvadersLayout.stepPeriod + 0.1) }
        XCTAssertEqual(seq, [0, 1, 2, 3, 4, 3, 2, 1, 0, 1])
    }

    func testCellShrinksForCrowdsButStaysVisible() {
        let one = InvadersLayout.layout(groups: [.init(name: "a", members: [0])], in: CGSize(width: 240, height: 240), maxCell: 14)
        XCTAssertEqual(one.cell, 14)
        let ws = ModeDroid.demo(count: 60).map(\.workstream)
        let many = InvadersLayout.layout(groups: InvadersLayout.groups(workstreams: ws, maxGroups: 6),
                                         in: CGSize(width: 240, height: 100), bottom: 24, maxCell: 14)
        XCTAssertLessThan(many.cell, 14)
        XCTAssertGreaterThanOrEqual(many.cell, 5)
    }
}
