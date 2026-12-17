import Foundation
import XCTest
@testable import DroidHUDCore

final class HiveLayoutTests: XCTestCase {
    func testCapacityAlwaysLeavesAnEmptyCellAndUsesFullRings() {
        XCTAssertEqual(HiveLayout.capacity(for: 0), 7)
        XCTAssertEqual(HiveLayout.capacity(for: 1), 7)
        XCTAssertEqual(HiveLayout.capacity(for: 6), 7)
        XCTAssertEqual(HiveLayout.capacity(for: 7), 19)
        XCTAssertEqual(HiveLayout.capacity(for: 12), 19)
        XCTAssertEqual(HiveLayout.capacity(for: 60), 61)
        XCTAssertEqual(HiveLayout.capacity(for: 61), 91)
        for n in 0...200 { XCTAssertGreaterThan(HiveLayout.capacity(for: n), n) }
    }

    func testSpiralIsUniqueAndRingOrdered() {
        let s = HiveLayout.spiral(rings: 4)
        XCTAssertEqual(s.count, 61)
        XCTAssertEqual(Set(s.map { "\($0.q),\($0.r)" }).count, 61)
        let d = s.map { HiveLayout.hexDistance(q: $0.q, r: $0.r) }
        XCTAssertEqual(d, d.sorted())
        XCTAssertEqual(d.first, 0)
        // Consecutive cells in the same ring are neighbours (the spiral walks the ring).
        for i in 2..<s.count where d[i] == d[i - 1] {
            let dq = s[i].q - s[i - 1].q, dr = s[i].r - s[i - 1].r
            XCTAssertEqual(HiveLayout.hexDistance(q: dq, r: dr), 1)
        }
    }

    private func assertNoOverlapAndInside(_ g: HiveGrid, _ rect: CGRect, file: StaticString = #filePath, line: UInt = #line) {
        let minSpacing = HiveLayout.sqrt3 * g.radius - 0.01
        for i in 0..<g.centers.count {
            let c = g.centers[i]
            XCTAssertGreaterThanOrEqual(c.x - HiveLayout.sqrt3 / 2 * g.radius, rect.minX - 0.05, file: file, line: line)
            XCTAssertLessThanOrEqual(c.x + HiveLayout.sqrt3 / 2 * g.radius, rect.maxX + 0.05, file: file, line: line)
            XCTAssertGreaterThanOrEqual(c.y - g.radius, rect.minY - 0.05, file: file, line: line)
            XCTAssertLessThanOrEqual(c.y + g.radius, rect.maxY + 0.05, file: file, line: line)
            for j in (i + 1)..<g.centers.count where i + 1 < g.centers.count {
                let dx = c.x - g.centers[j].x, dy = c.y - g.centers[j].y
                XCTAssertGreaterThanOrEqual((dx * dx + dy * dy).squareRoot(), minSpacing, file: file, line: line)
            }
        }
    }

    func testEveryShapeFitsEveryDroidCountWithoutOverlap() {
        let cases: [(HiveShape, CGRect)] = [
            (.band, CGRect(x: 0, y: 0, width: 1000, height: 64)),
            (.band, CGRect(x: 120, y: 8, width: 1200, height: 104)),
            (.column, CGRect(x: 0, y: 40, width: 220, height: 640)),
            (.comb, CGRect(x: 0, y: 0, width: 240, height: 240)),
            (.comb, CGRect(x: 0, y: 30, width: 420, height: 460)),
            (.comb, CGRect(x: 0, y: 0, width: 800, height: 600)),
        ]
        for (shape, rect) in cases {
            for n in [0, 1, 12, 60] {
                let g = HiveLayout.grid(droids: n, in: rect, shape: shape)
                XCTAssertGreaterThan(g.radius, 2, "\(shape) \(n) \(rect)")
                XCTAssertEqual(g.capacity, HiveLayout.capacity(for: n), "\(shape) \(n)")
                XCTAssertGreaterThanOrEqual(g.centers.count, g.capacity)
                assertNoOverlapAndInside(g, rect)
            }
        }
    }

    func testCombPutsFirstDroidInTheMiddleAndCapsCellSize() {
        let rect = CGRect(x: 0, y: 0, width: 800, height: 600)
        let g = HiveLayout.grid(droids: 1, in: rect, shape: .comb, maxRadius: 30)
        XCTAssertEqual(g.radius, 30)
        XCTAssertEqual(g.centers[0].x, 400, accuracy: 0.001)
        XCTAssertEqual(g.centers[0].y, 300, accuracy: 0.001)
        // Frame cells fill the rest of the rectangle.
        XCTAssertGreaterThan(g.centers.count, 100)
        let noFrame = HiveLayout.grid(droids: 1, in: rect, shape: .comb, maxRadius: 30, fillFrame: false)
        XCTAssertEqual(noFrame.centers.count, 7)
    }

    func testStripUsesFewRowsAndFillsLeftToRight() {
        let rect = CGRect(x: 0, y: 0, width: 1000, height: 64)
        let g = HiveLayout.grid(droids: 12, in: rect, shape: .band)
        let rows = Set(g.centers.map { Int($0.y.rounded()) })
        XCTAssertLessThanOrEqual(rows.count, 2)
        // Column-major: each pair starts further right than the previous pair.
        XCTAssertLessThan(g.centers[0].x, g.centers[2].x)
        XCTAssertLessThan(g.centers[2].x, g.centers[4].x)
    }

    func testColumnFillsTopToBottom() {
        let rect = CGRect(x: 0, y: 0, width: 220, height: 700)
        let g = HiveLayout.grid(droids: 60, in: rect, shape: .column)
        let first = g.centers.prefix(g.capacity)
        XCTAssertEqual(first.map(\.y), first.map(\.y).sorted())
    }

    func testDegenerateRectIsEmpty() {
        XCTAssertEqual(HiveLayout.grid(droids: 3, in: .zero, shape: .comb), .empty)
        XCTAssertNil(HiveGrid.empty.hitTest(.zero))
    }

    func testHitTestFindsContainingCell() {
        let g = HiveLayout.grid(droids: 12, in: CGRect(x: 0, y: 0, width: 420, height: 520), shape: .comb)
        for (i, c) in g.centers.enumerated() {
            XCTAssertEqual(g.hitTest(c), i)
            XCTAssertEqual(g.hitTest(CGPoint(x: c.x + g.radius * 0.8, y: c.y)), i)
        }
        XCTAssertNil(g.hitTest(CGPoint(x: -50, y: -50)))
    }

    func testHexContainsMatchesCorners() {
        let c = CGPoint(x: 10, y: 10)
        for p in HiveLayout.corners(center: c, radius: 8) {
            XCTAssertTrue(HiveLayout.hexContains(p, center: c, radius: 8))
            let out = CGPoint(x: c.x + (p.x - c.x) * 1.05, y: c.y + (p.y - c.y) * 1.05)
            XCTAssertFalse(HiveLayout.hexContains(out, center: c, radius: 8))
        }
        XCTAssertTrue(HiveLayout.hexContains(c, center: c, radius: 8))
    }

    func testPerimeterRunHugsTheHexagon() {
        let c = CGPoint.zero
        XCTAssertEqual(HiveLayout.perimeterPoint(0, center: c, radius: 10).y, -10, accuracy: 0.0001)
        XCTAssertEqual(HiveLayout.perimeterPoint(0.5, center: c, radius: 10).y, 10, accuracy: 0.0001)
        XCTAssertEqual(HiveLayout.perimeterPoint(1.25, center: c, radius: 10).x,
                       HiveLayout.perimeterPoint(0.25, center: c, radius: 10).x, accuracy: 0.0001)
        // Starting just before a corner and running a quarter lap passes one or two corners.
        let run = HiveLayout.perimeterRun(start: 0.9, length: 0.25, center: c, radius: 10)
        XCTAssertGreaterThanOrEqual(run.count, 3)
        for p in run { XCTAssertTrue(HiveLayout.hexContains(p, center: c, radius: 10.001)) }
        XCTAssertEqual(HiveLayout.perimeterRun(start: 0.1, length: 0, center: c, radius: 10).count, 2)
    }

    func testFillLevel() {
        let now = Date(timeIntervalSince1970: 100_000)
        XCTAssertEqual(HiveLayout.fillLevel(progress: 0.3, startedAt: nil, now: now, isDone: true), 1)
        XCTAssertEqual(HiveLayout.fillLevel(progress: 0.3, startedAt: nil, now: now, isDone: false), 0.3)
        XCTAssertEqual(HiveLayout.fillLevel(progress: 7, startedAt: nil, now: now, isDone: false), 1)
        XCTAssertEqual(HiveLayout.fillLevel(progress: .nan, startedAt: nil, now: now, isDone: false), 0.08)
        XCTAssertEqual(HiveLayout.fillLevel(progress: nil, startedAt: now, now: now, isDone: false), 0.04)
        let half = HiveLayout.fillLevel(progress: nil, startedAt: now.addingTimeInterval(-45 * 60), now: now, isDone: false)
        XCTAssertEqual(half, 0.5, accuracy: 0.0001)
        let old = HiveLayout.fillLevel(progress: nil, startedAt: now.addingTimeInterval(-86_400 * 30), now: now, isDone: false)
        XCTAssertEqual(old, 0.92)
        // Future start (clock skew) does not go negative.
        XCTAssertEqual(HiveLayout.fillLevel(progress: nil, startedAt: now.addingTimeInterval(600), now: now, isDone: false), 0.04)
    }

    func testHumAndRank() {
        let now = Date()
        XCTAssertTrue(HiveLayout.hums(isWorking: true, lastActivity: now.addingTimeInterval(-60), now: now))
        XCTAssertTrue(HiveLayout.hums(isWorking: true, lastActivity: nil, now: now))
        XCTAssertFalse(HiveLayout.hums(isWorking: true, lastActivity: now.addingTimeInterval(-3600), now: now))
        XCTAssertFalse(HiveLayout.hums(isWorking: false, lastActivity: now, now: now))
        let order = ["done", "idle", "working", "error", "waiting"].sorted { HiveLayout.rank(status: $0) < HiveLayout.rank(status: $1) }
        XCTAssertEqual(order, ["waiting", "error", "working", "idle", "done"])
    }

    func testPhaseIsStableAndHumLapsEveryPeriod() {
        XCTAssertEqual(HiveLayout.phase(for: "abc"), HiveLayout.phase(for: "abc"))
        XCTAssertNotEqual(HiveLayout.phase(for: "abc"), HiveLayout.phase(for: "abd"))
        let a = HiveLayout.humStart(id: "x", time: 10)
        XCTAssertEqual(HiveLayout.humStart(id: "x", time: 12.8), a, accuracy: 1e-9)
        XCTAssertTrue((0..<1).contains(a))
    }

    func testLabels() {
        let now = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertEqual(HiveLayout.ageLabel(from: nil, to: now), "—")
        XCTAssertEqual(HiveLayout.ageLabel(from: now.addingTimeInterval(-30), to: now), "<1m")
        XCTAssertEqual(HiveLayout.ageLabel(from: now.addingTimeInterval(-12 * 60), to: now), "12m")
        XCTAssertEqual(HiveLayout.ageLabel(from: now.addingTimeInterval(-3 * 3600), to: now), "3h")
        XCTAssertEqual(HiveLayout.ageLabel(from: now.addingTimeInterval(-2 * 86_400), to: now), "2d")
        XCTAssertEqual(HiveLayout.truncate("refactor-auth", maxChars: 6), "refac…")
        XCTAssertEqual(HiveLayout.truncate("abc", maxChars: 6), "abc")
        XCTAssertEqual(HiveLayout.truncate("abc", maxChars: 1), "…")
        XCTAssertEqual(HiveLayout.truncate("abc", maxChars: 0), "")
    }
}
