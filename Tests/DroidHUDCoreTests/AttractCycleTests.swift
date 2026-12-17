import XCTest
@testable import DroidHUDCore

final class AttractCycleTests: XCTestCase {
    let t0 = Date(timeIntervalSince1970: 1_800_000_000)
    let all = Set(HUDSizeClass.allCases)
    var modes: [(id: String, sizes: Set<HUDSizeClass>)] {
        [("cards", [.column, .regular, .large]), ("dots", all), ("list", [.column, .compact, .regular, .large]),
         ("strip", all), ("zen", all)]
    }

    private func at(_ s: TimeInterval) -> Date { t0.addingTimeInterval(s) }

    func testPoolFiltersBySizeAndFavourites() {
        XCTAssertEqual(AttractCycle.pool(modes: modes, favorites: [], sizeClass: .regular),
                       ["cards", "dots", "list", "strip", "zen"])
        XCTAssertEqual(AttractCycle.pool(modes: modes, favorites: [], sizeClass: .strip), ["dots", "strip", "zen"],
                       "views without a strip layout are skipped in a strip window")
        XCTAssertEqual(AttractCycle.pool(modes: modes, favorites: [], sizeClass: .compact),
                       ["cards", "dots", "list", "strip", "zen"], "non-strip windows use the nearest size")
        XCTAssertEqual(AttractCycle.pool(modes: modes, favorites: ["zen", "cards"], sizeClass: .regular), ["cards", "zen"],
                       "favourites keep registry order")
        XCTAssertEqual(AttractCycle.pool(modes: modes, favorites: ["cards"], sizeClass: .strip), ["dots", "strip", "zen"],
                       "no favourite fits, so fall back to every view that does")
        XCTAssertEqual(AttractCycle.pool(modes: modes, favorites: ["gone"], sizeClass: .large).count, 5)
    }

    func testNextWraps() {
        XCTAssertEqual(AttractCycle.next(after: "a", in: ["a", "b", "c"]), "b")
        XCTAssertEqual(AttractCycle.next(after: "c", in: ["a", "b", "c"]), "a")
        XCTAssertEqual(AttractCycle.next(after: "x", in: ["a", "b"]), "a")
        XCTAssertEqual(AttractCycle.next(after: nil, in: ["a"]), "a")
        XCTAssertNil(AttractCycle.next(after: "a", in: []))
    }

    func testCyclesInOrderOnTheInterval() {
        var c = AttractCycle(now: t0)
        let pool = ["cards", "dots", "zen"]
        var current = "cards", seen: [String] = []
        for s in stride(from: 1.0, through: 61, by: 1) {
            if case .show(let id) = c.tick(at: at(s), current: current, pool: pool, waitingNow: [], interval: 20) {
                seen.append(id); current = id
                XCTAssertEqual(s.truncatingRemainder(dividingBy: 20), 0, "switches land on the interval")
            }
        }
        XCTAssertEqual(seen, ["dots", "zen", "cards"])
    }

    func testSingleViewPoolNeverSwitches() {
        var c = AttractCycle(now: t0)
        XCTAssertEqual(c.tick(at: at(100), current: "zen", pool: ["zen"], waitingNow: [], interval: 20), .stay)
        XCTAssertEqual(c.tick(at: at(100), current: "zen", pool: [], waitingNow: [], interval: 20), .stay)
    }

    func testInteractionPausesThenResumesAfterAFullInterval() {
        var c = AttractCycle(now: t0)
        let pool = ["a", "b"]
        c.interact(at: at(18))
        XCTAssertTrue(c.isPaused(at: at(19)))
        XCTAssertEqual(c.tick(at: at(25), current: "a", pool: pool, waitingNow: [], interval: 20), .stay)
        let resume = 18 + AttractCycle.resumeAfter
        XCTAssertFalse(c.isPaused(at: at(resume)))
        XCTAssertEqual(c.tick(at: at(resume + 1), current: "a", pool: pool, waitingNow: [], interval: 20), .stay,
                       "the view gets a full interval after the pause lifts")
        XCTAssertEqual(c.tick(at: at(resume + 20), current: "a", pool: pool, waitingNow: [], interval: 20), .show("b"))
    }

    func testHoverHoldsUntilThePointerLeaves() {
        var c = AttractCycle(now: t0)
        c.hover(true, at: at(5))
        XCTAssertEqual(c.tick(at: at(500), current: "a", pool: ["a", "b"], waitingNow: [], interval: 20), .stay)
        c.hover(false, at: at(600))
        XCTAssertTrue(c.isPaused(at: at(610)))
        XCTAssertFalse(c.isPaused(at: at(600 + AttractCycle.resumeAfter)))
        XCTAssertEqual(c.tick(at: at(600 + AttractCycle.resumeAfter + 20), current: "a", pool: ["a", "b"],
                              waitingNow: [], interval: 20), .show("b"))
    }

    func testNewlyWaitingDroidJumpsToAnAttentionViewAndHolds() {
        var c = AttractCycle(now: t0, waiting: ["old"])
        let pool = ["dots", "list", "zen"]
        XCTAssertEqual(c.tick(at: at(1), current: "zen", pool: pool, waitingNow: ["old"], interval: 20), .stay,
                       "droids already waiting at start don't trigger")
        XCTAssertEqual(c.tick(at: at(2), current: "zen", pool: pool, waitingNow: ["old", "new"], interval: 20),
                       .attention("list"))
        XCTAssertEqual(c.tick(at: at(21), current: "list", pool: pool, waitingNow: ["old", "new"], interval: 20), .stay,
                       "the attention view stays up a full interval")
        XCTAssertEqual(c.tick(at: at(22), current: "list", pool: pool, waitingNow: ["old", "new"], interval: 20), .show("zen"))
    }

    func testAttentionCoolsDownSoABusyFleetStillCycles() {
        var c = AttractCycle(now: t0)
        let pool = ["list", "zen"]
        XCTAssertEqual(c.tick(at: at(1), current: "zen", pool: pool, waitingNow: ["a"], interval: 10), .attention("list"))
        XCTAssertEqual(c.tick(at: at(11), current: "list", pool: pool, waitingNow: ["a"], interval: 10), .show("zen"))
        XCTAssertEqual(c.tick(at: at(15), current: "zen", pool: pool, waitingNow: ["a", "b"], interval: 10), .stay,
                       "a second droid inside the cooldown doesn't jump")
        XCTAssertEqual(c.tick(at: at(21), current: "zen", pool: pool, waitingNow: ["a", "b"], interval: 10), .show("list"))
        XCTAssertEqual(c.tick(at: at(1 + AttractCycle.attentionCooldown), current: "list", pool: pool,
                              waitingNow: ["a", "b", "c"], interval: 10), .attention(nil))
    }

    func testAttentionPrefersCardsAndHoldsWhenNoAttentionView() {
        var c = AttractCycle(now: t0)
        XCTAssertEqual(c.tick(at: at(1), current: "zen", pool: ["cards", "list", "zen"], waitingNow: ["x"], interval: 20),
                       .attention("cards"))
        var d = AttractCycle(now: t0)
        XCTAssertEqual(d.tick(at: at(1), current: "zen", pool: ["dots", "zen"], waitingNow: ["x"], interval: 20),
                       .attention(nil), "no attention view in the cycle: hold the current one")
        var e = AttractCycle(now: t0)
        XCTAssertEqual(e.tick(at: at(1), current: "cards", pool: ["cards", "zen"], waitingNow: ["x"], interval: 20),
                       .attention(nil), "already on the attention view")
    }

    func testAnsweredThenWaitingAgainCountsAsNew() {
        var c = AttractCycle(now: t0)
        _ = c.tick(at: at(1), current: "zen", pool: ["zen"], waitingNow: ["x"], interval: 20)
        _ = c.tick(at: at(2), current: "zen", pool: ["zen"], waitingNow: [], interval: 20)
        XCTAssertEqual(c.tick(at: at(2 + AttractCycle.attentionCooldown), current: "zen", pool: ["zen"],
                              waitingNow: ["x"], interval: 20), .attention(nil))
    }

    func testSettingsArgsAndDecoding() throws {
        XCTAssertNil(AttractSettings.fromArguments(["--demo"]))
        XCTAssertEqual(AttractSettings.fromArguments(["--cycle"]), AttractSettings(enabled: true, interval: 20))
        XCTAssertEqual(AttractSettings.fromArguments(["--cycle", "8", "--demo"])?.interval, 8)
        XCTAssertEqual(AttractSettings.fromArguments(["--cycle", "--demo"])?.interval, 20)
        XCTAssertEqual(AttractSettings.fromArguments(["--cycle", "5", "--cycle-modes", "zen, dots,"])?.modeIds, ["zen", "dots"])
        XCTAssertEqual(AttractSettings(interval: 0.5).effectiveInterval, AttractSettings.minimumInterval)
        let old = try JSONDecoder().decode(AttractSettings.self, from: Data(#"{"enabled":true}"#.utf8))
        XCTAssertEqual(old, AttractSettings(enabled: true))
    }
}
