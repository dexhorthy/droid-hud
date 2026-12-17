import Foundation
import XCTest
@testable import DroidHUDCore

final class PetsLayoutTests: XCTestCase {
    typealias L = PetsLayout

    func testTraitsAreStableAndVaried() {
        XCTAssertEqual(L.traits(id: "demo-01"), L.traits(id: "demo-01"))
        let all = (1...40).map { L.traits(id: String(format: "demo-%02d", $0)) }
        XCTAssertGreaterThan(Set(all.map(\.body)).count, 2)
        XCTAssertGreaterThan(Set(all.map(\.ears)).count, 2)
        for t in all {
            XCTAssertTrue((0.18...0.32).contains(t.eyeGap))
            XCTAssertTrue((0.62...0.78).contains(t.scale))
            XCTAssertTrue([2, 4].contains(t.feet))
        }
    }

    func testMoodAndFed() {
        XCTAssertEqual(L.mood(.working), .busy)
        XCTAssertEqual(L.mood(.waiting), .calling)
        XCTAssertEqual(L.mood(.idle), .asleep)
        XCTAssertEqual(L.mood(.error), .sick)
        XCTAssertEqual(L.mood(.done), .happy)
        XCTAssertEqual(L.fed(ModeDroid(id: "a", title: "a", status: .done)), 1)
        XCTAssertNil(L.fed(ModeDroid(id: "a", title: "a", status: .working)))
        XCTAssertEqual(L.fed(ModeDroid(id: "a", title: "a", status: .working, progress: 3)), 1)
    }

    func testUrgentFirst() {
        let ds = [ModeDroid(id: "a", title: "a", status: .done), ModeDroid(id: "b", title: "b", status: .waiting),
                  ModeDroid(id: "c", title: "c", status: .working), ModeDroid(id: "d", title: "d", status: .waiting)]
        XCTAssertEqual(L.ordered(ds), [1, 3, 2, 0])
    }

    func testHopIsBoundedAndOffWithReducedMotion() {
        for i in 0..<200 {
            let h = L.hop(Double(i) * 0.05, id: "x", reduceMotion: false)
            XCTAssertTrue((0...1).contains(h))
        }
        XCTAssertEqual(L.hop(1.3, id: "x", reduceMotion: true), 0)
        XCTAssertTrue((0..<200).contains { L.hop(Double($0) * 0.05, id: "x", reduceMotion: false) > 0.5 })
    }

    func testPenFitsEveryFleetSize() {
        for size in HUDSizePreset.allCases.compactMap(\.size).map({ CGSize(width: $0.width, height: $0.height) }) {
            for n in [0, 1, 12, 60] {
                let p = L.pen(count: n, in: size, gap: 4, minWidth: 36, maxWidth: 120, aspect: 1.2)
                if n == 0 { XCTAssertEqual(p, .empty); continue }
                XCTAssertEqual(p.visible + p.overflow, n)
                let slots = p.visible + (p.overflow > 0 ? 1 : 0)
                let o = L.origin(slots - 1, in: p, gap: 4)
                XCTAssertLessThanOrEqual(o.x + p.cell.width, size.width + 0.5)
                XCTAssertLessThanOrEqual(o.y + p.cell.height, size.height + 0.5)
            }
        }
    }
}
