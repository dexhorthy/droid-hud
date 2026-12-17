import XCTest
@testable import DroidHUDCore

final class FPSLayoutTests: XCTestCase {
    typealias L = FPSLayout
    let now = ModeDroid.demoNow
    var utc: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }

    func d(_ id: String, _ s: ModeStatus, last: Double = -60, tokens: Int? = nil, ws: String? = nil) -> ModeDroid {
        ModeDroid(id: id, title: "T\(id)", status: s, workstream: ws, startedAt: now.addingTimeInterval(last - 600),
                  lastActivity: now.addingTimeInterval(last), tokens: tokens)
    }

    func testTargetIsLongestWaitingThenError() {
        XCTAssertEqual(L.target([d("a", .waiting, last: -60), d("b", .waiting, last: -900), d("c", .error, last: -5000)])?.id, "b")
        XCTAssertEqual(L.target([d("a", .working), d("c", .error, last: -50), d("e", .error, last: -500)])?.id, "e")
        XCTAssertNil(L.target([d("a", .working), d("b", .done)]))
        XCTAssertNil(L.target([]))
    }

    func testObjective() {
        XCTAssertEqual(L.objective([d("a", .waiting), d("b", .waiting), d("c", .error)]), "Objective: answer 2 droids")
        XCTAssertEqual(L.objective([d("c", .error)]), "Objective: recover 1 droid")
        XCTAssertEqual(L.objective([d("a", .working)]), "Objective: hold position · 1 running")
        XCTAssertEqual(L.objective([]), "Objective: none · all clear")
    }

    func testShieldDrainsWithErrors() {
        XCTAssertEqual(L.shield([]), 1)
        XCTAssertEqual(L.shield([d("a", .working), d("b", .done)]), 1)
        XCTAssertEqual(L.shield([d("a", .working), d("b", .error), d("c", .done)]), 0.5)
        XCTAssertEqual(L.shieldLit(1), 12)
        XCTAssertEqual(L.shieldLit(0.99), 11, "any damage shows")
        XCTAssertEqual(L.shieldLit(0.5), 6)
        XCTAssertEqual(L.shieldLit(0), 0)
    }

    func testAmmoCountsTodayOnly() {
        let ds = [d("a", .working, last: -60, tokens: 1_000_000), d("b", .done, last: -86_400 * 2, tokens: 4_000_000), d("c", .idle, tokens: nil)]
        let a = L.ammo(ds, now: now, calendar: utc, budget: 5_000_000)
        XCTAssertEqual(a.used, 1_000_000); XCTAssertEqual(a.left, 4_000_000); XCTAssertEqual(a.fraction, 0.8, accuracy: 1e-9)
        XCTAssertEqual(L.ammo([d("x", .working, tokens: 9_000_000)], now: now, calendar: utc, budget: 5_000_000).left, 0)
        XCTAssertEqual(L.tokens(640), "640"); XCTAssertEqual(L.tokens(12_400), "12K")
        XCTAssertEqual(L.tokens(1_240_000), "1.2M"); XCTAssertEqual(L.tokens(12_000_000), "12M")
    }

    func testBlipsSkipDoneAndStayInDisc() {
        let ds = ModeDroid.demo(count: 60)
        let bl = L.blips(ds, now: now)
        XCTAssertEqual(bl.count, ds.filter { $0.status != .done }.count)
        for b in bl { XCTAssertLessThanOrEqual(Double(hypot(b.position.x, b.position.y)), 0.951) }
        XCTAssertLessThan(L.trackerRange(d("a", .working, last: -10), now: now), L.trackerRange(d("a", .working, last: -1800), now: now))
    }

    func testPulseAndBrightness() {
        for t in stride(from: -5.0, to: 5, by: 0.37) {
            let p = L.pulse(t: t); XCTAssertGreaterThanOrEqual(p, 0); XCTAssertLessThan(p, 1)
            XCTAssertTrue([1, 0.7, 0.45].contains(L.blipBrightness(range: 0.5, t: t)))
        }
        XCTAssertEqual(L.blipBrightness(range: 0.5, t: L.pulsePeriod * 0.55), 1, "just after the pulse passes")
        XCTAssertGreaterThanOrEqual(L.pulsePeriod, 2.8, "no loop faster than the working arc")
        XCTAssertEqual(L.pulse(t: 1.4, period: 2.8), 0.5, accuracy: 1e-9)
    }

    func testWaypointsTargetCentredOthersClearOfReticle() {
        let ds = ModeDroid.demo(count: 60)
        let wps = L.waypoints(ds, now: now)
        XCTAssertEqual(wps.first?.isTarget, true)
        XCTAssertEqual(wps.first?.id, L.target(ds)?.id)
        XCTAssertEqual(wps.first?.x, 0.5); XCTAssertEqual(wps.first?.y, 0.5)
        XCTAssertLessThanOrEqual(wps.count, 6)
        for w in wps.dropFirst() {
            XCTAssertFalse(abs(w.x - 0.5) < L.reticleZone.dx && abs(w.y - 0.5) < L.reticleZone.dy)
            XCTAssertTrue(L.waypointBounds.contains(CGPoint(x: w.x, y: w.y)))
        }
        // Waypoints never overlap each other or an avoided area, even when every droid has the same wait.
        let same = (0..<8).map { d("w\($0)", .waiting, last: -30) }
        let tracker = CGRect(x: 0, y: 0.6, width: 0.35, height: 0.4)
        let spread = L.waypoints(same, now: now, limit: 8, avoid: [tracker])
        XCTAssertGreaterThan(spread.count, 3)
        for (i, p) in spread.enumerated() {
            for q in spread.dropFirst(i + 1) {
                XCTAssertFalse(abs(p.x - q.x) < L.waypointSize.w && abs(p.y - q.y) < L.waypointSize.h, "\(p.id) overlaps \(q.id)")
            }
            if !p.isTarget {
                XCTAssertFalse(tracker.intersects(CGRect(x: p.x - L.waypointSize.w / 2, y: p.y - L.waypointSize.h / 2,
                                                         width: L.waypointSize.w, height: L.waypointSize.h)))
            }
        }
        XCTAssertTrue(L.waypoints([d("a", .working)], now: now).isEmpty)
        XCTAssertEqual(L.minutes(d("a", .waiting, last: -18 * 60 - 5), now: now), 18)
    }

    func testKillFeedNewestFirst() {
        let feed = L.killFeed([d("a", .done, last: -600), d("b", .error, last: -60), d("c", .working), d("e", .done, last: -30)], now: now)
        XCTAssertEqual(feed.map(\.id), ["e", "b", "a"])
        XCTAssertEqual(feed[0].mark, "✓"); XCTAssertEqual(feed[0].text, "Te finished")
        XCTAssertEqual(feed[1].mark, "✕"); XCTAssertEqual(feed[1].text, "Tb went down")
        XCTAssertEqual(feed[2].minutesAgo, 10)
    }

    func testKillFeedFillsWithIdleHoweverOld() {
        let feed = L.killFeed([d("i1", .idle, last: -86_400 * 3), d("a", .done, last: -600), d("i2", .idle, last: -7200), d("w", .working)], now: now, limit: 3)
        XCTAssertEqual(feed.map(\.id), ["a", "i2", "i1"], "done and error first, then idle newest first")
        XCTAssertEqual(feed[1].text, "Ti2 finished"); XCTAssertEqual(feed[1].status, .done)
        XCTAssertEqual(feed[1].age, "2h"); XCTAssertEqual(feed[2].age, "3d")
        XCTAssertEqual(L.killFeed([d("i1", .idle), d("a", .done)], now: now, limit: 1).map(\.id), ["a"])
        XCTAssertEqual(L.age(minutes: 18), "18m"); XCTAssertEqual(L.age(minutes: 47 * 60), "47h"); XCTAssertEqual(L.age(minutes: 48 * 60), "2d")
    }

    func testTrackingIsLongestRunningWorker() {
        XCTAssertEqual(L.tracking([d("a", .working, last: -60), d("b", .working, last: -4000), d("c", .idle, last: -9000)])?.id, "b")
        XCTAssertNil(L.tracking([d("c", .idle), d("e", .done)]))
    }
}
