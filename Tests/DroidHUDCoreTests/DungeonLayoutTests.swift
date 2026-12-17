import XCTest
@testable import DroidHUDCore

final class DungeonLayoutTests: XCTestCase {
    private func build(_ n: Int, cols: Int, rows: Int, strip: Bool = false) -> (DungeonLayout.Map, Int) {
        let droids = ModeDroid.demo(count: n)
        let groups = strip ? [("all", Array(0..<n))]
            : DungeonLayout.groups(workstreams: droids.map(\.workstream), maxRooms: DungeonLayout.maxRooms(cols: cols, rows: rows))
        return (DungeonLayout.map(groups: groups.map { (name: $0.0, members: $0.1) }, cols: cols, rows: rows, strip: strip), n)
    }

    func testEveryDroidIsPlacedOrCountedForTypicalGrids() {
        // Grids for the presets at 11pt (regular, large) and 9pt (compact, column), and a strip.
        let grids: [(Int, Int, Bool)] = [(60, 33, false), (115, 36, false), (36, 17, false), (33, 50, false), (140, 3, true)]
        for (cols, rows, strip) in grids {
            for n in [0, 1, 12, 60] {
                let (map, count) = build(n, cols: cols, rows: rows, strip: strip)
                XCTAssertEqual(map.droids.count + map.overflow.reduce(0, +), count, "\(cols)x\(rows) n=\(n)")
                XCTAssertEqual(map.cells.count, rows)
                XCTAssertTrue(map.cells.allSatisfy { $0.count == cols })
                for cell in map.droids.values {
                    XCTAssertEqual(map.cells[cell.row][cell.col], ".", "droids stand on floor")
                }
                XCTAssertEqual(Set(map.droids.values).count, map.droids.count, "no two droids share a cell")
            }
        }
    }

    func testRoomsAreJoinedByCorridors() {
        let (map, _) = build(12, cols: 60, rows: 33)
        XCTAssertGreaterThan(map.rooms.count, 1)
        XCTAssertTrue(map.cells.joined().contains("#") || map.cells.joined().contains("+"))
    }

    func testGroupsMergeOverflowIntoOther() {
        let g = DungeonLayout.groups(workstreams: ["a", "b", "c", nil], maxRooms: 2)
        XCTAssertEqual(g.map(\.name), ["a", "other"])
        XCTAssertEqual(g[1].members, [1, 2, 3])
    }

    func testGlyphsAreDistinct() {
        XCTAssertEqual(Set(ModeStatus.allCases.map(DungeonLayout.glyph)).count, ModeStatus.allCases.count)
    }
}
