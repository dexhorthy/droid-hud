import XCTest
@testable import DroidHUDCore

final class FishingLayoutTests: XCTestCase {
    func d(_ id: String, _ s: ModeStatus, last: Double? = nil) -> ModeDroid {
        ModeDroid(id: id, title: id, status: s, lastActivity: last.map { ModeDroid.demoNow.addingTimeInterval(-$0 * 60) })
    }

    func testWaterOrderAndCreel() {
        let list = [d("i", .idle), d("w", .working), d("b1", .waiting, last: 2), d("b2", .waiting, last: 20),
                    d("x", .error), d("f", .done)]
        XCTAssertEqual(FishingLayout.water(list).map(\.id), ["b2", "b1", "x", "w", "i"])
        XCTAssertEqual(FishingLayout.creel(list), 1)
    }

    func testBobbersStayInsideAndApartAt0_1_12_60() {
        let sizes: [(Double, Double)] = [(560, 40), (190, 560), (210, 150), (388, 400), (768, 480)]
        for n in [0, 1, 12, 60] {
            let all = ModeDroid.demo(count: n)
            for (w, h) in sizes {
                let p = FishingLayout.pond(all, width: w, height: h, radius: 7)
                XCTAssertEqual(p.droids.count + p.hidden, FishingLayout.water(all).count, "n=\(n) \(w)x\(h)")
                XCTAssertEqual(p.droids.count, p.centers.count)
                for c in p.centers {
                    XCTAssertGreaterThanOrEqual(c.x - p.radius, -0.001); XCTAssertLessThanOrEqual(c.x + p.radius, w + 0.001)
                    XCTAssertGreaterThanOrEqual(c.y - p.radius, -0.001); XCTAssertLessThanOrEqual(c.y + p.radius, h + 0.001)
                }
                for i in p.centers.indices {
                    for j in p.centers.indices where j > i {
                        let dist = hypot(p.centers[i].x - p.centers[j].x, p.centers[i].y - p.centers[j].y)
                        XCTAssertGreaterThanOrEqual(dist, 2 * p.radius, "n=\(n) \(w)x\(h)")
                    }
                }
            }
        }
    }

    func testBitesAreNeverTheOnesHiddenAndDrawLast() {
        var list = (0..<40).map { d("w\($0)", .working) }
        list.append(d("bite", .waiting))
        let p = FishingLayout.pond(list, width: 60, height: 40, radius: 7, minRadius: 7)
        XCTAssertGreaterThan(p.hidden, 0)
        XCTAssertEqual(p.droids.last?.id, "bite")
    }

    func testPondIsStableAndHitTests() {
        let all = ModeDroid.demo(count: 12)
        let a = FishingLayout.pond(all, width: 300, height: 200, radius: 8)
        XCTAssertEqual(a, FishingLayout.pond(all, width: 300, height: 200, radius: 8))
        XCTAssertEqual(a.index(at: a.centers[3]), 3)
        XCTAssertNil(a.index(at: .init(x: -50, y: -50)))
    }

    func testDriftAndRipple() {
        XCTAssertEqual(FishingLayout.drift("a", t: 10, amplitude: 0), .init(x: 0, y: 0))
        for t in stride(from: 0.0, to: 20, by: 0.7) {
            let p = FishingLayout.drift("a", t: t, amplitude: 3)
            XCTAssertLessThanOrEqual(hypot(p.x, p.y), 3 * 1.2)
            let r = FishingLayout.ripple("a", t: t, period: 2.5)
            XCTAssertTrue(r >= 0 && r < 1)
        }
    }

    func testUnitSpreadsSimilarIds() {
        let a = FishingLayout.unit("demo-01", salt: 1), b = FishingLayout.unit("demo-02", salt: 1)
        XCTAssertGreaterThan(abs(a - b), 0.01)
    }

    func testCreelFitAndTally() {
        XCTAssertEqual(FishingLayout.fish(3, width: 100, glyph: 16, gap: 4).hidden, 0)
        let many = FishingLayout.fish(30, width: 100, glyph: 16, gap: 4)
        XCTAssertEqual(many.shown, 4)
        XCTAssertEqual(many.shown + many.hidden, 30)
        XCTAssertEqual(FishingLayout.tally([]), "Nothing biting")
        XCTAssertEqual(FishingLayout.tally([d("a", .waiting), d("b", .done)]), "1 bite · 1 line out · 1 in the creel")
    }
}
