import XCTest
@testable import DroidHUDCore

final class StarMapLayoutTests: XCTestCase {
    private func size(_ c: HUDSizeClass) -> CGSize {
        let s = HUDSizePreset(rawValue: c.rawValue)!.size!
        return CGSize(width: s.width, height: s.height)
    }

    func testEmptyHasNoSystems() {
        XCTAssertTrue(StarMapLayout.layout(droids: [], size: size(.regular), sizeClass: .regular).isEmpty)
    }

    func testGroupsPutUnassignedLastAndUrgentFirst() {
        let g = StarMapLayout.groups(ModeDroid.demo)
        XCTAssertEqual(g.last?.name, StarMapLayout.unassigned)
        XCTAssertEqual(g.map(\.droids.count).reduce(0, +), 12)
        for grp in g {
            let u = grp.droids.map(\.status.urgency)
            XCTAssertEqual(u, u.sorted())
        }
    }

    func testEveryDroidIsPlacedOrCountedAtEverySize() {
        for count in [1, 12, 60] {
            let droids = ModeDroid.demo(count: count)
            for c in HUDSizeClass.allCases {
                let systems = StarMapLayout.layout(droids: droids, size: size(c), sizeClass: c)
                let placed = systems.reduce(0) { $0 + $1.planets.count + $1.overflow }
                XCTAssertEqual(placed, count, "\(c) \(count)")
            }
        }
    }

    func testSystemsStayInsideTheWindowAndDoNotOverlap() {
        let droids = ModeDroid.demo(count: 60)
        for c in HUDSizeClass.allCases {
            let s = size(c)
            let systems = StarMapLayout.layout(droids: droids, size: s, sizeClass: c)
            for sys in systems {
                XCTAssertGreaterThanOrEqual(sys.center.x - sys.radius, 0, "\(c)")
                XCTAssertLessThanOrEqual(sys.center.x + sys.radius, s.width, "\(c)")
                XCTAssertGreaterThanOrEqual(sys.center.y - sys.radius, 0, "\(c)")
                XCTAssertLessThanOrEqual(sys.center.y + sys.radius, s.height, "\(c)")
            }
            for i in systems.indices {
                for j in systems.indices where j > i {
                    let a = systems[i], b = systems[j]
                    let d = hypot(a.center.x - b.center.x, a.center.y - b.center.y)
                    XCTAssertGreaterThan(d, a.radius + b.radius - 0.5, "\(c) \(a.name)/\(b.name)")
                }
            }
        }
    }

    func testPlanetsSitOnTheirRing() {
        let systems = StarMapLayout.layout(droids: ModeDroid.demo, size: size(.large), sizeClass: .large)
        for sys in systems {
            for p in sys.planets {
                let d = hypot(p.position.x - sys.center.x, p.position.y - sys.center.y)
                XCTAssertEqual(d, sys.rings[p.ring], accuracy: 0.01)
            }
        }
    }

    func testLayoutIsDeterministic() {
        let a = StarMapLayout.layout(droids: ModeDroid.demo, size: size(.regular), sizeClass: .regular)
        let b = StarMapLayout.layout(droids: ModeDroid.demo, size: size(.regular), sizeClass: .regular)
        XCTAssertEqual(a, b)
    }
}
