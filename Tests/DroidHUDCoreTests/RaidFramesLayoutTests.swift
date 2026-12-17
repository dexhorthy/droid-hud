import Foundation
import XCTest
@testable import DroidHUDCore

final class RaidFramesLayoutTests: XCTestCase {
    typealias L = RaidFramesLayout
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func unit(_ id: String, _ s: L.Status, group: String? = nil, started: TimeInterval? = nil,
              last: TimeInterval? = nil, progress: Double? = nil, tokens: Int? = nil) -> L.Unit {
        L.Unit(id: id, title: "droid \(id)", status: s, group: group,
               startedAt: started.map { now.addingTimeInterval(-$0) },
               lastActivity: last.map { now.addingTimeInterval(-$0) }, progress: progress, tokens: tokens)
    }

    func fleet(_ n: Int) -> [L.Unit] {
        (0..<n).map { i in
            unit("d\(i)", L.Status.allCases[i % 5], group: "ws\(i % 4)", started: Double(i * 400),
                 last: Double(i * 50), progress: Double(i % 10) / 10, tokens: i * 1500)
        }
    }

    // MARK: Vitals

    func testHealthFollowsProgressAndDoneIsFull() {
        XCTAssertEqual(L.health(unit("a", .working, progress: 0.4)), 0.4)
        XCTAssertEqual(L.health(unit("a", .working, progress: 1.7)), 1)
        XCTAssertEqual(L.health(unit("a", .working, progress: -1)), 0)
        XCTAssertNil(L.health(unit("a", .working)))
        XCTAssertNil(L.health(unit("a", .working, progress: .nan)))
        XCTAssertEqual(L.health(unit("a", .done)), 1)
    }

    func testResourceIsLogScaledAndBounded() {
        XCTAssertEqual(L.resource(tokens: nil, maxTokens: 100), 0)
        XCTAssertEqual(L.resource(tokens: 0, maxTokens: 100), 0)
        XCTAssertEqual(L.resource(tokens: 100, maxTokens: 0), 0)
        XCTAssertEqual(L.resource(tokens: 5000, maxTokens: 5000), 1, accuracy: 1e-9)
        XCTAssertEqual(L.resource(tokens: 9000, maxTokens: 5000), 1, accuracy: 1e-9)
        let small = L.resource(tokens: 100, maxTokens: 100_000)
        XCTAssertGreaterThan(small, 0.3, "log scale keeps light users visible")
        XCTAssertLessThan(small, L.resource(tokens: 1000, maxTokens: 100_000))
    }

    func testDebuffs() {
        XCTAssertEqual(L.debuffs(unit("a", .error), now: now), [.crashed])
        XCTAssertEqual(L.debuffs(unit("a", .working, last: 60), now: now), [])
        XCTAssertEqual(L.debuffs(unit("a", .working, last: 900), now: now), [.stalled])
        XCTAssertEqual(L.debuffs(unit("a", .idle, last: 900), now: now), [], "idle droids are allowed to be quiet")
        XCTAssertEqual(L.debuffs(unit("a", .waiting, started: 9000, last: 900), now: now), [.stalled, .fatigue])
        XCTAssertEqual(L.debuffs(unit("a", .done, started: 99999), now: now), [])
    }

    func testOutOfRangeOnlyForQuietIdle() {
        XCTAssertTrue(L.isOutOfRange(unit("a", .idle, last: 3600), now: now))
        XCTAssertTrue(L.isOutOfRange(unit("a", .idle), now: now))
        XCTAssertFalse(L.isOutOfRange(unit("a", .idle, last: 60), now: now))
        XCTAssertFalse(L.isOutOfRange(unit("a", .working, last: 9999), now: now))
    }

    func testBadges() {
        XCTAssertEqual(L.badge(unit("a", .waiting), now: now), "AGGRO")
        XCTAssertEqual(L.badge(unit("a", .error), now: now), "DOWN")
        XCTAssertEqual(L.badge(unit("a", .done), now: now), "CLEAR")
        XCTAssertEqual(L.badge(unit("a", .working, progress: 0.625), now: now), "63%")
        XCTAssertEqual(L.badge(unit("a", .working, last: 180), now: now), "3m")
        XCTAssertEqual(L.badge(unit("a", .working), now: now), "CAST")
        XCTAssertEqual(L.badge(unit("a", .idle, last: 3600), now: now), "OOR")
        for s in L.Status.allCases {
            XCTAssertLessThanOrEqual(L.badge(unit("a", s, last: 99_999_999), now: now).count, L.badgeChars)
        }
    }

    // MARK: Ordering and parties

    func testOrderPutsAggroFirstAndIsStable() {
        let us = [unit("a", .done), unit("b", .working), unit("c", .waiting), unit("d", .working), unit("e", .error)]
        XCTAssertEqual(L.ordered(us), [2, 4, 1, 3, 0])
    }

    func testPartiesGroupAndChunk() {
        var us = (0..<7).map { unit("x\($0)", .working, group: "alpha") }
        us.append(unit("b", .waiting, group: "beta"))
        us.append(unit("s", .idle))
        us.append(unit("t", .idle, group: "  "))
        let ps = L.parties(us)
        XCTAssertEqual(ps.map(\.name), ["beta", "alpha", "alpha 2", "solo"])
        XCTAssertEqual(ps.map(\.members.count), [1, 5, 2, 2])
        XCTAssertEqual(Set(ps.flatMap(\.members)), Set(us.indices))
        XCTAssertTrue(L.parties([]).isEmpty)
    }

    // MARK: Grids

    func assertNoOverlap(_ plan: L.Plan, in rect: CGRect, file: StaticString = #filePath, line: UInt = #line) {
        let rects = plan.cells.map(\.rect) + (plan.overflowRect.map { [$0] } ?? []) + plan.headers.map(\.rect)
        for (i, a) in rects.enumerated() {
            XCTAssertTrue(rect.insetBy(dx: -0.01, dy: -0.01).contains(a), "\(a) outside \(rect)", file: file, line: line)
            for b in rects[(i + 1)...] {
                XCTAssertFalse(a.insetBy(dx: 0.01, dy: 0.01).intersects(b), "\(a) overlaps \(b)", file: file, line: line)
            }
        }
    }

    func testFlatHandlesEveryFleetSizeInEverySizeClass() {
        let boxes: [(CGRect, CGSize, CGSize)] = [
            (CGRect(x: 0, y: 0, width: 1100, height: 72), CGSize(width: 84, height: 40), CGSize(width: 170, height: 64)),
            (CGRect(x: 0, y: 0, width: 210, height: 660), CGSize(width: 120, height: 26), CGSize(width: 220, height: 46)),
            (CGRect(x: 0, y: 0, width: 230, height: 210), CGSize(width: 70, height: 22), CGSize(width: 150, height: 48)),
        ]
        for (rect, minC, maxC) in boxes {
            for n in [0, 1, 12, 60] {
                let plan = L.flat(order: Array(0..<n), in: rect, gap: 3, minCell: minC, maxCell: maxC)
                XCTAssertEqual(plan.cells.count + plan.overflow, n, "\(n) in \(rect)")
                if plan.overflow > 0 { XCTAssertNotNil(plan.overflowRect) }
                for c in plan.cells {
                    XCTAssertGreaterThanOrEqual(c.rect.width, minC.width - 0.01)
                    XCTAssertGreaterThanOrEqual(c.rect.height, minC.height - 0.01)
                }
                assertNoOverlap(plan, in: rect)
            }
        }
    }

    func testStripIsOneRowAndColumnIsOneColumn() {
        let strip = L.flat(order: Array(0..<12), in: CGRect(x: 0, y: 0, width: 1200, height: 72), gap: 3,
                           minCell: CGSize(width: 84, height: 40), maxCell: CGSize(width: 170, height: 64))
        XCTAssertEqual(Set(strip.cells.map(\.rect.minY)).count, 1)
        XCTAssertEqual(strip.overflow, 0)
        let col = L.flat(order: Array(0..<12), in: CGRect(x: 0, y: 0, width: 210, height: 660), gap: 3,
                         minCell: CGSize(width: 120, height: 26), maxCell: CGSize(width: 220, height: 46))
        XCTAssertEqual(Set(col.cells.map(\.rect.minX)).count, 1)
    }

    func testGroupedRaidColumns() {
        let us = fleet(12)
        let rect = CGRect(x: 10, y: 20, width: 400, height: 440)
        let plan = L.grouped(L.parties(us), in: rect, gap: 3, headerHeight: 14,
                             minCell: CGSize(width: 80, height: 24), maxCell: CGSize(width: 190, height: 50))
        XCTAssertEqual(plan.headers.count, 4)
        XCTAssertEqual(plan.cells.count, 12)
        XCTAssertEqual(plan.overflow, 0)
        assertNoOverlap(plan, in: rect)
        // Every frame sits under its own party header.
        for h in plan.headers {
            let below = plan.cells.filter { abs($0.rect.minX - h.rect.minX) < 0.01 && $0.rect.minY > h.rect.minY }
            XCTAssertGreaterThanOrEqual(below.count, h.count)
        }
    }

    func testGroupedFallsBackWhenCrowded() {
        let us = fleet(60)
        let rect = CGRect(x: 0, y: 0, width: 400, height: 440)
        let plan = L.grouped(L.parties(us, size: 5), in: rect, gap: 3, headerHeight: 14,
                             minCell: CGSize(width: 80, height: 24), maxCell: CGSize(width: 190, height: 50))
        XCTAssertEqual(plan.cells.count + plan.overflow, 60)
        assertNoOverlap(plan, in: rect)
        XCTAssertEqual(L.grouped([], in: rect, gap: 3, headerHeight: 14, minCell: .zero, maxCell: .zero), .empty)
    }

    // MARK: Frame anatomy and text

    func testMetricsStayInsideFrame() {
        for size in [CGSize(width: 84, height: 40), CGSize(width: 60, height: 18), CGSize(width: 180, height: 50),
                     CGSize(width: 0, height: 0), CGSize(width: 130, height: 30)] {
            let m = L.metrics(for: size)
            let frame = CGRect(origin: .zero, size: size).insetBy(dx: -0.01, dy: -0.01)
            XCTAssertTrue(frame.contains(m.health))
            if let r = m.resource { XCTAssertTrue(frame.contains(r)); XCTAssertFalse(r.intersects(m.health)) }
            XCTAssertFalse(m.name.intersects(m.badge) && m.badge.width > 0)
            for i in 0..<m.maxDebuffs { XCTAssertTrue(frame.contains(m.debuffRect(i)), "\(size) debuff \(i)") }
            if let d = m.detail {
                XCTAssertFalse(d.intersects(m.name))
                for i in 0..<m.maxDebuffs { XCTAssertFalse(d.intersects(m.debuffRect(i))) }
            }
            XCTAssertLessThanOrEqual(CGFloat(m.maxNameChars) * m.fontSize * L.monoAdvance, m.name.width + 0.01)
        }
        XCTAssertEqual(L.metrics(for: CGSize(width: 180, height: 50)).density, .rich)
        XCTAssertEqual(L.metrics(for: CGSize(width: 100, height: 30)).density, .normal)
        XCTAssertEqual(L.metrics(for: CGSize(width: 60, height: 18)).density, .micro)
    }

    func testTruncate() {
        XCTAssertEqual(L.truncate("refactor auth", maxChars: 20), "refactor auth")
        XCTAssertEqual(L.truncate("refactor auth", maxChars: 9), "refactor…")
        XCTAssertEqual(L.truncate("refactor auth", maxChars: 1), "…")
        XCTAssertEqual(L.truncate("refactor auth", maxChars: 0), "")
        XCTAssertLessThanOrEqual(L.truncate(String(repeating: "x", count: 99), maxChars: 12).count, 12)
    }

    func testLabels() {
        XCTAssertEqual(L.ageLabel(3), "now")
        XCTAssertEqual(L.ageLabel(42), "42s")
        XCTAssertEqual(L.ageLabel(200), "3m")
        XCTAssertEqual(L.ageLabel(7300), "2h")
        XCTAssertEqual(L.ageLabel(200_000), "2d")
        XCTAssertEqual(L.ageLabel(-5), "now")
        XCTAssertEqual(L.tokenLabel(820), "820")
        XCTAssertEqual(L.tokenLabel(12_480), "12.4k")
        XCTAssertEqual(L.tokenLabel(250_000), "250k")
        XCTAssertEqual(L.tokenLabel(1_260_000), "1.2M")
        XCTAssertEqual(L.detail(unit("a", .working, started: 300, progress: 0.5, tokens: 1200), now: now), "50% · 1.2k tok · 5m")
        XCTAssertEqual(L.detail(unit("a", .idle), now: now), "—")
    }

    func testSummary() {
        let s = L.summary(fleet(10))
        XCTAssertEqual(s, L.Summary(total: 10, aggro: 2, down: 2, casting: 2, clear: 2))
    }

    // MARK: Motion

    func testMotion() {
        XCTAssertEqual(L.aggroPulse(1.234, reduceMotion: true), 1)
        for t in stride(from: 0.0, to: 4, by: 0.05) {
            let p = L.aggroPulse(t, reduceMotion: false)
            XCTAssertTrue((0.449...1.001).contains(p))
            let c = L.castPhase(t, id: "abc")
            XCTAssertTrue((0..<1).contains(c))
        }
        XCTAssertEqual(L.castPhase(-3, id: "x") >= 0, true)
        XCTAssertEqual(L.stableHash("droid"), L.stableHash("droid"))
        XCTAssertNotEqual(L.castPhase(0, id: "a"), L.castPhase(0, id: "b"))
    }
}
