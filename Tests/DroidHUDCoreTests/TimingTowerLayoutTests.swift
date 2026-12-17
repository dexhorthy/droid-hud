import XCTest
@testable import DroidHUDCore

final class TimingTowerLayoutTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_767_279_600)

    func entry(_ id: String, _ status: TimingTowerStatus, quiet: TimeInterval?, stint: TimeInterval? = 600,
               progress: Double? = nil, title: String? = nil) -> TimingTowerEntry {
        TimingTowerEntry(id: id, title: title ?? "Droid \(id)", status: status,
                         startedAt: stint.map { now.addingTimeInterval(-$0) },
                         lastActivity: quiet.map { now.addingTimeInterval(-$0) }, progress: progress)
    }

    func testOrderPutsRunningCarsFirstThenPitGarageFinishedOut() {
        let rows = TimingTowerLayout.rows([
            entry("e", .error, quiet: 1), entry("d", .done, quiet: 2), entry("i", .idle, quiet: 3),
            entry("w", .waiting, quiet: 4), entry("r", .working, quiet: 500),
        ], now: now)
        XCTAssertEqual(rows.map(\.id), ["r", "w", "i", "d", "e"])
        XCTAssertEqual(rows.map(\.flag), [.running, .pit, .garage, .finished, .out])
        XCTAssertEqual(rows.map(\.position), [1, 2, 3, 4, 5])
    }

    func testMostRecentActivityLeadsAndIntervalsAreToCarAhead() {
        let rows = TimingTowerLayout.rows([
            entry("b", .working, quiet: 10), entry("a", .working, quiet: 2), entry("c", .working, quiet: 40),
        ], now: now)
        XCTAssertEqual(rows.map(\.id), ["a", "b", "c"])
        XCTAssertNil(rows[0].interval)
        XCTAssertNil(rows[0].gap)
        XCTAssertEqual(rows[1].interval!, 8, accuracy: 0.001)
        XCTAssertEqual(rows[2].interval!, 30, accuracy: 0.001)
        XCTAssertEqual(rows[2].gap!, 38, accuracy: 0.001)
        XCTAssertEqual(rows[2].quiet!, 40, accuracy: 0.001)
    }

    func testMissingTimesSortLastInGroupAndHaveNoInterval() {
        let rows = TimingTowerLayout.rows([
            entry("x", .working, quiet: nil, stint: nil), entry("a", .working, quiet: 5),
        ], now: now)
        XCTAssertEqual(rows.map(\.id), ["a", "x"])
        XCTAssertNil(rows[1].interval)
        XCTAssertNil(rows[1].tyre)
        XCTAssertEqual(TimingTowerLayout.formatInterval(rows[1].interval), "—")
    }

    func testEmptyAndSingle() {
        XCTAssertTrue(TimingTowerLayout.rows([], now: now).isEmpty)
        XCTAssertEqual(TimingTowerLayout.lap([]).total, 0)
        let one = TimingTowerLayout.rows([entry("a", .idle, quiet: 9)], now: now)
        XCTAssertEqual(one.count, 1)
        XCTAssertNil(one[0].interval)
        XCTAssertEqual(TimingTowerLayout.lap(one).current, 1)
    }

    func testSixtyCarsHaveUniqueCodesAndPositions() {
        let entries = (0..<60).map { entry("id\($0)", .working, quiet: Double($0), title: "Fix the build") }
        let rows = TimingTowerLayout.rows(entries, now: now)
        XCTAssertEqual(Set(rows.map(\.code)).count, 60)
        XCTAssertTrue(rows.allSatisfy { $0.code.count == 3 })
        XCTAssertEqual(rows.map(\.position), Array(1...60))
    }

    func testDriverCodes() {
        let codes = TimingTowerLayout.driverCodes([
            ("1", "Refactor auth module"), ("2", "Radar view"), ("3", "x"), ("4", ""), ("5", "Refactor all mocks"),
        ])
        XCTAssertEqual(codes["1"], "RAM")
        XCTAssertEqual(codes["2"], "RAV")
        XCTAssertEqual(codes["3"], "XXX")
        XCTAssertEqual(codes["4"], "XXX".prefix(2) + "2")
        XCTAssertEqual(codes["5"], "RA2")
    }

    func testFormatting() {
        XCTAssertEqual(TimingTowerLayout.formatInterval(4.24), "+4.2")
        XCTAssertEqual(TimingTowerLayout.formatInterval(84), "+1:24")
        XCTAssertEqual(TimingTowerLayout.formatInterval(300), "+1 LAP")
        XCTAssertEqual(TimingTowerLayout.formatInterval(1000), "+3 LAPS")
        XCTAssertEqual(TimingTowerLayout.formatInterval(-3), "+0.0")
        XCTAssertEqual(TimingTowerLayout.formatClock(42), "0:42")
        XCTAssertEqual(TimingTowerLayout.formatClock(3729), "1:02:09")
        XCTAssertEqual(TimingTowerLayout.formatTokens(840), "840")
        XCTAssertEqual(TimingTowerLayout.formatTokens(12_400), "12.4K")
        XCTAssertEqual(TimingTowerLayout.formatTokens(1_200_000), "1.2M")
        XCTAssertEqual(TimingTowerLayout.formatTokens(nil), "—")
    }

    func testSectorsFromProgressAndStatus() {
        XCTAssertEqual(TimingTowerLayout.sectors(status: .working, progress: 0.1, stint: nil), [.current, .empty, .empty])
        XCTAssertEqual(TimingTowerLayout.sectors(status: .working, progress: 0.5, stint: nil), [.complete, .current, .empty])
        XCTAssertEqual(TimingTowerLayout.sectors(status: .working, progress: 1, stint: nil), [.complete, .complete, .current])
        XCTAssertEqual(TimingTowerLayout.sectors(status: .done, progress: 0.2, stint: nil), [.complete, .complete, .complete])
        XCTAssertEqual(TimingTowerLayout.sectors(status: .idle, progress: 0.4, stint: nil), [.complete, .empty, .empty])
        XCTAssertEqual(TimingTowerLayout.sectors(status: .working, progress: nil, stint: 250), [.complete, .complete, .current])
        XCTAssertEqual(TimingTowerLayout.sectors(status: .working, progress: nil, stint: 310), [.current, .empty, .empty])
    }

    func testFastestIsBestProgressRunningCarOnly() {
        let rows = TimingTowerLayout.rows([
            entry("a", .working, quiet: 1, progress: 0.3), entry("b", .working, quiet: 2, progress: 0.8),
            entry("c", .done, quiet: 3, progress: 1),
        ], now: now)
        XCTAssertEqual(rows.filter(\.fastest).map(\.id), ["b"])
        XCTAssertTrue(TimingTowerLayout.rows([entry("x", .idle, quiet: 1, progress: 0.9)], now: now).allSatisfy { !$0.fastest })
    }

    func testTyres() {
        XCTAssertEqual(TimingTowerLayout.tyre(60), .soft)
        XCTAssertEqual(TimingTowerLayout.tyre(20 * 60), .medium)
        XCTAssertEqual(TimingTowerLayout.tyre(2 * 3600), .hard)
    }

    func testPositionDeltas() {
        let d = TimingTowerLayout.positionDeltas(previous: ["a", "b", "c"], current: ["c", "a", "b", "n"])
        XCTAssertEqual(d, ["c": 2, "a": -1, "b": -1])
    }

    func testFit() {
        XCTAssertEqual(TimingTowerLayout.fit(total: 5, height: 200, rowHeight: 24, footerHeight: 20).shown, 5)
        let f = TimingTowerLayout.fit(total: 12, height: 200, rowHeight: 24, footerHeight: 20)
        XCTAssertEqual(f.shown, 7)
        XCTAssertEqual(f.overflow, 5)
        XCTAssertEqual(TimingTowerLayout.fit(total: 3, height: 0, rowHeight: 24, footerHeight: 20).overflow, 3)
    }

    func testTicker() {
        XCTAssertEqual(TimingTowerLayout.tickerStart(elapsed: 100, count: 4, visible: 6), 0)
        XCTAssertEqual(TimingTowerLayout.tickerStart(elapsed: 9, count: 10, visible: 4, dwell: 4), 2)
        XCTAssertEqual(TimingTowerLayout.tickerStart(elapsed: 41, count: 10, visible: 4, dwell: 4), 0)
        XCTAssertEqual(TimingTowerLayout.tickerWindow(start: 8, count: 10, visible: 4), [8, 9, 0, 1])
        XCTAssertEqual(TimingTowerLayout.tickerWindow(start: 0, count: 3, visible: 5), [0, 1, 2])
        XCTAssertEqual(TimingTowerLayout.tickerWindow(start: 0, count: 0, visible: 5), [])
    }

    func testSweepPhase() {
        XCTAssertEqual(TimingTowerLayout.sweepPhase(1.4), 0.5, accuracy: 1e-9)
        XCTAssertEqual(TimingTowerLayout.sweepPhase(-0.7), 0.75, accuracy: 1e-9)
    }
    func testTrackPointOnSquareCircuit() {
        let rect = CGRect(x: 0, y: 0, width: 100, height: 100)
        func p(_ f: Double) -> CGPoint { TimingTowerLayout.trackPoint(fraction: f, in: rect, radius: 0) }
        XCTAssertEqual(p(0).x, 50, accuracy: 1e-6); XCTAssertEqual(p(0).y, 100, accuracy: 1e-6)
        XCTAssertEqual(p(0.125).x, 100, accuracy: 1e-6); XCTAssertEqual(p(0.125).y, 100, accuracy: 1e-6)
        XCTAssertEqual(p(0.25).x, 100, accuracy: 1e-6); XCTAssertEqual(p(0.25).y, 50, accuracy: 1e-6)
        XCTAssertEqual(p(0.5).x, 50, accuracy: 1e-6); XCTAssertEqual(p(0.5).y, 0, accuracy: 1e-6)
        XCTAssertEqual(p(0.75).x, 0, accuracy: 1e-6); XCTAssertEqual(p(0.75).y, 50, accuracy: 1e-6)
        XCTAssertEqual(p(1).x, 50, accuracy: 1e-6); XCTAssertEqual(p(-0.25).x, 0, accuracy: 1e-6)
    }

    func testTrackPointStaysOnRoundedCircuit() {
        let rect = CGRect(x: 10, y: 20, width: 200, height: 80)
        for i in 0..<200 {
            let pt = TimingTowerLayout.trackPoint(fraction: Double(i) / 200, in: rect, radius: 20)
            XCTAssertGreaterThanOrEqual(pt.x, rect.minX - 1e-6); XCTAssertLessThanOrEqual(pt.x, rect.maxX + 1e-6)
            XCTAssertGreaterThanOrEqual(pt.y, rect.minY - 1e-6); XCTAssertLessThanOrEqual(pt.y, rect.maxY + 1e-6)
        }
        // Continuity: neighbouring fractions stay close.
        var prev = TimingTowerLayout.trackPoint(fraction: 0, in: rect, radius: 20)
        for i in 1...400 {
            let pt = TimingTowerLayout.trackPoint(fraction: Double(i) / 400, in: rect, radius: 20)
            XCTAssertLessThan(hypot(pt.x - prev.x, pt.y - prev.y), 2)
            prev = pt
        }
    }

    func testTrackFraction() {
        let rows = TimingTowerLayout.rows([
            entry("a", .working, quiet: 1, stint: 150), entry("b", .working, quiet: 2, progress: 0.4),
            entry("w", .waiting, quiet: 3), entry("d", .done, quiet: 4),
        ], now: now)
        let byID = Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0) })
        XCTAssertEqual(TimingTowerLayout.trackFraction(byID["a"]!)!, 0.5, accuracy: 1e-9)
        XCTAssertEqual(TimingTowerLayout.trackFraction(byID["b"]!)!, 0.4, accuracy: 1e-9)
        XCTAssertNil(TimingTowerLayout.trackFraction(byID["w"]!))
        XCTAssertNil(TimingTowerLayout.trackFraction(byID["d"]!))
    }
}
