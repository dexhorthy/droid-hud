import XCTest
@testable import DroidHUDCore

final class GardenLayoutTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_767_279_600)

    func input(_ id: String, _ s: GardenStatus, age: TimeInterval = 600, idle: TimeInterval = 0, progress: Double? = nil) -> GardenPlantInput {
        GardenPlantInput(id: id, status: s, startedAt: now.addingTimeInterval(-age),
                         lastActivity: now.addingTimeInterval(-idle), progress: progress)
    }

    func testGrowthUsesProgressAndClamps() {
        XCTAssertEqual(GardenLayout.growth(progress: 0.4, age: 0, status: .working), 0.4)
        XCTAssertEqual(GardenLayout.growth(progress: 1.7, age: 0, status: .working), 1)
        XCTAssertEqual(GardenLayout.growth(progress: -1, age: 0, status: .working), 0)
        XCTAssertEqual(GardenLayout.growth(progress: .nan, age: 0, status: .working), 0)
        XCTAssertEqual(GardenLayout.growth(progress: 0.1, age: 0, status: .done), 1)
    }

    func testGrowthWithoutProgressRisesWithAgeButNeverBlooms() {
        let ages: [TimeInterval] = [0, 60, 600, 3600, 86_400]
        let g = ages.map { GardenLayout.growth(progress: nil, age: $0, status: .working) }
        XCTAssertEqual(g[0], 0)
        for i in 1..<g.count { XCTAssertGreaterThan(g[i], g[i - 1]) }
        XCTAssertLessThanOrEqual(g.last!, GardenLayout.unknownGrowthCap)
    }

    func testWiltOnlyAfterGraceAndOnlyWhenResting() {
        XCTAssertEqual(GardenLayout.wilt(status: .idle, idle: 5 * 60), 0)
        XCTAssertEqual(GardenLayout.wilt(status: .idle, idle: 3 * 3600), 1)
        let mid = GardenLayout.wilt(status: .idle, idle: 60 * 60)
        XCTAssert(mid > 0 && mid < 1)
        XCTAssertEqual(GardenLayout.wilt(status: .working, idle: 10 * 3600), 0)
        XCTAssertEqual(GardenLayout.wilt(status: .done, idle: 10 * 3600), 0)
        XCTAssertGreaterThan(GardenLayout.wilt(status: .waiting, idle: 90 * 60), 0)
    }

    func testStatusesMapToBotany() {
        let err = GardenLayout.plant(input("e", .error), now: now)
        XCTAssertTrue(err.dryLeaf)
        let done = GardenLayout.plant(input("d", .done, progress: 0.2), now: now)
        XCTAssertEqual(done.stage, .bloom)
        XCTAssertEqual(done.leafCount, 6)
        let fresh = GardenLayout.plant(input("f", .working, age: 5), now: now)
        XCTAssertEqual(fresh.stage, .seed)
        XCTAssertEqual(fresh.leafCount, 0)
        XCTAssertTrue(GardenLayout.leaves(for: fresh).isEmpty)
        let ripe = GardenLayout.plant(input("r", .working, progress: 0.8), now: now)
        XCTAssertEqual(ripe.stage, .bud)
        XCTAssertFalse(ripe.dryLeaf)
    }

    func testMissingDatesAreSafe() {
        let p = GardenLayout.plant(GardenPlantInput(id: "x", status: .idle, startedAt: nil, lastActivity: nil, progress: nil), now: now)
        XCTAssertEqual(p.ageSeconds, 0)
        XCTAssertEqual(p.wilt, 0)
        XCTAssertEqual(p.stage, .seed)
    }

    func testDeterministicShape() {
        XCTAssertEqual(GardenLayout.hash("abc"), GardenLayout.hash("abc"))
        XCTAssertNotEqual(GardenLayout.hash("abc"), GardenLayout.hash("abd"))
        for salt in 0..<50 as Range<UInt64> {
            let u = GardenLayout.unit(GardenLayout.hash("abc"), salt)
            XCTAssert(u >= 0 && u < 1)
        }
        let a = GardenLayout.plant(input("same", .working), now: now)
        let b = GardenLayout.plant(input("same", .working), now: now)
        XCTAssertEqual(a, b)
        XCTAssertLessThanOrEqual(abs(a.lean), 0.12)
    }

    func testOrderIsByPlantingTime() {
        let xs = [input("b", .working, age: 10), input("a", .idle, age: 100), input("c", .done, age: 10),
                  GardenPlantInput(id: "n", status: .idle, startedAt: nil, lastActivity: nil, progress: nil)]
        XCTAssertEqual(GardenLayout.ordered(xs).map(\.id), ["a", "b", "c", "n"])
    }

    func testGridFitsEveryCountAndSize() {
        let sizes = [CGSize(width: 1200, height: 80), CGSize(width: 220, height: 700), CGSize(width: 240, height: 240),
                     CGSize(width: 420, height: 520), CGSize(width: 900, height: 600)]
        for size in sizes {
            for n in [0, 1, 2, 12, 60] {
                let rect = CGRect(origin: CGPoint(x: 5, y: 7), size: size)
                let s = GardenLayout.slots(count: n, in: rect)
                XCTAssertEqual(s.count, n)
                for r in s {
                    XCTAssertGreaterThanOrEqual(r.minX, rect.minX - 0.001)
                    XCTAssertLessThanOrEqual(r.maxX, rect.maxX + 0.001)
                    XCTAssertGreaterThanOrEqual(r.minY, rect.minY - 0.001)
                    XCTAssertLessThanOrEqual(r.maxY, rect.maxY + 0.001)
                }
                // No two plants share a plot.
                for i in 0..<s.count { for j in (i + 1)..<max(s.count, i + 1) { XCTAssertFalse(s[i].intersects(s[j].insetBy(dx: 0.5, dy: 0.5))) } }
                if n > 0 {
                    let g = GardenLayout.grid(count: n, in: size)
                    XCTAssertGreaterThanOrEqual(g.rows * g.cols, n)
                    XCTAssertLessThan((g.rows - 1) * g.cols, n, "no empty rows")
                }
            }
        }
    }

    func testStripIsOneBedAndColumnStacks() {
        XCTAssertEqual(GardenLayout.grid(count: 60, in: CGSize(width: 1200, height: 80), maxRows: 1).rows, 1)
        XCTAssertEqual(GardenLayout.grid(count: 12, in: CGSize(width: 1200, height: 80)).rows, 1)
        XCTAssertGreaterThan(GardenLayout.grid(count: 12, in: CGSize(width: 220, height: 700)).rows, 3)
    }

    func testShortLastRowIsCentred() {
        let s = GardenLayout.slots(count: 5, in: CGRect(x: 0, y: 0, width: 300, height: 200), plantAspect: 1)
        let rows = Dictionary(grouping: s, by: { $0.minY })
        let last = rows[rows.keys.max()!]!
        let left = last.map(\.minX).min()!, right = 300 - last.map(\.maxX).max()!
        XCTAssertEqual(left, right, accuracy: 0.001)
    }

    func testHitTest() {
        let s = GardenLayout.slots(count: 3, in: CGRect(x: 0, y: 0, width: 300, height: 100), plantAspect: 1)
        XCTAssertEqual(GardenLayout.hit(CGPoint(x: 150, y: 50), slots: s), 1)
        XCTAssertNil(GardenLayout.hit(CGPoint(x: 500, y: 50), slots: s))
    }

    func testWiltBendsTheStemDown() {
        let base = CGPoint(x: 100, y: 200)
        let upright = GardenLayout.stem(base: base, height: 100, lean: 0, wilt: 0, sway: 0, droopSide: 1)
        let wilted = GardenLayout.stem(base: base, height: 100, lean: 0, wilt: 1, sway: 0, droopSide: 1)
        XCTAssertEqual(upright.tip.x, 100, accuracy: 0.001)
        XCTAssertLessThan(upright.tip.y, wilted.tip.y)
        XCTAssertGreaterThan(wilted.tip.x, 100)
        XCTAssertEqual(upright.point(at: 0), base)
        XCTAssertEqual(upright.point(at: 1), upright.tip)
        XCTAssertEqual(upright.heading(at: 0.5), 0, accuracy: 0.001)
        XCTAssertGreaterThan(wilted.heading(at: 1), .pi / 2, "a fully wilted tip points at the ground")
    }

    func testReduceMotionStillsTheGarden() {
        let p = GardenLayout.plant(input("w", .working), now: now)
        XCTAssertEqual(GardenLayout.sway(p, time: 12.3, reduceMotion: true), 0)
        let amp = GardenLayout.swayAmplitude(.working, wilt: 0, reduceMotion: false)
        XCTAssertLessThanOrEqual(abs(GardenLayout.sway(p, time: 12.3, reduceMotion: false)), amp)
        XCTAssertGreaterThan(amp, GardenLayout.swayAmplitude(.idle, wilt: 0, reduceMotion: false))
    }

    func testLeavesStayOnTheStem() {
        let p = GardenLayout.plant(input("l", .working, progress: 0.9), now: now)
        let leaves = GardenLayout.leaves(for: p)
        XCTAssertEqual(leaves.count, p.leafCount)
        for l in leaves {
            XCTAssert(l.t > 0 && l.t <= 0.8)
            XCTAssert(l.length > 0 && l.length < 0.4)
        }
        XCTAssertEqual(Set(leaves.map(\.side)).count, 2, "leaves alternate")
    }

    func testLabels() {
        XCTAssertEqual(GardenLayout.ageLabel(42), "42s")
        XCTAssertEqual(GardenLayout.ageLabel(600), "10m")
        XCTAssertEqual(GardenLayout.ageLabel(7200), "2h")
        XCTAssertEqual(GardenLayout.ageLabel(200_000), "2d")
        XCTAssertEqual(GardenLayout.truncate("hello world", maxChars: 6), "hello…")
        XCTAssertEqual(GardenLayout.truncate("hi", maxChars: 6), "hi")
        XCTAssertEqual(GardenLayout.truncate("hi", maxChars: 0), "")
    }

    func testCensus() {
        let ps = [input("a", .working), input("b", .done), input("c", .error), input("d", .idle, idle: 3 * 3600),
                  input("e", .waiting)].map { GardenLayout.plant($0, now: now) }
        let c = GardenLayout.census(ps)
        XCTAssertEqual(c.growing, 1)
        XCTAssertEqual(c.blooming, 1)
        XCTAssertEqual(c.dry, 1)
        XCTAssertEqual(c.wilting, 1)
        XCTAssertEqual(c.needsYou, 1)
    }
}
