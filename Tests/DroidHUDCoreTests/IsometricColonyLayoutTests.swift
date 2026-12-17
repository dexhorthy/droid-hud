import XCTest
@testable import DroidHUDCore

final class IsoColonyLayoutTests: XCTestCase {
    private let sizes: [(HUDSizePreset, CGSize)] = HUDSizePreset.allCases.compactMap { p in
        p.size.map { (p, CGSize(width: $0.width, height: $0.height)) }
    }

    func testEveryPlotFitsInsideEverySizeFor0To60Droids() {
        for (preset, size) in sizes {
            for count in [0, 1, 12, 60] {
                let heights = (0..<count).map { Double($0 % 5) / 4 }
                let arrangement: IsoColonyLayout.Arrangement = preset == .strip ? .strip : preset == .column ? .staggered : .grid
                let l = IsoColonyLayout.layout(heights: heights, in: size, arrangement: arrangement)
                XCTAssertEqual(l.plots.count, count)
                XCTAssertGreaterThan(l.tile, 0)
                XCTAssertLessThanOrEqual(l.tile, IsoColonyLayout.maxTile)
                for p in l.plots {
                    XCTAssertGreaterThanOrEqual(p.ground.x - l.tile, -0.5, "\(preset) \(count)")
                    XCTAssertLessThanOrEqual(p.ground.x + l.tile, size.width + 0.5, "\(preset) \(count)")
                    XCTAssertGreaterThanOrEqual(p.roof.y - l.tile / 2, -0.5, "\(preset) \(count)")
                    XCTAssertLessThanOrEqual(p.ground.y + l.tile / 2, size.height + 0.5, "\(preset) \(count)")
                }
            }
        }
    }

    func testPlotsAreBackToFrontAndCoverEveryDroidOnce() {
        let l = IsoColonyLayout.layout(heights: Array(repeating: 0.5, count: 12), in: CGSize(width: 420, height: 480), arrangement: .grid)
        XCTAssertEqual(Set(l.plots.map(\.index)), Set(0..<12))
        XCTAssertEqual(l.plots.map(\.ground.y), l.plots.map(\.ground.y).sorted())
        XCTAssertGreaterThanOrEqual(l.floor.count, 12)
    }

    func testStripIsOneRow() {
        let l = IsoColonyLayout.layout(heights: Array(repeating: 1, count: 12), in: CGSize(width: 900, height: 60), arrangement: .strip)
        XCTAssertEqual(Set(l.plots.map(\.ground.y)).count, 1)
        XCTAssertGreaterThanOrEqual(l.floor.count, 12)
    }

    func testStaggeredUsesTheHeightOfAColumn() {
        let size = CGSize(width: 196, height: 600)
        let heights = Array(repeating: 0.5, count: 24)
        let staggered = IsoColonyLayout.layout(heights: heights, in: size, arrangement: .staggered)
        let grid = IsoColonyLayout.layout(heights: heights, in: size, arrangement: .grid)
        XCTAssertGreaterThan(staggered.tile, grid.tile)
        XCTAssertEqual(Set(staggered.plots.map(\.index)), Set(0..<24))
    }

    func testDoneIsTallestAndHeightsStayInRange() {
        for s in ModeStatus.allCases {
            for p in [nil, 0, 0.5, 1, 7] as [Double?] {
                let h = IsoColonyLayout.height(status: s, progress: p)
                XCTAssertTrue((0...1).contains(h))
                XCTAssertLessThanOrEqual(h, IsoColonyLayout.height(status: .done, progress: nil))
            }
        }
    }

    func testEmptyColonyStillHasGround() {
        let l = IsoColonyLayout.layout(heights: [], in: CGSize(width: 240, height: 240), arrangement: .grid)
        XCTAssertTrue(l.plots.isEmpty)
        XCTAssertEqual(l.floor.count, 9)
    }
}
