import XCTest
@testable import DroidHUDCore

final class TowerDefenseLayoutTests: XCTestCase {
    func testGroupsByWorkstreamInFirstSeenOrder() {
        let g = TowerDefenseLayout.groups(workstreams: ["a", nil, "b", "a", nil], maxLanes: 5)
        XCTAssertEqual(g.map(\.name), ["a", TowerDefenseLayout.unassigned, "b"])
        XCTAssertEqual(g[0].members, [0, 3])
        XCTAssertEqual(g[1].members, [1, 4])
    }

    func testOverflowLanesMergeIntoOther() {
        let g = TowerDefenseLayout.groups(workstreams: ["a", "b", "c", "d", "a"], maxLanes: 3)
        XCTAssertEqual(g.map(\.name), ["a", "b", "other"])
        XCTAssertEqual(g[2].members, [2, 3])
        XCTAssertEqual(g.flatMap(\.members).sorted(), [0, 1, 2, 3, 4])
    }

    func testTowersFitEveryPresetFor0To60() {
        for preset in HUDSizePreset.allCases {
            guard let s = preset.size else { continue }
            let size = CGSize(width: s.width, height: s.height)
            let vertical = preset == .column
            let single = preset == .strip || preset == .column
            for count in [0, 1, 12, 60] {
                let ws = ModeDroid.demo(count: count).map(\.workstream)
                let lanes = single ? 1 : TowerDefenseLayout.maxLanes(across: size.height)
                let groups = single ? [TowerDefenseLayout.Group(name: "all", members: Array(0..<count))]
                    : TowerDefenseLayout.groups(workstreams: ws, maxLanes: lanes)
                let l = TowerDefenseLayout.layout(groups: groups, in: size, vertical: vertical)
                XCTAssertEqual(l.towers.map(\.index).sorted(), Array(0..<count), "\(preset) \(count)")
                let half = l.towerSize / 2
                for t in l.towers {
                    XCTAssertGreaterThanOrEqual(t.center.x - half, -0.5, "\(preset) \(count)")
                    XCTAssertLessThanOrEqual(t.center.x + half, size.width + 0.5, "\(preset) \(count)")
                    XCTAssertGreaterThanOrEqual(t.center.y - half, -0.5, "\(preset) \(count)")
                    XCTAssertLessThanOrEqual(t.center.y + half, size.height + 0.5, "\(preset) \(count)")
                }
            }
        }
    }

    func testCreepWalksTheLaneAndWraps() {
        let lane = TowerDefenseLayout.Lane(name: "a", start: .zero, end: CGPoint(x: 100, y: 0),
                                           band: CGRect(x: 0, y: 0, width: 100, height: 40))
        XCTAssertEqual(TowerDefenseLayout.creep(on: lane, time: 0, phase: 0).x, 0, accuracy: 0.001)
        XCTAssertEqual(TowerDefenseLayout.creep(on: lane, time: 12, phase: 0).x, 50, accuracy: 0.001)
        XCTAssertEqual(TowerDefenseLayout.creep(on: lane, time: 30, phase: 0).x, 25, accuracy: 0.001)
    }
}
