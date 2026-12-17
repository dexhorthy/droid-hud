import XCTest
@testable import DroidHUDCore

final class PartyLayoutTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_767_279_600)

    func ago(_ minutes: Double) -> Date { now.addingTimeInterval(-minutes * 60) }

    func testLevelGrowsWithAgeOnASquareRootCurve() {
        XCTAssertEqual(PartyLayout.level(startedAt: nil, now: now), 1)
        XCTAssertEqual(PartyLayout.level(startedAt: now, now: now), 1)
        XCTAssertEqual(PartyLayout.level(startedAt: ago(2.9), now: now), 1)
        XCTAssertEqual(PartyLayout.level(startedAt: ago(3), now: now), 2)
        XCTAssertEqual(PartyLayout.level(startedAt: ago(12), now: now), 3)
        XCTAssertEqual(PartyLayout.level(startedAt: ago(60), now: now), 5)
        XCTAssertEqual(PartyLayout.level(startedAt: ago(24 * 60), now: now), 22)
        XCTAssertEqual(PartyLayout.level(startedAt: ago(365 * 24 * 60), now: now), 99)
        // Clock skew: a start in the future is level 1, not negative.
        XCTAssertEqual(PartyLayout.level(startedAt: now.addingTimeInterval(600), now: now), 1)
    }

    func testExperienceIsFractionToNextLevel() {
        XCTAssertEqual(PartyLayout.experience(startedAt: nil, now: now), 0)
        XCTAssertEqual(PartyLayout.experience(startedAt: ago(0), now: now), 0, accuracy: 1e-9)
        XCTAssertEqual(PartyLayout.experience(startedAt: ago(1.5), now: now), 0.5, accuracy: 1e-9)
        // Level 2 spans 3...12 minutes.
        XCTAssertEqual(PartyLayout.experience(startedAt: ago(7.5), now: now), 0.5, accuracy: 1e-9)
        XCTAssertEqual(PartyLayout.experience(startedAt: ago(365 * 24 * 60), now: now), 1)
    }

    func testHPClampsAndRounds() {
        XCTAssertNil(PartyLayout.hp(progress: nil))
        XCTAssertNil(PartyLayout.hp(progress: .nan))
        XCTAssertEqual(PartyLayout.hp(progress: 0), 0)
        XCTAssertEqual(PartyLayout.hp(progress: 0.644), 64)
        XCTAssertEqual(PartyLayout.hp(progress: 1.7), 100)
        XCTAssertEqual(PartyLayout.hp(progress: -1), 0)
    }

    func testConditionsMapFromStatus() {
        XCTAssertEqual(PartyLayout.condition(status: "waiting"), .asleep)
        XCTAssertEqual(PartyLayout.condition(status: "error"), .poisoned)
        XCTAssertEqual(PartyLayout.condition(status: "working"), .healthy)
        XCTAssertEqual(PartyLayout.condition(status: "idle"), .resting)
        XCTAssertEqual(PartyLayout.condition(status: "done"), .cleared)
        XCTAssertEqual(PartyLayout.condition(status: "???"), .healthy)
        XCTAssertEqual(PartyLayout.Condition.asleep.tag, "SLP")
        XCTAssertEqual(PartyLayout.Condition.poisoned.tag, "PSN")
        XCTAssertTrue(PartyLayout.Condition.allCases.allSatisfy { $0.tag.count <= 3 })
    }

    func testOrderPutsUrgentMembersFirstThenOldest() {
        struct M { let id: String; let s: String; let at: Date? }
        let items = [M(id: "d", s: "done", at: ago(90)), M(id: "w2", s: "working", at: ago(5)),
                     M(id: "w1", s: "working", at: ago(50)), M(id: "e", s: "error", at: nil),
                     M(id: "q", s: "waiting", at: ago(1)), M(id: "n", s: "working", at: nil)]
        let ids = PartyLayout.order(items, id: { $0.id }, status: { $0.s }, startedAt: { $0.at }).map(\.id)
        XCTAssertEqual(ids, ["q", "e", "w1", "w2", "n", "d"])
    }

    func testSummaryCountsConditionsInUrgencyOrder() {
        XCTAssertEqual(PartyLayout.summary(statuses: []), "No droids in your party yet.")
        XCTAssertEqual(PartyLayout.summary(statuses: ["working", "error", "waiting", "working", "done"]),
                       "1 asleep · 1 poisoned · 2 in battle · 1 cleared")
        XCTAssertEqual(PartyLayout.summary(statuses: ["idle"]), "1 resting")
    }

    func testLabels() {
        XCTAssertEqual(PartyLayout.ageLabel(-3), "now")
        XCTAssertEqual(PartyLayout.ageLabel(42), "42s")
        XCTAssertEqual(PartyLayout.ageLabel(7 * 60 + 5), "7m")
        XCTAssertEqual(PartyLayout.ageLabel(3 * 3600), "3h")
        XCTAssertEqual(PartyLayout.ageLabel(2 * 86_400 + 1), "2d")
        XCTAssertEqual(PartyLayout.tokenLabel(nil), "—")
        XCTAssertEqual(PartyLayout.tokenLabel(812), "812")
        XCTAssertEqual(PartyLayout.tokenLabel(1234), "1.2k")
        XCTAssertEqual(PartyLayout.tokenLabel(34_999), "34k")
        XCTAssertEqual(PartyLayout.tokenLabel(1_500_000), "1.5M")
    }

    func testSpritesAreStableMirroredAndHaveAFace() {
        XCTAssertEqual(PartyLayout.stableHash("abc"), PartyLayout.stableHash("abc"))
        XCTAssertNotEqual(PartyLayout.stableHash("abc"), PartyLayout.stableHash("abd"))
        // FNV-1a reference value for the empty string.
        XCTAssertEqual(PartyLayout.stableHash(""), 0xcbf2_9ce4_8422_2325)

        var distinct = Set<[Bool]>()
        for i in 0..<60 {
            let s = PartyLayout.sprite(seed: "droid-\(i)")
            XCTAssertEqual(s, PartyLayout.sprite(seed: "droid-\(i)"))
            XCTAssertEqual(s.cells.count, PartyLayout.Sprite.width * PartyLayout.Sprite.height)
            for y in 0..<PartyLayout.Sprite.height {
                for x in 0..<PartyLayout.Sprite.width {
                    XCTAssertEqual(s.filled(x, y), s.filled(PartyLayout.Sprite.width - 1 - x, y))
                }
            }
            for (ex, ey) in s.eyes {
                XCTAssertFalse(s.filled(ex, ey), "eye must be a hole")
                XCTAssertTrue(s.filled(ex - 1, ey) && s.filled(ex + 1, ey), "eye sits in a face")
            }
            XCTAssertTrue(s.filled(3, 0) || s.filled(1, 0), "has an antenna or horns")
            distinct.insert(s.cells)
        }
        XCTAssertGreaterThan(distinct.count, 40, "sprites should mostly differ")
        XCTAssertFalse(PartyLayout.sprite(seed: "x").filled(-1, 0))
    }

    func testMotionHelpersStayInRange() {
        var frames = Set<Int>()
        for i in 0..<100 {
            let t = Double(i) * 0.05
            frames.insert(PartyLayout.bobFrame(time: t, seed: "a"))
            let z = PartyLayout.sleepZ(time: t, seed: "a")
            XCTAssertTrue((0...1).contains(z.rise))
            XCTAssertTrue((0...1).contains(z.opacity))
        }
        XCTAssertEqual(frames, [0, 1])
        XCTAssertNotEqual((0..<12).map { PartyLayout.bobFrame(time: 0, seed: "m\($0)") }.reduce(0, +), 0)
    }

    func testGridFitsStripColumnAndSquare() {
        // Strip 1200x72: six cards of 168pt fit in one row.
        let strip = PartyLayout.grid(capacity: 6, width: 1200, height: 72, minSlotWidth: 168, minSlotHeight: 56, spacing: 8)
        XCTAssertEqual(strip, .init(columns: 6, rows: 1))
        // Narrow strip 600x60: only three fit.
        let narrow = PartyLayout.grid(capacity: 6, width: 600, height: 60, minSlotWidth: 168, minSlotHeight: 56, spacing: 8)
        XCTAssertEqual(narrow, .init(columns: 3, rows: 1))
        // Column 220x700: one column, six rows.
        let column = PartyLayout.grid(capacity: 6, width: 220, height: 700, minSlotWidth: 180, minSlotHeight: 64, spacing: 8)
        XCTAssertEqual(column, .init(columns: 1, rows: 6))
        // Compact 240x240 with two-column cap: 2x3.
        let compact = PartyLayout.grid(capacity: 6, width: 240, height: 240, minSlotWidth: 100, minSlotHeight: 64,
                                       spacing: 6, maxColumns: 2)
        XCTAssertEqual(compact, .init(columns: 2, rows: 3))
        // Tiny space still returns one slot.
        XCTAssertEqual(PartyLayout.grid(capacity: 6, width: 10, height: 10, minSlotWidth: 100, minSlotHeight: 100), .init(columns: 1, rows: 1))
        XCTAssertEqual(PartyLayout.grid(capacity: 0, width: 500, height: 500, minSlotWidth: 100, minSlotHeight: 100), .init(columns: 1, rows: 1))
    }

    func testGridNeverExceedsSpace() {
        for w in stride(from: 50.0, through: 1400, by: 75) {
            for h in stride(from: 40.0, through: 900, by: 60) {
                let g = PartyLayout.grid(capacity: 6, width: w, height: h, minSlotWidth: 120, minSlotHeight: 50, spacing: 4)
                XCTAssertGreaterThanOrEqual(g.columns, 1)
                XCTAssertGreaterThanOrEqual(g.rows, 1)
                if g.columns > 1 { XCTAssertLessThanOrEqual(Double(g.columns) * 124 - 4, w) }
                if g.rows > 1 { XCTAssertLessThanOrEqual(Double(g.rows) * 54 - 4, h) }
                XCTAssertLessThan(g.slots - min(6, g.slots), max(g.columns, g.rows), "no wasted full row or column")
            }
        }
    }

    func testSplitIntoPartyAndBox() {
        XCTAssertTrue(PartyLayout.split(count: 0, slots: 6) == (0, 0))
        XCTAssertTrue(PartyLayout.split(count: 1, slots: 6) == (1, 0))
        XCTAssertTrue(PartyLayout.split(count: 12, slots: 6) == (6, 6))
        XCTAssertTrue(PartyLayout.split(count: 60, slots: 3) == (3, 57))
    }
}
