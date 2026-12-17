import XCTest
@testable import DroidHUDCore

final class ConveyorLayoutTests: XCTestCase {
    private func counts(_ droids: [ModeDroid]) -> [Int] {
        ConveyorLayout.stations.map { s in droids.filter { $0.status == s }.count }
    }

    func testEveryCrateFitsEveryPresetFor0To60() {
        for preset in HUDSizePreset.allCases {
            guard let s = preset.size else { continue }
            let size = CGSize(width: s.width, height: s.height)
            for n in [0, 1, 12, 60] {
                let c = counts(ModeDroid.demo(count: n))
                let l = ConveyorLayout.layout(counts: c, in: size, strip: preset == .strip)
                XCTAssertEqual(l.belts.map(\.crates.count), c)
                let half = l.crateSize / 2
                for p in l.belts.flatMap(\.crates) {
                    XCTAssertGreaterThanOrEqual(p.x - half, -0.5, "\(preset) \(n)")
                    XCTAssertLessThanOrEqual(p.x + half, size.width + 0.5, "\(preset) \(n)")
                    XCTAssertGreaterThanOrEqual(p.y - half, -0.5, "\(preset) \(n)")
                    XCTAssertLessThanOrEqual(p.y + half, size.height + 0.5, "\(preset) \(n)")
                }
            }
        }
    }

    func testRowsSnakeAndJoin() {
        let l = ConveyorLayout.layout(counts: [1, 2, 3, 0, 4], in: CGSize(width: 400, height: 500), strip: false)
        XCTAssertEqual(l.belts.count, 5)
        XCTAssertEqual(l.turns.count, 4)
        XCTAssertLessThan(l.belts[0].start.x, l.belts[0].end.x)
        XCTAssertGreaterThan(l.belts[1].start.x, l.belts[1].end.x)
        for (i, t) in l.turns.enumerated() {
            XCTAssertEqual(t.0, l.belts[i].end)
            XCTAssertEqual(t.1, l.belts[i + 1].start)
        }
    }

    func testStripSegmentsAreContiguousAndCoverTheWidth() {
        let l = ConveyorLayout.layout(counts: [0, 6, 2, 1, 3], in: CGSize(width: 900, height: 60), strip: true)
        for i in 1..<l.belts.count { XCTAssertEqual(l.belts[i].start.x, l.belts[i - 1].end.x, accuracy: 0.001) }
        XCTAssertEqual(l.belts.last!.end.x, 896, accuracy: 0.001)
        XCTAssertGreaterThan(l.belts[0].end.x - l.belts[0].start.x, 0)
    }

    func testCratesStayInFlowOrder() {
        let l = ConveyorLayout.layout(counts: [0, 5, 0, 0, 0], in: CGSize(width: 420, height: 520), strip: false)
        let xs = l.belts[1].crates.map(\.x)
        XCTAssertEqual(xs, xs.sorted(by: >))
    }
}
