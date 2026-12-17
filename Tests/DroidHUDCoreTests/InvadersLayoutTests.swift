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
