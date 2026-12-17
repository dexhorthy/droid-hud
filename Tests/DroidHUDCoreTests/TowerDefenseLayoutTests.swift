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

    func testCreepsDieAtTheirShooterAndOnlyWorkingTowersShoot() {
        let towers: [(along: CGFloat, working: Bool)] = [(100, true), (200, false), (300, true)]
        for t in stride(from: 0.0, through: 60, by: 0.5) {
            let creeps = TowerDefenseLayout.creeps(length: 400, towers: towers, range: 30, time: t, lane: 0)
            XCTAssertLessThanOrEqual(creeps.count, 7)
            for c in creeps {
                XCTAssertTrue((0...400).contains(c.along))
                if let j = c.shooter {
                    XCTAssertTrue(towers[j].working)
                    XCTAssertLessThanOrEqual(c.along, towers[j].along)
                    XCTAssertGreaterThanOrEqual(c.along, towers[j].along - 30)
                }
            }
        }
    }

    func testWithoutWorkingTowersCreepsReachTheBase() {
        let towers: [(along: CGFloat, working: Bool)] = [(100, false)]
        let creeps = (0..<48).flatMap { TowerDefenseLayout.creeps(length: 400, towers: towers, range: 30, time: Double($0) * 0.5, lane: 1) }
        XCTAssertTrue(creeps.allSatisfy { $0.shooter == nil })
        XCTAssertTrue(creeps.contains { $0.along > 350 })
    }

    func testSomeCreepsAreShotWhenTowersWork() {
        let towers: [(along: CGFloat, working: Bool)] = [(120, true), (260, true)]
        let shot = (0..<96).flatMap { TowerDefenseLayout.creeps(length: 400, towers: towers, range: 40, time: Double($0) * 0.5, lane: 2) }
            .filter { $0.shooter != nil }
        XCTAssertFalse(shot.isEmpty)
    }
}
