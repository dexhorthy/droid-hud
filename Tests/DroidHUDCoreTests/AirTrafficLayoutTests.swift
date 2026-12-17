import XCTest
@testable import DroidHUDCore

final class AirTrafficLayoutTests: XCTestCase {
    typealias L = AirTrafficLayout
    let now = Date(timeIntervalSince1970: 1_767_279_600) // 2026-01-01 15:00:00 UTC

    func flight(_ id: String, _ status: L.Status, progress: Double? = 0.5, active: Double = 30) -> L.Flight {
        L.Flight(id: id, title: "Task \(id)", status: status, startedAt: now.addingTimeInterval(-1800),
                 lastActivity: now.addingTimeInterval(-active), progress: progress)
    }

    func testCallsignUppercasesJoinsAndTruncates() {
        XCTAssertEqual(L.callsign(title: "Fix login bug", id: "a"), "FIX-LOGIN")
        XCTAssertEqual(L.callsign(title: "refactor", id: "a"), "REFACTOR")
        XCTAssertEqual(L.callsign(title: "Supercalifragilistic", id: "a"), "SUPERCALIF")
        XCTAssertEqual(L.callsign(title: "  ", id: "a").count, 5)
        XCTAssertTrue(L.callsign(title: "", id: "a").hasPrefix("N"))
        XCTAssertLessThanOrEqual(L.callsign(title: "a very long title with many words", id: "x").count, 10)
    }

    func testStableHashAndBearingAreDeterministic() {
        XCTAssertEqual(L.stableHash("droid-1"), L.stableHash("droid-1"))
        XCTAssertNotEqual(L.stableHash("droid-1"), L.stableHash("droid-2"))
        let b = L.baseBearing(id: "droid-1")
        XCTAssertGreaterThanOrEqual(b, 0); XCTAssertLessThan(b, 2 * .pi)
    }

    func testSquawkCodes() {
        XCTAssertEqual(L.squawk(id: "a", status: .error), "7700")
        XCTAssertEqual(L.squawk(id: "a", status: .waiting), "7600")
        for id in (0..<200).map({ "d\($0)" }) {
            let s = L.squawk(id: id, status: .working)
            XCTAssertEqual(s.count, 4)
            XCTAssertFalse(s.hasPrefix("7"))
            XCTAssertTrue(s.allSatisfy { "01234567".contains($0) })
        }
    }

    func testRangeDescendsWithProgressAndNeverReachesTheField() {
        XCTAssertGreaterThan(L.range(progress: 0), L.range(progress: 0.5))
        XCTAssertGreaterThan(L.range(progress: 0.5), L.range(progress: 1))
        XCTAssertGreaterThan(L.range(progress: 1), 0.1)
        XCTAssertLessThanOrEqual(L.range(progress: 0), 0.95)
        XCTAssertEqual(L.range(progress: 2), L.range(progress: 1))
        XCTAssertGreaterThan(L.flightLevel(range: 0.9), L.flightLevel(range: 0.2))
        XCTAssertEqual(L.flightLevel(range: 0), 10)
    }

    func testEstimatedProgressFallsBackToAge() {
        XCTAssertEqual(L.estimatedProgress(flight("a", .done, progress: 0.2), now: now), 1)
        XCTAssertEqual(L.estimatedProgress(flight("a", .working, progress: 1.7), now: now), 1)
        let young = L.Flight(id: "y", title: "y", status: .working, startedAt: now.addingTimeInterval(-60))
        let old = L.Flight(id: "o", title: "o", status: .working, startedAt: now.addingTimeInterval(-36000))
        XCTAssertLessThan(L.estimatedProgress(young, now: now), L.estimatedProgress(old, now: now))
        XCTAssertLessThan(L.estimatedProgress(old, now: now), 1)
        XCTAssertEqual(L.estimatedProgress(L.Flight(id: "n", title: "n", status: .idle), now: now), 0.3)
    }

    func testGroundSpeedReflectsActivity() {
        let fresh = L.groundSpeed(flight("a", .working, active: 0), now: now)
        let stale = L.groundSpeed(flight("a", .working, active: 3600), now: now)
        XCTAssertGreaterThan(fresh, stale)
        XCTAssertEqual(L.groundSpeed(flight("a", .idle), now: now), 0)
    }

    func testTracksAreOrderedByControllerPriority() {
        let flights = [flight("w", .working), flight("i", .idle), flight("d", .done),
                       flight("h", .waiting), flight("e", .error)]
        let tracks = L.tracks(flights, now: now, t: 0)
        XCTAssertEqual(tracks.map(\.status), [.error, .waiting, .working, .idle, .done])
        XCTAssertEqual(tracks.map(\.phase).first, .emergency)
        XCTAssertEqual(tracks[1].phase, .holding)
        XCTAssertEqual(tracks[3].phase, .parked)
        XCTAssertEqual(tracks[4].phase, .landed)
    }

    func testTracksStayInsideTheScopeOverTime() {
        let flights = (0..<60).map { i in
            flight("d\(i)", L.Status.allCases[i % 5], progress: Double(i % 11) / 10, active: Double(i * 40))
        }
        for t in stride(from: 0.0, through: 600, by: 37) {
            for tr in L.tracks(flights, now: now, t: t) {
                XCTAssertLessThanOrEqual(hypot(tr.position.x, tr.position.y), 1.0, "\(tr.id) at t=\(t)")
                XCTAssertTrue(tr.history.allSatisfy { hypot($0.x, $0.y) <= 1.0 })
                XCTAssertTrue(tr.position.x.isFinite && tr.position.y.isFinite)
            }
        }
    }

    func testWorkingAircraftMoveAndLeaveHistoryDots() {
        let f = flight("w", .working, progress: 0.3, active: 0)
        let a = L.track(f, now: now, t: 0), b = L.track(f, now: now, t: 10)
        XCTAssertNotEqual(a.position, b.position)
        XCTAssertEqual(a.history.count, L.historyCount)
        XCTAssertEqual(a.vertical, -1)
        XCTAssertEqual(a.range, b.range, accuracy: 1e-9)
        // History dots trail behind: the oldest is farther out than the aircraft.
        XCTAssertGreaterThan(hypot(a.history.last!.x, a.history.last!.y), a.range)
    }

    func testNearlyDoneAircraftTurnOntoFinal() {
        let f = flight("x", .working, progress: 1)
        for t in [0.0, 50, 300] {
            let tr = L.track(f, now: now, t: t)
            XCTAssertEqual(tr.phase, .final)
            XCTAssertEqual(tr.bearing, L.finalBearing, accuracy: 0.01)
            XCTAssertEqual(tr.heading, 3 * .pi / 2, accuracy: 0.01)
            XCTAssertGreaterThan(tr.position.x, 0) // east of the field
        }
    }

    func testHoldingPatternStaysNearItsFix() {
        let f = flight("h", .waiting, progress: 0.4)
        let fix = L.point(bearing: L.baseBearing(id: "h"), range: L.range(progress: 0.4))
        for t in stride(from: 0.0, through: 80, by: 5) {
            let p = L.track(f, now: now, t: t).position
            XCTAssertLessThanOrEqual(hypot(p.x - fix.x, p.y - fix.y), 0.05)
        }
    }

    func testIdleAircraftAreStill() {
        let f = flight("i", .idle)
        XCTAssertEqual(L.track(f, now: now, t: 0).position, L.track(f, now: now, t: 99).position)
        XCTAssertTrue(L.track(f, now: now, t: 0).history.isEmpty)
    }

    func testLandedAircraftRollOutThenParkOnTheApron() {
        let rolling = L.track(flight("d", .done, active: 0), now: now, t: 0)
        XCTAssertEqual(rolling.position.x, L.runwayHalfLength, accuracy: 1e-9)
        XCTAssertEqual(rolling.position.y, 0)
        let flights = (0..<12).map { flight("d\($0)", .done, active: 600 + Double($0)) }
        let tracks = L.tracks(flights, now: now, t: 0)
        XCTAssertEqual(tracks.filter(\.onScope).count, L.apronCapacity)
        XCTAssertTrue(tracks.allSatisfy { $0.position.y > 0 })
    }

    func testDataBlocks() {
        let tracks = L.tracks([flight("e", .error), flight("h", .waiting), flight("w", .working, active: 0),
                               flight("d", .done)], now: now, t: 0)
        XCTAssertEqual(L.dataBlock(tracks[0])[1].suffix(4), "7700")
        XCTAssertTrue(L.dataBlock(tracks[1])[1].hasSuffix("HOLD"))
        XCTAssertTrue(L.dataBlock(tracks[2])[1].contains("↓"))
        XCTAssertEqual(L.dataBlock(tracks[3]), ["TASK-D", "LDG"])
    }

    func testAtisAndClock() {
        let tracks = L.tracks([flight("e", .error), flight("h", .waiting), flight("w", .working),
                               flight("d", .done)], now: now, t: 0)
        XCTAssertEqual(L.atis(tracks, now: now), "INFO P · 3 ACFT · 1 HOLD · 1 EMERG · 1 ARR")
        XCTAssertEqual(L.atis([], now: now), "INFO P · 0 ACFT · 0 ARR")
        XCTAssertEqual(L.zulu(now), "1500Z")
        XCTAssertEqual(L.degrees(0), "360")
        XCTAssertEqual(L.degrees(.pi / 2), "090")
    }

    func testLerpAngleTakesTheShortArc() {
        XCTAssertEqual(L.lerpAngle(0.1, 2 * .pi - 0.1, 0.5), 0, accuracy: 1e-9)
        XCTAssertEqual(L.lerpAngle(1, 2, 1), 2, accuracy: 1e-9)
    }

    func testCollidingTagsAreHiddenByPriority() {
        let bounds = CGRect(x: 0, y: 0, width: 300, height: 300)
        let size = CGSize(width: 60, height: 20)
        // Many anchors on one spot: the first ones find clear slots, later ones hide, and no two shown tags overlap.
        let anchors = Array(repeating: CGPoint(x: 150, y: 150), count: 14)
        let rects = L.placeTagsHidingCollisions(anchors: anchors, sizes: Array(repeating: size, count: 14), bounds: bounds)
        XCTAssertNotNil(rects[0])
        XCTAssertTrue(rects.contains { $0 == nil })
        let shown = rects.compactMap { $0 }
        for i in shown.indices { for j in shown.indices where j > i { XCTAssertFalse(shown[i].intersects(shown[j])) } }
        let runway = CGRect(x: 140, y: 120, width: 80, height: 60)
        let r2 = L.placeTagsHidingCollisions(anchors: [CGPoint(x: 150, y: 150)], sizes: [size], bounds: bounds, obstacles: [runway])
        if let r = r2[0] { XCTAssertFalse(r.intersects(runway)) }
    }

    func testTagPlacementAvoidsOverlapAndBounds() {
        let bounds = CGRect(x: 0, y: 0, width: 300, height: 300)
        let size = CGSize(width: 50, height: 20)
        let anchors = [CGPoint(x: 150, y: 150), CGPoint(x: 152, y: 150), CGPoint(x: 290, y: 10)]
        let rects = L.placeTags(anchors: anchors, sizes: Array(repeating: size, count: 3), bounds: bounds)
        XCTAssertFalse(rects[0].intersects(rects[1]))
        XCTAssertTrue(bounds.contains(rects[2]))
        XCTAssertEqual(rects[0].minX, 156) // first choice is north-east
    }

    func testHitTestPicksNearestWithinRadius() {
        let pts = [CGPoint(x: 0, y: 0), CGPoint(x: 10, y: 0)]
        XCTAssertEqual(L.hitTest(pts, at: CGPoint(x: 7, y: 0), radius: 8), 1)
        XCTAssertEqual(L.hitTest(pts, at: CGPoint(x: 2, y: 1), radius: 8), 0)
        XCTAssertNil(L.hitTest(pts, at: CGPoint(x: 50, y: 50), radius: 8))
        XCTAssertNil(L.hitTest([], at: .zero, radius: 8))
    }

    func testProfileRidesTheGlideSlopeAndStacksHolds() {
        let flights = [flight("a", .working, progress: 0.1), flight("b", .working, progress: 0.9),
                       flight("h1", .waiting), flight("h2", .waiting), flight("d", .done)]
        let tracks = L.tracks(flights, now: now, t: 0)
        let prof = Dictionary(uniqueKeysWithValues: L.profile(tracks).map { ($0.id, $0) })
        XCTAssertLessThan(prof["a"]!.x, prof["b"]!.x)
        XCTAssertEqual(prof["a"]!.y, 1 - prof["a"]!.x, accuracy: 1e-9)
        XCTAssertEqual(prof["h1"]!.x, prof["h2"]!.x)
        XCTAssertNotEqual(prof["h1"]!.y, prof["h2"]!.y)
        XCTAssertGreaterThan(prof["d"]!.x, 1)
        XCTAssertEqual(prof["d"]!.y, 0)
    }
}
