import XCTest
@testable import DroidHUDCore

final class WorldMapLayoutTests: XCTestCase {
    func testMaskIsRectangularAndHasLand() {
        XCTAssertEqual(WorldMapLayout.rows, 45)
        XCTAssertEqual(WorldMapLayout.columns, 120)
        XCTAssertTrue(WorldMapLayout.land.allSatisfy { $0.count == 120 })
        let landCells = WorldMapLayout.land.joined().filter { $0 == "#" }.count
        XCTAssertGreaterThan(landCells, 1000)
    }

    func testEverySiteIsOnLand() {
        for s in WorldMapLayout.cloudSites + [WorldMapLayout.home] {
            let row = Int((WorldMapLayout.north - s.lat) / WorldMapLayout.cellDegrees)
            let col = Int((s.lon + 180) / WorldMapLayout.cellDegrees)
            let near = (-1...1).contains { dr in (-1...1).contains { dc in WorldMapLayout.isLand(row: row + dr, column: col + dc) } }
            XCTAssertTrue(near, s.code)
        }
    }

    func testSitesAreStableAndLocalMachinesGoHome() {
        XCTAssertEqual(WorldMapLayout.site(for: "mac-studio"), WorldMapLayout.home)
        XCTAssertEqual(WorldMapLayout.site(for: "Dexter's MacBook"), WorldMapLayout.home)
        XCTAssertEqual(WorldMapLayout.site(for: "cloud-1"), WorldMapLayout.site(for: "cloud-1"))
        XCTAssertTrue(WorldMapLayout.cloudSites.contains(WorldMapLayout.site(for: "cloud-2")))
    }

    func testProjectionCorners() {
        let map = CGRect(x: 10, y: 20, width: 360, height: 135)
        let nw = WorldMapLayout.project(lat: WorldMapLayout.north, lon: -180, in: map)
        let se = WorldMapLayout.project(lat: WorldMapLayout.south, lon: 180, in: map)
        XCTAssertEqual(nw.x, 10, accuracy: 0.001); XCTAssertEqual(nw.y, 20, accuracy: 0.001)
        XCTAssertEqual(se.x, 370, accuracy: 0.001); XCTAssertEqual(se.y, 155, accuracy: 0.001)
    }

    func testMapRectKeepsAspect() {
        for size in [CGSize(width: 900, height: 60), CGSize(width: 220, height: 700), CGSize(width: 800, height: 600)] {
            let r = WorldMapLayout.mapRect(fitting: CGRect(origin: .zero, size: size))
            XCTAssertEqual(Double(r.width / r.height), WorldMapLayout.aspect, accuracy: 0.001)
            XCTAssertLessThanOrEqual(r.width, size.width + 0.001)
            XCTAssertLessThanOrEqual(r.height, size.height + 0.001)
        }
    }

    func testDotsRespectMinimumPitch() {
        let big = WorldMapLayout.landDots(in: CGRect(x: 0, y: 0, width: 800, height: 300), minPitch: 5)
        let small = WorldMapLayout.landDots(in: CGRect(x: 0, y: 0, width: 200, height: 75), minPitch: 5)
        XCTAssertGreaterThan(big.count, small.count)
        XCTAssertGreaterThan(small.count, 50)
    }

    func testPinsCoverEveryDroidWithAMachine() {
        for n in [0, 1, 12, 60] {
            let droids = ModeDroid.demo(count: n)
            let pins = WorldMapLayout.pins(for: droids, in: CGRect(x: 0, y: 0, width: 800, height: 300), markPitch: 8)
            XCTAssertEqual(pins.reduce(0) { $0 + $1.droidIDs.count }, droids.filter { $0.machine != nil }.count)
            for p in pins { XCTAssertEqual(p.marks.count, p.droidIDs.count) }
            XCTAssertEqual(Set(pins.map(\.machine)).count, pins.count)
        }
    }

    func testPinsSharingASiteAreFannedOut() {
        let droids = [ModeDroid(id: "a", title: "a", status: .working, machine: "mac-a"),
                      ModeDroid(id: "b", title: "b", status: .working, machine: "mac-b")]
        let pins = WorldMapLayout.pins(for: droids, in: CGRect(x: 0, y: 0, width: 800, height: 300), markPitch: 8)
        XCTAssertEqual(pins.count, 2)
        let d = hypot(pins[0].anchor.x - pins[1].anchor.x, pins[0].anchor.y - pins[1].anchor.y)
        let need = WorldMapLayout.clusterExtent(count: 1, markPitch: 8) * 2
        XCTAssertGreaterThanOrEqual(d, need)
    }

    func testBigNeighbouringClustersDoNotOverlap() {
        let droids = (0..<30).map { i in
            ModeDroid(id: "d\(i)", title: "d", status: .working, machine: i % 2 == 0 ? "mac-studio" : "factory-cloud-1")
        }
        let map = CGRect(x: 0, y: 0, width: 800, height: 300)
        let pins = WorldMapLayout.pins(for: droids, in: map, markPitch: 8)
        XCTAssertEqual(pins.count, 2)
        let d = hypot(pins[0].anchor.x - pins[1].anchor.x, pins[0].anchor.y - pins[1].anchor.y)
        let need = WorldMapLayout.clusterExtent(count: 15, markPitch: 8) * 2
        XCTAssertGreaterThanOrEqual(d, need)
    }
}
