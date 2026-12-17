import XCTest
import Foundation
@testable import DroidHUDCore

final class InitiativeLayoutTests: XCTestCase {
    typealias L = InitiativeLayout
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    func ago(_ minutes: Double) -> Date { now.addingTimeInterval(-minutes * 60) }

    func testEmptyEncounter() {
        let e = L.encounter([], now: now)
        XCTAssertTrue(e.order.isEmpty)
        XCTAssertNil(e.currentTurn)
        XCTAssertNil(e.current)
        XCTAssertNil(e.onDeck)
        XCTAssertEqual(e.round, 1)
        XCTAssertEqual(e.readied, 0)
    }

    func testSingleCombatantHasTurnButNoOnDeck() {
        let e = L.encounter([.init(id: "a", status: .working, startedAt: ago(5), lastActivity: ago(1))], now: now)
        XCTAssertEqual(e.currentTurn, 0)
        XCTAssertEqual(e.current?.id, "a")
        XCTAssertNil(e.onDeck)
    }

    func testUrgencyOrdersStatuses() {
        let entries: [L.Entry] = [
            .init(id: "done", status: .done, startedAt: ago(90), lastActivity: ago(10)),
            .init(id: "idle", status: .idle, startedAt: ago(60), lastActivity: ago(59)),
            .init(id: "work", status: .working, startedAt: ago(40), lastActivity: ago(60)),
            .init(id: "err", status: .error, startedAt: ago(30), lastActivity: ago(0)),
            .init(id: "wait", status: .waiting, startedAt: ago(20), lastActivity: ago(0)),
        ]
        let ids = L.encounter(entries.shuffled(), now: now).order.map(\.id)
        XCTAssertEqual(ids, ["wait", "err", "work", "idle", "done"])
    }

    func testLongerWaitGoesFirstAndRangesDoNotOverlap() {
        let fresh = L.initiative(.init(id: "a", status: .waiting, lastActivity: ago(0)), now: now)
        let stale = L.initiative(.init(id: "b", status: .waiting, lastActivity: ago(30)), now: now)
        XCTAssertGreaterThan(stale, fresh)
        XCTAssertEqual(stale, 30)
        // The freshest waiting droid still beats the stalest error and working droid.
        let errMax = L.initiative(.init(id: "c", status: .error, lastActivity: ago(999)), now: now)
        let workMax = L.initiative(.init(id: "d", status: .working, lastActivity: ago(999)), now: now)
        XCTAssertGreaterThan(fresh, errMax)
        XCTAssertGreaterThan(errMax, workMax)
        for s in L.Status.allCases {
            for m in [0.0, 1, 10, 100, 10_000] {
                let v = L.initiative(.init(id: "x", status: s, lastActivity: ago(m)), now: now)
                XCTAssert((1...30).contains(v))
            }
        }
    }

    func testOrderIsDeterministicForTies() {
        let entries = (0..<60).map { L.Entry(id: "droid-\($0)", status: .working, startedAt: ago(10), lastActivity: ago(1)) }
        let a = L.encounter(entries, now: now).order.map(\.id)
        let b = L.encounter(entries.reversed(), now: now).order.map(\.id)
        XCTAssertEqual(a, b)
        XCTAssertEqual(Set(a).count, 60)
        XCTAssertEqual(L.dex("droid-7"), L.dex("droid-7"))
        XCTAssert((0...4).contains(L.dex("anything")))
    }

    func testHitPoints() {
        let err = L.combatant(.init(id: "e", status: .error, startedAt: ago(10)), now: now)
        XCTAssertEqual(err.hp, 0)
        XCTAssertEqual(err.band, .down)
        let done = L.combatant(.init(id: "d", status: .done, startedAt: ago(10), lastActivity: ago(500)), now: now)
        XCTAssertEqual(done.hp, done.maxHP)
        let fresh = L.combatant(.init(id: "w", status: .working, startedAt: ago(10), lastActivity: ago(1)), now: now)
        XCTAssertEqual(fresh.hpFraction, 1, accuracy: 0.001)
        let stale = L.combatant(.init(id: "w", status: .working, startedAt: ago(10), lastActivity: ago(60)), now: now)
        XCTAssertEqual(stale.hpFraction, 0.25, accuracy: 0.05)
        let waitLong = L.combatant(.init(id: "q", status: .waiting, startedAt: ago(10), lastActivity: ago(45)), now: now)
        XCTAssertGreaterThanOrEqual(waitLong.hp, 1, "only errors are at 0 HP")
        XCTAssertEqual(waitLong.band, .critical)
    }

    func testLevelAndMaxHP() {
        XCTAssertEqual(L.level(startedAt: nil, now: now), 1)
        XCTAssertEqual(L.level(startedAt: ago(0), now: now), 1)
        XCTAssertEqual(L.level(startedAt: ago(15), now: now), 2)
        XCTAssertEqual(L.level(startedAt: ago(45), now: now), 3)
        XCTAssertEqual(L.level(startedAt: ago(10_000_000), now: now), 20)
        XCTAssertEqual(L.maxHitPoints(level: 1, tokens: nil), 16)
        XCTAssertEqual(L.maxHitPoints(level: 2, tokens: 50_000), 24)
        XCTAssertEqual(L.maxHitPoints(level: 1, tokens: 99_000_000), 36)
    }

    func testConditions() {
        func conds(_ e: L.Entry) -> [L.Condition] { L.combatant(e, now: now).conditions }
        XCTAssertEqual(conds(.init(id: "a", status: .waiting, startedAt: ago(5), lastActivity: ago(1))), [.readied])
        XCTAssertEqual(conds(.init(id: "a", status: .error, startedAt: ago(5))), [.downed])
        XCTAssertEqual(conds(.init(id: "a", status: .working, startedAt: ago(5), lastActivity: ago(1), progress: 0.9)),
                       [.concentrating, .inspired])
        XCTAssertEqual(conds(.init(id: "a", status: .working, startedAt: ago(30), lastActivity: ago(25))),
                       [.slowed, .bloodied])
        XCTAssertEqual(conds(.init(id: "a", status: .idle, startedAt: ago(300), lastActivity: ago(200))),
                       [.resting, .bloodied, .exhausted])
        XCTAssertEqual(conds(.init(id: "a", status: .done, startedAt: ago(600))), [.victorious])
        XCTAssertEqual(L.exhaustion(startedAt: ago(130), status: .working, now: now), 1)
        XCTAssertEqual(L.exhaustion(startedAt: ago(250), status: .working, now: now), 2)
        XCTAssertEqual(L.exhaustion(startedAt: ago(600), status: .working, now: now), 3)
        XCTAssertEqual(L.exhaustion(startedAt: ago(600), status: .done, now: now), 0)
    }

    func testRounds() {
        XCTAssertEqual(L.round(since: nil, now: now), 1)
        XCTAssertEqual(L.round(since: now.addingTimeInterval(-5.9), now: now), 1)
        XCTAssertEqual(L.round(since: now.addingTimeInterval(-6), now: now), 2)
        XCTAssertEqual(L.round(since: ago(60), now: now), 601)
        XCTAssertEqual(L.round(since: now.addingTimeInterval(60), now: now), 1, "future start clamps")
        XCTAssertEqual(L.roundPhase(since: now.addingTimeInterval(-9), now: now), 0.5, accuracy: 0.0001)
        let e = L.encounter([.init(id: "a", status: .idle, startedAt: ago(1)), .init(id: "b", status: .idle, startedAt: ago(2))], now: now)
        XCTAssertEqual(e.round, 21)
        XCTAssertEqual(L.formatRound(1204), "1,204")
        XCTAssertEqual(L.formatRound(7), "7")
    }

    func testStripFit() {
        // Everything fits: chips stretch but never past max.
        var f = L.stripFit(count: 3, width: 1000, minChip: 100, maxChip: 180, spacing: 8, overflowWidth: 40)
        XCTAssertEqual(f, .init(visible: 3, overflow: 0, chipWidth: 180))
        // Exactly fits at min width.
        f = L.stripFit(count: 4, width: 4 * 100 + 3 * 8, minChip: 100, maxChip: 180, spacing: 8, overflowWidth: 40)
        XCTAssertEqual(f.visible, 4); XCTAssertEqual(f.overflow, 0)
        // 60 droids in a 900pt strip: overflow tail is reserved.
        f = L.stripFit(count: 60, width: 900, minChip: 100, maxChip: 180, spacing: 8, overflowWidth: 40)
        XCTAssertEqual(f.visible + f.overflow, 60)
        let used = CGFloat(f.visible) * f.chipWidth + CGFloat(f.visible - 1) * 8 + 8 + 40
        XCTAssertLessThanOrEqual(used, 900.0001)
        XCTAssertEqual(f.visible, 7)
        // Degenerate inputs.
        XCTAssertEqual(L.stripFit(count: 0, width: 900, minChip: 100, maxChip: 180, spacing: 8, overflowWidth: 40).visible, 0)
        XCTAssertEqual(L.stripFit(count: 5, width: 0, minChip: 100, maxChip: 180, spacing: 8, overflowWidth: 40).overflow, 5)
        XCTAssertEqual(L.stripFit(count: 5, width: 60, minChip: 100, maxChip: 180, spacing: 8, overflowWidth: 40).visible, 0)
    }

    func testShortAge() {
        XCTAssertEqual(L.shortAge(nil, now: now), "—")
        XCTAssertEqual(L.shortAge(now.addingTimeInterval(-42), now: now), "42s")
        XCTAssertEqual(L.shortAge(ago(12), now: now), "12m")
        XCTAssertEqual(L.shortAge(ago(180), now: now), "3h")
        XCTAssertEqual(L.shortAge(ago(60 * 50), now: now), "2d")
    }
}
