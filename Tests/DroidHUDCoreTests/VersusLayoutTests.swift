import Foundation
import XCTest
@testable import DroidHUDCore

final class VersusLayoutTests: XCTestCase {
    typealias L = VersusLayout
    let now = ModeDroid.demoNow

    func droid(_ id: String, _ s: ModeStatus, progress: Double? = nil, started: TimeInterval? = nil) -> ModeDroid {
        ModeDroid(id: id, title: "droid \(id)", status: s, startedAt: started.map { now.addingTimeInterval(-$0) },
                  progress: progress)
    }

    func testFightersAreTheTwoMostUrgent() {
        let ds = [droid("a", .done), droid("b", .working), droid("c", .waiting), droid("d", .error)]
        let f = L.fighters(ds)
        XCTAssertEqual(f.p1, 2)
        XCTAssertEqual(f.p2, 3)
        XCTAssertNil(L.fighters([]).p1)
        XCTAssertEqual(L.fighters([droid("x", .idle)]).p1, 0)
        XCTAssertNil(L.fighters([droid("x", .idle)]).p2)
    }

    func testOrderIsStableWithinStatus() {
        let ds = [droid("a", .working), droid("b", .waiting), droid("c", .working), droid("d", .waiting)]
        XCTAssertEqual(L.ordered(ds), [1, 3, 0, 2])
    }

    func testMonogram() {
        XCTAssertEqual(L.monogram("Fix flaky login test"), "FF")
        XCTAssertEqual(L.monogram("refactor"), "RE")
        XCTAssertEqual(L.monogram("Review PR #412"), "RP")
        XCTAssertEqual(L.monogram("  "), "??")
        XCTAssertEqual(L.monogram("x"), "X")
    }

    func testHealthAndTimer() {
        XCTAssertEqual(L.health(droid("a", .done)), 1)
        XCTAssertEqual(L.health(droid("a", .working, progress: 0.4)), 0.4)
        XCTAssertEqual(L.health(droid("a", .working, progress: 7)), 1)
        XCTAssertEqual(L.health(droid("a", .idle)), 0)
        XCTAssertEqual(L.timer(droid("a", .working, started: 125), now: now), "02")
        XCTAssertEqual(L.timer(droid("a", .working, started: 86_400), now: now), "99")
        XCTAssertEqual(L.timer(nil, now: now), "--")
    }

    func testTokenLabel() {
        XCTAssertEqual(L.tokenLabel(nil), "0 TOK")
        XCTAssertEqual(L.tokenLabel(900), "900 TOK")
        XCTAssertEqual(L.tokenLabel(12_400), "12.4K TOK")
        XCTAssertEqual(L.tokenLabel(2_500_000), "2.5M TOK")
    }

    func testRosterFitsEveryFleetSize() {
        for size in HUDSizePreset.allCases.compactMap(\.size).map({ CGSize(width: $0.width, height: $0.height) }) {
            for n in [0, 1, 12, 60] {
                let g = L.roster(count: n, in: size, gap: 4, minTile: 18, maxTile: 64)
                if n == 0 { XCTAssertEqual(g, .empty); continue }
                XCTAssertEqual(g.visible + g.overflow, n)
                let slots = g.visible + (g.overflow > 0 ? 1 : 0)
                XCTAssertLessThanOrEqual(slots, g.cols * g.rows)
                let last = L.slot(slots - 1, in: g, gap: 4)
                XCTAssertLessThanOrEqual(last.x + g.tile, size.width + 0.5)
                XCTAssertLessThanOrEqual(last.y + g.tile, size.height + 0.5)
            }
        }
    }

    func testRosterOverflowsWhenCrowded() {
        let g = L.roster(count: 60, in: CGSize(width: 100, height: 40), gap: 4, minTile: 18, maxTile: 64)
        XCTAssertEqual(g.cols, 4)
        XCTAssertEqual(g.rows, 1)
        XCTAssertEqual(g.visible, 3)
        XCTAssertEqual(g.overflow, 57)
    }
}
