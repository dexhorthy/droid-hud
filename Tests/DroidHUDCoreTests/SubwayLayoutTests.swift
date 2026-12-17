import XCTest
@testable import DroidHUDCore

final class SubwayLayoutTests: XCTestCase {
    private let size = CGSize(width: 420, height: 400)
    private let metrics = SubwayMetrics(axis: .horizontal, alongStart: 100, alongEnd: 20, crossStart: 40, crossEnd: 40)

    func testStationsRunInOrderInsideTheTrack() {
        let map = SubwayLayout.map(trains: [], size: size, metrics: metrics)
        let along = map.stations.map(\.along)
        XCTAssertEqual(map.stations.map(\.stage), SubwayStage.allCases)
        XCTAssertEqual(along, along.sorted())
        XCTAssertGreaterThanOrEqual(along.first!, 100)
        XCTAssertLessThanOrEqual(along.last!, 400)
    }

    func testOneLinePerWorkstreamUnassignedLast() {
        let trains = [SubwayTrainInput(id: "1", line: nil, stage: .working),
                      SubwayTrainInput(id: "2", line: "web", stage: .queued),
                      SubwayTrainInput(id: "3", line: "billing", stage: .done)]
        let map = SubwayLayout.map(trains: trains, size: size, metrics: metrics)
        XCTAssertEqual(map.lines.map(\.name), ["billing", "web", SubwayLayout.unassignedName])
        XCTAssertEqual(map.lines.map(\.bullet), ["A", "B", "C"])
        XCTAssertEqual(map.trains.count, 3)
    }

    func testTooManyLinesMergeIntoOther() {
        let trains = (0..<30).map { SubwayTrainInput(id: "\($0)", line: "ws\($0 % 15)", stage: .working) }
        let small = SubwayMetrics(axis: .horizontal, crossStart: 0, crossEnd: 0, minLineSpacing: 40)
        let map = SubwayLayout.map(trains: trains, size: CGSize(width: 400, height: 120), metrics: small)
        XCTAssertEqual(map.lines.count, 4)
        XCTAssertEqual(map.lines.last?.key, SubwayLayout.otherLineKey)
        XCTAssertEqual(map.lines.last?.mergedLines, 12)
        let shown = map.trains.count + map.overflow.reduce(0) { $0 + $1.count }
        XCTAssertEqual(shown, 30, "every train is drawn or counted in a +N marker")
    }

    func testCrowdedPlatformOverflows() {
        let trains = (0..<60).map { SubwayTrainInput(id: "\($0)", line: "a", stage: .review) }
        let map = SubwayLayout.map(trains: trains, size: size, metrics: metrics)
        XCTAssertEqual(map.trains.count + map.overflow.reduce(0) { $0 + $1.count }, 60)
        XCTAssertFalse(map.overflow.isEmpty)
        // Priority order: the first trains stay visible.
        XCTAssertTrue(map.trains.contains { $0.id == "0" })
    }

    func testPackKeepsPitchAndBounds() {
        let out = SubwayLayout.pack(desired: [10, 10, 11, 50], pitch: 8, lower: 0, upper: 100)
        for (a, b) in zip(out, out.dropFirst()) { XCTAssertGreaterThanOrEqual(b - a, 8 - 1e-6) }
        XCTAssertTrue(out.allSatisfy { $0 >= 0 && $0 <= 100 })
        XCTAssertEqual(SubwayLayout.pack(desired: [], pitch: 8, lower: 0, upper: 10), [])
    }

    func testWorkingTrainsAdvanceWithProgress() {
        let a = SubwayTrainInput(id: "a", line: "x", stage: .working, progress: 0)
        let b = SubwayTrainInput(id: "b", line: "x", stage: .working, progress: 1)
        let map = SubwayLayout.map(trains: [a, b], size: size, metrics: metrics)
        let pa = map.trains.first { $0.id == "a" }!.along, pb = map.trains.first { $0.id == "b" }!.along
        XCTAssertLessThan(pa, pb)
        XCTAssertLessThan(pb, map.station(.review))
    }

    func testHitTest() {
        let map = SubwayLayout.map(trains: [SubwayTrainInput(id: "t", line: "x", stage: .done)], size: size,
                                   metrics: metrics)
        let t = map.trains[0]
        XCTAssertEqual(map.hitTest(t.center), "t")
        XCTAssertNil(map.hitTest(CGPoint(x: t.center.x, y: t.center.y + 50)))
    }

    func testVerticalAxisSwapsCoordinates() {
        let m = SubwayMetrics(axis: .vertical, alongStart: 40, alongEnd: 40, crossStart: 60, crossEnd: 10)
        let map = SubwayLayout.map(trains: [SubwayTrainInput(id: "t", line: "x", stage: .queued)],
                                   size: CGSize(width: 220, height: 700), metrics: m)
        XCTAssertEqual(map.lines[0].start.x, map.lines[0].end.x)
        XCTAssertLessThan(map.lines[0].start.y, map.lines[0].end.y)
    }

    func testHelpers() {
        XCTAssertEqual(SubwayLayout.bullet(0), "A")
        XCTAssertEqual(SubwayLayout.bullet(25), "Z")
        XCTAssertEqual(SubwayLayout.bullet(26), "27")
        let now = Date(timeIntervalSince1970: 100_000)
        XCTAssertEqual(SubwayLayout.cars(startedAt: now.addingTimeInterval(-60), now: now), 1)
        XCTAssertEqual(SubwayLayout.cars(startedAt: now.addingTimeInterval(-3600), now: now), 2)
        XCTAssertEqual(SubwayLayout.cars(startedAt: now.addingTimeInterval(-3 * 3600), now: now), 3)
        XCTAssertEqual(SubwayLayout.freshness(lastActivity: now, now: now), 1)
        XCTAssertEqual(SubwayLayout.freshness(lastActivity: now.addingTimeInterval(-7200), now: now), 0.45)
    }
}
