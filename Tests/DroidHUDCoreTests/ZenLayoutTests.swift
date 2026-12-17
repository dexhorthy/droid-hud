import XCTest
import Foundation
@testable import DroidHUDCore

final class ZenLayoutTests: XCTestCase {
    private let presets: [(Double, Double)] = [(900, 60), (220, 700), (240, 240), (420, 520), (800, 600)]

    private func assertInside(_ g: ZenLayout.Grid, _ w: Double, _ h: Double, file: StaticString = #filePath, line: UInt = #line) {
        for i in 0..<g.count {
            let c = g.center(i), r = g.diameter / 2
            XCTAssertGreaterThanOrEqual(Double(c.x) - r, -1e-6, file: file, line: line)
            XCTAssertLessThanOrEqual(Double(c.x) + r, w + 1e-6, file: file, line: line)
            XCTAssertGreaterThanOrEqual(Double(c.y) - r, -1e-6, file: file, line: line)
            XCTAssertLessThanOrEqual(Double(c.y) + r, h + 1e-6, file: file, line: line)
        }
    }

    func testEmptyAndOne() {
        XCTAssertEqual(ZenLayout.grid(count: 0, width: 400, height: 400, maxDiameter: 40), .empty)
        XCTAssertEqual(ZenLayout.grid(count: 3, width: 0, height: 400, maxDiameter: 40), .empty)
        let one = ZenLayout.grid(count: 1, width: 400, height: 300, maxDiameter: 56)
        XCTAssertEqual(one.count, 1)
        XCTAssertEqual(one.diameter, 56)
        XCTAssertEqual(Double(one.center(0).x), 200, accuracy: 1e-9)
        XCTAssertEqual(Double(one.center(0).y), 150, accuracy: 1e-9)
    }

    func testEveryPresetHoldsZeroOneTwelveSixty() {
        for (w, h) in presets {
            for n in [1, 12, 60] {
                let g = ZenLayout.grid(count: n, width: w, height: h, maxDiameter: 48)
                XCTAssertEqual(g.count + g.hidden, n)
                XCTAssertGreaterThanOrEqual(g.diameter, ZenLayout.minDiameter - 1e-9, "\(w)x\(h) n=\(n)")
                XCTAssertLessThanOrEqual(g.diameter, 48)
                XCTAssertLessThanOrEqual(Double(g.columns) * g.cell, w + 1e-6)
                XCTAssertLessThanOrEqual(Double(g.rows) * g.cell, h + 1e-6)
                assertInside(g, w, h)
            }
        }
    }

    func testSixtyFitInEveryPresetWithoutHiding() {
        for (w, h) in presets {
            XCTAssertEqual(ZenLayout.grid(count: 60, width: w, height: h, maxDiameter: 48).hidden, 0, "\(w)x\(h)")
        }
    }

    func testStripIsOneRowForTwelve() {
        let g = ZenLayout.grid(count: 12, width: 760, height: 60, maxDiameter: 28)
        XCTAssertEqual(g.rows, 1); XCTAssertEqual(g.columns, 12)
    }

    func testTinyWindowHidesTheRest() {
        let g = ZenLayout.grid(count: 200, width: 60, height: 60, maxDiameter: 40)
        XCTAssertGreaterThan(g.hidden, 0)
        XCTAssertEqual(g.count + g.hidden, 200)
        XCTAssertEqual(g.diameter, ZenLayout.minDiameter, accuracy: 1e-9)
        assertInside(g, 60, 60)
    }

    func testShortLastRowIsCentred() {
        let g = ZenLayout.grid(count: 5, width: 300, height: 200, maxDiameter: 40)
        XCTAssertEqual(g.columns, 3); XCTAssertEqual(g.rows, 2)
        let mid = (Double(g.center(3).x) + Double(g.center(4).x)) / 2
        XCTAssertEqual(mid, 150, accuracy: 1e-9)
    }

    func testHitTesting() {
        let g = ZenLayout.grid(count: 12, width: 420, height: 520, maxDiameter: 48)
        for i in 0..<12 { XCTAssertEqual(g.index(at: g.center(i)), i) }
        let c = g.center(4)
        XCTAssertEqual(g.index(at: CGPoint(x: c.x + CGFloat(g.diameter / 2), y: c.y)), 4)
        XCTAssertNil(g.index(at: CGPoint(x: -50, y: -50)))
        XCTAssertNil(ZenLayout.Grid.empty.index(at: CGPoint(x: 0, y: 0)))
    }

    func testVisibleKeepsWaitingAndOrder() {
        XCTAssertEqual(ZenLayout.visible(waiting: [false, true, false], capacity: 5), [0, 1, 2])
        XCTAssertEqual(ZenLayout.visible(waiting: [false, false, true, false, true], capacity: 3), [0, 2, 4])
        XCTAssertEqual(ZenLayout.visible(waiting: [true, true, true], capacity: 2), [0, 1])
        XCTAssertEqual(ZenLayout.visible(waiting: [false, true], capacity: 0), [])
    }

    func testArcTurnsSlowlyAndHoldsUnderReduceMotion() {
        let t0 = Date(timeIntervalSinceReferenceDate: 1000)
        let a = ZenLayout.arcStart(id: "x", now: t0, reduceMotion: false)
        let b = ZenLayout.arcStart(id: "x", now: t0.addingTimeInterval(ZenLayout.arcPeriod / 4), reduceMotion: false)
        XCTAssertTrue((0..<1).contains(a))
        XCTAssertEqual((b - a + 1).truncatingRemainder(dividingBy: 1), 0.25, accuracy: 1e-6)
        XCTAssertEqual(ZenLayout.arcStart(id: "x", now: t0, reduceMotion: true),
                       ZenLayout.arcStart(id: "x", now: t0.addingTimeInterval(99), reduceMotion: true))
        XCTAssertNotEqual(ZenLayout.arcStart(id: "a", now: t0, reduceMotion: true),
                          ZenLayout.arcStart(id: "b", now: t0, reduceMotion: true))
    }

    func testCaptions() {
        XCTAssertEqual(ZenLayout.caption(waiting: 0, total: 0), "NO DROIDS")
        XCTAssertEqual(ZenLayout.caption(waiting: 0, total: 4), "ALL CALM")
        XCTAssertEqual(ZenLayout.caption(waiting: 1, total: 4), "1 NEEDS YOU")
        XCTAssertEqual(ZenLayout.caption(waiting: 3, total: 4), "3 NEED YOU")
        XCTAssertEqual(ZenLayout.tally(total: 1, hidden: 0), "1 DROID")
        XCTAssertEqual(ZenLayout.tally(total: 60, hidden: 8), "60 DROIDS · +8")
    }
}
