import XCTest
@testable import DroidHUDCore

final class PinballLayoutTests: XCTestCase {
    private let now = ModeDroid.demoNow
    private func d(_ id: String, _ s: ModeStatus, _ ws: String? = "a", ago: Double = 60) -> ModeDroid {
        ModeDroid(id: id, title: id, status: s, workstream: ws, lastActivity: now.addingTimeInterval(-ago))
    }

    func testEmpty() {
        XCTAssertTrue(PinballLayout.bumpers(for: [], maxBumpers: 6).isEmpty)
        XCTAssertTrue(PinballLayout.place([], in: CGRect(x: 0, y: 0, width: 100, height: 100)).isEmpty)
        XCTAssertEqual(PinballLayout.score([], bumpers: []), 0)
    }

    func testBumpersSplitWaitingAndLight() {
        let b = PinballLayout.bumpers(for: [d("1", .waiting), d("2", .working), d("3", .done, "b"), d("4", .idle, nil)], maxBumpers: 6)
        XCTAssertEqual(b.map(\.name), ["a", "b", PinballLayout.unassignedName])
        XCTAssertEqual(b[0].waitingIDs, ["1"])
        XCTAssertEqual(b[0].droidIDs, ["2"])
        XCTAssertTrue(b[0].isLit)
        XCTAssertFalse(b[1].isLit)
        XCTAssertEqual(b[1].done, 1)
    }

    func testExtraWorkstreamsFoldIntoOther() {
        let b = PinballLayout.bumpers(for: (0..<9).map { d("\($0)", .working, "w\($0)") }, maxBumpers: 4)
        XCTAssertEqual(b.count, 4)
        XCTAssertEqual(b.last?.name, PinballLayout.otherName)
        XCTAssertEqual(b.reduce(0) { $0 + $1.total }, 9)
    }

    func testLaneBallsOldestWaitFirst() {
        XCTAssertEqual(PinballLayout.laneBalls([d("new", .waiting, ago: 5), d("old", .waiting, ago: 500), d("x", .working)]), ["old", "new"])
    }

    func testScoreAndMultiplier() {
        let droids = [d("1", .done, "a"), d("2", .working, "a"), d("3", .working, "b")]
        let b = PinballLayout.bumpers(for: droids, maxBumpers: 6)
        XCTAssertEqual(PinballLayout.multiplier(b), 2)
        XCTAssertEqual(PinballLayout.score(droids, bumpers: b), 2400)
        XCTAssertEqual(PinballLayout.reelDigits(2400), [0, 0, 0, 2, 4, 0, 0])
        XCTAssertEqual(PinballLayout.reelDigits(99_999_999), [9, 9, 9, 9, 9, 9, 9])
    }

    func testRowsCoverEveryBumper() {
        for n in 0...10 { XCTAssertEqual(PinballLayout.rows(for: n).reduce(0, +), n) }
        XCTAssertEqual(PinballLayout.rows(for: 3), [2, 1])
    }

    func testPlacedBumpersStayInsideAndApart() {
        let area = CGRect(x: 10, y: 20, width: 300, height: 240)
        for n in 1...6 {
            let b = PinballLayout.bumpers(for: (0..<(n * 3)).map { d("\($0)", .working, "w\($0 % n)") }, maxBumpers: 6)
            let placed = PinballLayout.place(b, in: area)
            XCTAssertEqual(placed.count, n)
            for p in placed { XCTAssertTrue(area.contains(p.center)); XCTAssertGreaterThan(p.radius, 0) }
            for (i, a) in placed.enumerated() {
                for c in placed.dropFirst(i + 1) {
                    XCTAssertGreaterThan(hypot(Double(a.center.x - c.center.x), Double(a.center.y - c.center.y)), a.radius + c.radius)
                }
            }
        }
    }

    func testBumperRadiusIsCapped() {
        let b = PinballLayout.bumpers(for: [d("1", .working)], maxBumpers: 6)
        XCTAssertEqual(PinballLayout.place(b, in: CGRect(x: 0, y: 0, width: 800, height: 800), maxRadius: 30)[0].radius, 30)
    }

    func testRingMarksClearTheBumperAndKeepPitch() {
        let pts = PinballLayout.ring(count: 30, center: .zero, radius: 10, pitch: 8)
        XCTAssertEqual(pts.count, 30)
        for p in pts { XCTAssertGreaterThanOrEqual(hypot(Double(p.x), Double(p.y)), 17 - 1e-9) }
        var minGap = Double.infinity
        for i in pts.indices { for j in pts.indices where j > i { minGap = min(minGap, hypot(Double(pts[i].x - pts[j].x), Double(pts[i].y - pts[j].y))) } }
        XCTAssertGreaterThanOrEqual(minGap, 7.5)
        let ext = PinballLayout.extent(count: 30, radius: 10, pitch: 8)
        for p in pts { XCTAssertLessThanOrEqual(hypot(Double(p.x), Double(p.y)), ext) }
        XCTAssertEqual(PinballLayout.extent(count: 0, radius: 10, pitch: 8), 10)
    }

    func testLaneCentresAndOverflows() {
        let a = PinballLayout.lane(count: 3, center: CGPoint(x: 50, y: 0), width: 100, pitch: 10)
        XCTAssertEqual(a.points.map(\.x), [40, 50, 60])
        XCTAssertEqual(a.hidden, 0)
        let b = PinballLayout.lane(count: 20, center: .zero, width: 40, pitch: 10)
        XCTAssertEqual(b.points.count, 4)
        XCTAssertEqual(b.hidden, 16)
    }
}
