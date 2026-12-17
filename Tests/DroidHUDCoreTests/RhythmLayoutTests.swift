import XCTest
@testable import DroidHUDCore

final class RhythmLayoutTests: XCTestCase {
    private let now = ModeDroid.demoNow
    private func d(_ id: String, _ s: ModeStatus, _ ws: String? = "a", progress: Double? = nil, ago: Double = 60) -> ModeDroid {
        ModeDroid(id: id, title: id, status: s, workstream: ws, startedAt: now.addingTimeInterval(-ago - 600),
                  lastActivity: now.addingTimeInterval(-ago), progress: progress)
    }

    func testEmpty() {
        XCTAssertTrue(RhythmLayout.lanes(for: [], maxLanes: 4, now: now).isEmpty)
        XCTAssertEqual(RhythmLayout.combo([]), 0)
        XCTAssertEqual(RhythmLayout.score([]), 0)
    }

    func testLaneOrderBusiestFirstUnassignedLast() {
        let lanes = RhythmLayout.lanes(for: [d("1", .working, nil), d("2", .working, nil), d("3", .idle, "b"),
                                             d("4", .idle, "a"), d("5", .idle, "a")], maxLanes: 5, now: now)
        XCTAssertEqual(lanes.map(\.name), ["a", "b", RhythmLayout.unassignedName])
    }

    func testExtraWorkstreamsFoldIntoOther() {
        let droids = (0..<10).map { d("\($0)", .working, "ws\($0)") }
        let lanes = RhythmLayout.lanes(for: droids, maxLanes: 3, now: now)
        XCTAssertEqual(lanes.count, 3)
        XCTAssertEqual(lanes.last?.name, RhythmLayout.otherName)
        XCTAssertEqual(lanes.reduce(0) { $0 + $1.notes.count }, 10)
    }

    func testWaitingSitsOnTheLineSideBySide() {
        let notes = RhythmLayout.notes([d("a", .waiting), d("b", .waiting), d("c", .waiting)], now: now)
        XCTAssertTrue(notes.allSatisfy { $0.depth == 0 })
        XCTAssertEqual(notes.map(\.slot), [0, -1, 1])
    }

    func testSlotOrder() {
        XCTAssertEqual((0..<5).map(RhythmLayout.slotOrder), [0, -1, 1, -2, 2])
    }

    func testWorkingNotesApproachWithProgress() {
        XCTAssertLessThan(RhythmLayout.baseDepth(d("a", .working, progress: 0.9), now: now),
                          RhythmLayout.baseDepth(d("b", .working, progress: 0.1), now: now))
        XCTAssertGreaterThan(RhythmLayout.baseDepth(d("a", .idle), now: now), 0.9)
        XCTAssertLessThan(RhythmLayout.baseDepth(d("a", .done), now: now), 0)
    }

    func testNotesKeepAGapAndStayOnTheHighway() {
        let droids = (0..<30).map { d("\($0)", .working, progress: 0.5) } + [d("w", .waiting)]
        let notes = RhythmLayout.notes(droids, now: now).filter { $0.status != .waiting }
        let depths = notes.map(\.depth)
        for (a, b) in zip(depths, depths.dropFirst()) { XCTAssertGreaterThan(b - a, 0.02) }
        XCTAssertLessThanOrEqual(depths.max() ?? 0, 1.0001)
        XCTAssertGreaterThan(depths.min() ?? 0, 0)
    }

    func testDoneNotesPassTheLineNewestNearest() {
        let notes = RhythmLayout.notes([d("old", .done, ago: 5000), d("new", .done, ago: 30)], now: now)
        XCTAssertEqual(notes.map(\.id), ["new", "old"])
        XCTAssertTrue(notes.allSatisfy { $0.depth < 0 })
        XCTAssertTrue(notes[0].perfect)
        XCTAssertFalse(notes[1].perfect)
    }

    func testComboStopsAtLatestError() {
        let droids = [d("1", .done, ago: 10), d("2", .done, ago: 20), d("3", .error, ago: 30), d("4", .done, ago: 40)]
        XCTAssertEqual(RhythmLayout.combo(droids), 2)
        XCTAssertEqual(RhythmLayout.combo([d("1", .error, ago: 1), d("2", .done, ago: 2)]), 0)
    }

    func testScore() {
        XCTAssertEqual(RhythmLayout.score([d("1", .done), d("2", .working, progress: 0.5)]), 1250)
        XCTAssertEqual(RhythmLayout.scoreText(1250), "0001250")
    }

    func testHighwayGeometry() {
        let h = RhythmLayout.Highway(topY: 0, hitY: 100, bottomY: 120, centerX: 50, hitWidth: 100, topWidth: 40, lanes: 4, perspective: 2)
        XCTAssertEqual(h.y(0), 100)
        XCTAssertEqual(h.y(1), 0, accuracy: 1e-9)
        XCTAssertEqual(h.width(1), 40, accuracy: 1e-9)
        XCTAssertEqual(h.edgeX(0, depth: 0), 0)
        XCTAssertEqual(h.edgeX(4, depth: 0), 100)
        XCTAssertEqual(h.laneCenterX(0, depth: 0), 12.5)
        XCTAssertGreaterThan(h.y(-0.5), 100)
        // Perspective puts the middle of the depth range above the screen middle.
        XCTAssertLessThan(h.y(0.5), 50)
    }

    func testBeatsScrollAndHoldUnderReduceMotion() {
        let a = RhythmLayout.beats(time: 0.5, reduceMotion: false)
        let b = RhythmLayout.beats(time: 1.5, reduceMotion: false)
        XCTAssertEqual(a.count, RhythmLayout.beatsOnHighway)
        XCTAssertNotEqual(a, b)
        XCTAssertTrue(a.allSatisfy { $0 >= 0 && $0 < 1 })
        XCTAssertEqual(RhythmLayout.beats(time: 0.5, reduceMotion: true), RhythmLayout.beats(time: 3.1, reduceMotion: true))
    }

    func testWaitingCapacity() {
        XCTAssertEqual(RhythmLayout.waitingCapacity(laneWidth: 50, pitch: 12), 4)
        XCTAssertEqual(RhythmLayout.waitingCapacity(laneWidth: 5, pitch: 12), 1)
    }
}
