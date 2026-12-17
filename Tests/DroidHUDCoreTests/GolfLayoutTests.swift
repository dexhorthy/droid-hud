import XCTest
@testable import DroidHUDCore

final class GolfLayoutTests: XCTestCase {
    let now = ModeDroid.demoNow
    let sizes: [(Double, Double)] = [(880, 44), (200, 600), (216, 170), (396, 440), (776, 520), (280, 360)]

    func d(_ id: String, _ s: ModeStatus, progress: Double? = nil, last: Double? = nil) -> ModeDroid {
        ModeDroid(id: id, title: id, status: s, lastActivity: last.map { ModeDroid.demoNow.addingTimeInterval(-$0 * 60) },
                  progress: progress)
    }

    func testAreasAndHoled() {
        XCTAssertEqual(GolfLayout.area(.idle), .tee)
        XCTAssertEqual(GolfLayout.area(.error), .bunker)
        XCTAssertEqual(GolfLayout.area(.working), .fairway)
        XCTAssertEqual(GolfLayout.area(.waiting), .fairway)
        XCTAssertNil(GolfLayout.area(.done))
        let list = [d("i", .idle), d("w", .working), d("q1", .waiting, last: 2), d("q2", .waiting, last: 20),
                    d("x", .error), d("f", .done), d("g", .done)]
        XCTAssertEqual(GolfLayout.inPlay(list).map(\.id), ["q2", "q1", "x", "w", "i"])
        XCTAssertEqual(GolfLayout.holed(list), 2)
    }

    func testGroundsDoNotOverlapAndFit() {
        for (w, h) in sizes {
            let g = GolfLayout.grounds(width: w, height: h)
            let all = [g.tee, g.fairway, g.bunker, g.green]
            let box = GolfLayout.Rect(x: 0, y: 0, w: w, h: h)
            for (i, a) in all.enumerated() {
                XCTAssertTrue(box.contains(a), "\(w)x\(h) part \(i)")
                XCTAssertGreaterThan(a.w, 0); XCTAssertGreaterThan(a.h, 0)
                for b in all[(i + 1)...] { XCTAssertFalse(a.intersects(b), "\(w)x\(h)") }
            }
        }
        XCTAssertTrue(GolfLayout.grounds(width: 200, height: 600).vertical)
        XCTAssertFalse(GolfLayout.grounds(width: 776, height: 520).vertical)
    }

    func testBallsStayInTheirAreaApartAndCountedAt0_1_12_60() {
        for n in [0, 1, 12, 60] {
            let all = ModeDroid.demo(count: n)
            for (w, h) in sizes {
                let c = GolfLayout.course(all, width: w, height: h, radius: 7, now: now)
                XCTAssertEqual(c.balls.count + c.hidden, GolfLayout.inPlay(all).count, "n=\(n) \(w)x\(h)")
                XCTAssertEqual(c.holed, GolfLayout.holed(all))
                for b in c.balls {
                    let area: GolfLayout.Rect
                    switch b.area {
                    case .tee: area = c.grounds.tee
                    case .fairway: area = c.grounds.fairway
                    case .bunker: area = c.grounds.bunker
                    }
                    XCTAssertEqual(GolfLayout.area(b.droid.status), b.area)
                    let ball = GolfLayout.Rect(x: b.center.x - c.radius, y: b.center.y - c.radius, w: 2 * c.radius, h: 2 * c.radius)
                    XCTAssertTrue(area.contains(ball), "n=\(n) \(w)x\(h) \(b.droid.id)")
                }
                for i in c.balls.indices {
                    for j in c.balls.indices where j > i {
                        let dist = hypot(c.balls[i].center.x - c.balls[j].center.x, c.balls[i].center.y - c.balls[j].center.y)
                        XCTAssertGreaterThanOrEqual(dist, 2 * c.radius, "n=\(n) \(w)x\(h)")
                    }
                }
            }
        }
    }

    func testFlagsStayClearOfOtherBallsOnBoards() {
        let all = ModeDroid.demo(count: 60)
        for (w, h) in sizes where h >= 80 {
            let c = GolfLayout.course(all, width: w, height: h, radius: 7, now: now)
            for i in c.balls.indices {
                guard let f = c.flag(i) else { continue }
                XCTAssertGreaterThanOrEqual(f.y, -0.001, "\(w)x\(h)")
                for (j, b) in c.balls.enumerated() where j != i {
                    let ball = GolfLayout.Rect(x: b.center.x - c.radius, y: b.center.y - c.radius, w: 2 * c.radius, h: 2 * c.radius)
                    XCTAssertFalse(f.intersects(ball), "\(w)x\(h) flag \(c.balls[i].droid.id) hits \(b.droid.id)")
                }
            }
        }
    }

    func testFurtherAlongMeansCloserToTheGreen() {
        let list = [d("slow", .working, progress: 0.1), d("fast", .working, progress: 0.9)]
        let h = GolfLayout.course(list, width: 776, height: 520, radius: 7, now: now)
        let x = Dictionary(uniqueKeysWithValues: h.balls.map { ($0.droid.id, $0.center) })
        XCTAssertLessThan(x["slow"]!.x, x["fast"]!.x)
        let v = GolfLayout.course(list, width: 200, height: 600, radius: 7, now: now)
        let y = Dictionary(uniqueKeysWithValues: v.balls.map { ($0.droid.id, $0.center) })
        XCTAssertGreaterThan(y["slow"]!.y, y["fast"]!.y)
    }

    func testLongRunningBallsSpreadOutInsteadOfPilingAtTheGreen() {
        let list = (0..<12).map { i in
            ModeDroid(id: "w\(i)", title: "w\(i)", status: .working, startedAt: now.addingTimeInterval(-Double(5 + i) * 3600))
        }
        let along = GolfLayout.distances(list, now: now)
        let values = list.map { along[$0.id]! }
        XCTAssertEqual(values.min()!, 0.08, accuracy: 1e-9)
        XCTAssertEqual(values.max()!, 0.92, accuracy: 1e-9)
        XCTAssertGreaterThan(along["w11"]!, along["w0"]!)
        let c = GolfLayout.course(list, width: 280, height: 360, radius: 6, now: now)
        let xs = c.balls.map(\.center.x)
        XCTAssertGreaterThan(xs.max()! - xs.min()!, c.grounds.fairway.w * 0.6)
        XCTAssertEqual(GolfLayout.distances([d("p", .working, progress: 0.3)], now: now)["p"], 0.3)
    }

    func testDistance() {
        XCTAssertEqual(GolfLayout.distance(d("a", .working, progress: 1.4), now: now), 1)
        let fresh = ModeDroid(id: "b", title: "b", status: .working, startedAt: now)
        let old = ModeDroid(id: "c", title: "c", status: .working, startedAt: now.addingTimeInterval(-3 * 3600))
        XCTAssertEqual(GolfLayout.distance(fresh, now: now), 0, accuracy: 1e-9)
        XCTAssertGreaterThan(GolfLayout.distance(old, now: now), 0.9)
        XCTAssertLessThan(GolfLayout.distance(old, now: now), 1)
        let none = GolfLayout.distance(d("z", .working), now: now)
        XCTAssertTrue(none >= 0.15 && none <= 0.85)
    }

    func testNeedsYouIsNeverTheOneHiddenAndDrawsLast() {
        var list = (0..<80).map { d("w\($0)", .working) }
        list.append(d("ask", .waiting))
        let c = GolfLayout.course(list, width: 216, height: 170, radius: 7, now: now, minRadius: 7)
        XCTAssertGreaterThan(c.hidden, 0)
        XCTAssertEqual(c.balls.last?.droid.id, "ask")
    }

    func testStableAndHitTests() {
        let all = ModeDroid.demo(count: 12)
        let a = GolfLayout.course(all, width: 396, height: 440, radius: 8, now: now)
        XCTAssertEqual(a, GolfLayout.course(all, width: 396, height: 440, radius: 8, now: now))
        XCTAssertEqual(a.index(at: a.balls[2].center), 2)
        XCTAssertNil(a.index(at: .init(x: -50, y: -50)))
    }

    func testLabelsNeverOverlapAndNeedsYouWins() {
        let all = ModeDroid.demo(count: 60)
        let c = GolfLayout.course(all, width: 396, height: 440, radius: 7, now: now)
        let bounds = GolfLayout.Rect(x: 0, y: 0, w: 396, h: 440)
        let green = c.grounds.disc
        let rects = GolfLayout.labels(c, sizes: c.balls.map { _ in (w: 70, h: 10) }, bounds: bounds, avoid: [green])
        let placed = rects.compactMap { $0 }
        for (i, a) in placed.enumerated() {
            XCTAssertTrue(bounds.contains(a))
            XCTAssertFalse(a.intersects(green))
            for b in placed[(i + 1)...] { XCTAssertFalse(a.intersects(b)) }
            for (j, ball) in c.balls.enumerated() where rects[j] != a {
                let br = GolfLayout.Rect(x: ball.center.x - c.radius, y: ball.center.y - c.radius, w: 2 * c.radius, h: 2 * c.radius)
                XCTAssertFalse(a.intersects(br))
            }
        }
        let asks = c.balls.indices.filter { c.balls[$0].droid.status == .waiting }
        XCTAssertGreaterThanOrEqual(asks.filter { rects[$0] != nil }.count, asks.count - 1)
    }

    func testEntryRippleOnceThenStill() {
        XCTAssertEqual(GolfLayout.entryRipple(elapsed: 0), 0)
        XCTAssertEqual(GolfLayout.entryRipple(elapsed: 0.3)!, 0.5, accuracy: 1e-9)
        for t in [-0.1, 0.6, 1.4, 2.8, 3600] { XCTAssertNil(GolfLayout.entryRipple(elapsed: t)) }
    }

    func testTallyShortTitleAndCups() {
        XCTAssertEqual(GolfLayout.tally([]), "Course is empty")
        XCTAssertEqual(GolfLayout.tally([d("a", .waiting), d("b", .error), d("c", .done)]),
                       "1 needs you · 2 in play · 1 in a bunker · 1 holed")
        XCTAssertEqual(GolfLayout.shortTitle("Fix flaky login test", max: 12), "Fix flaky l…")
        let fit = GolfLayout.cups(30, width: 100, glyph: 10, gap: 4)
        XCTAssertEqual(fit.shown + fit.hidden, 30)
        XCTAssertEqual(GolfLayout.cups(3, width: 100, glyph: 10, gap: 4).hidden, 0)
    }
}
