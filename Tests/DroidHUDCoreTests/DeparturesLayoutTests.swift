import XCTest
@testable import DroidHUDCore

final class DeparturesLayoutTests: XCTestCase {
    let utc = TimeZone(identifier: "UTC")!
    let now = Date(timeIntervalSince1970: 1_800_000_000) // 08:00 UTC

    func input(_ id: String, _ status: DepartureStatus, startedMinsAgo: Double? = 30, activeMinsAgo: Double? = 1,
               progress: Double? = nil, machine: String? = "mac-mini") -> DepartureInput {
        DepartureInput(id: id, title: "Fix \(id)", status: status, machine: machine,
                       startedAt: startedMinsAgo.map { now.addingTimeInterval(-$0 * 60) },
                       lastActivity: activeMinsAgo.map { now.addingTimeInterval(-$0 * 60) }, progress: progress)
    }

    // MARK: Rows

    func testOrderPutsGateCallsFirstAndDepartedLast() {
        let rows = DeparturesBoard.rows([
            input("a", .done), input("b", .working, startedMinsAgo: 5), input("c", .waiting),
            input("d", .working, startedMinsAgo: 50), input("e", .error), input("f", .idle),
        ], now: now, timeZone: utc)
        XCTAssertEqual(rows.map(\.id), ["c", "d", "b", "f", "e", "a"])
    }

    func testMissingStartTimesSortAfterKnownOnes() {
        let rows = DeparturesBoard.rows([input("x", .working, startedMinsAgo: nil), input("y", .working)], now: now)
        XCTAssertEqual(rows.map(\.id), ["y", "x"])
    }

    func testStatusWordingFollowsStateAndActivity() {
        let b = DeparturesBoard.self
        XCTAssertEqual(b.row(input("1", .working), now: now).statusText(width: 9, phase: 0), "BOARDING")
        let stale = b.row(input("2", .working, activeMinsAgo: 11), now: now)
        XCTAssertTrue(stale.delayed)
        XCTAssertEqual(stale.statusText(width: 9, phase: 0), "DELAYED")
        XCTAssertEqual(stale.statusText(width: 4, phase: 0), "DLYD")
        let call = b.row(input("3", .waiting, activeMinsAgo: 30), now: now)
        XCTAssertFalse(call.delayed, "only working flights are delayed")
        XCTAssertEqual(call.statusText(width: 9, phase: 0), "GATE CALL")
        XCTAssertEqual(call.statusText(width: 9, phase: 1), "NEEDS YOU")
        XCTAssertEqual(call.statusText(width: 9, phase: 2), "GATE CALL")
        XCTAssertEqual(b.row(input("4", .done), now: now).statusText(width: 9, phase: 3), "DEPARTED")
        XCTAssertEqual(b.row(input("5", .error), now: now).statusText(width: 4, phase: 0), "CNCL")
        for s in DepartureStatus.allCases {
            let r = b.row(input("z", s), now: now)
            XCTAssertTrue(r.statusPhrases.allSatisfy { $0.count <= DeparturesBoard.statusLongWidth })
            XCTAssertTrue(r.shortPhrases.allSatisfy { $0.count <= DeparturesBoard.statusShortWidth })
        }
    }

    func testRowFields() {
        let r = DeparturesBoard.row(DepartureInput(id: "s1", title: "Café: añadir login!", status: .working,
                                                   machine: nil, startedAt: now.addingTimeInterval(-90 * 60),
                                                   lastActivity: now, progress: 0.426), now: now, timeZone: utc)
        XCTAssertEqual(r.time, "06:30")
        XCTAssertEqual(r.destination, "CAFE: ANADIR LOGIN")
        XCTAssertEqual(r.gate, "CLOUD")
        XCTAssertEqual(r.remark, "42%")
        XCTAssertEqual(r.flight, DeparturesBoard.flightCode("s1"))
        let blank = DeparturesBoard.row(DepartureInput(id: "s2", title: "  ✨  ", status: .idle), now: now)
        XCTAssertEqual(blank.destination, "UNTITLED")
        XCTAssertEqual(blank.time, "--:--")
        XCTAssertEqual(blank.remark, "")
    }

    func testRemarkUsesProgressThenAge() {
        let b = DeparturesBoard.self
        XCTAssertEqual(b.row(input("p", .working, progress: 1), now: now).remark, "100%")
        XCTAssertEqual(b.row(input("p", .working, progress: 0.999), now: now).remark, "99%")
        XCTAssertEqual(b.row(input("p", .working, startedMinsAgo: 12), now: now).remark, "12M")
        XCTAssertEqual(b.row(input("p", .waiting, activeMinsAgo: 4), now: now).remark, "4M")
    }

    func testAgeFitsFourCells() {
        let cases: [(TimeInterval, String)] = [(-5, "NOW"), (30, "NOW"), (60, "1M"), (59 * 60, "59M"),
                                               (65 * 60, "1H05"), (9 * 3600 + 59 * 60, "9H59"), (10 * 3600, "10H"),
                                               (47 * 3600, "47H"), (49 * 3600, "2D"), (400 * 86400, "400D")]
        for (s, want) in cases { XCTAssertEqual(DeparturesBoard.age(s), want) }
        for (s, _) in cases.dropLast() { XCTAssertLessThanOrEqual(DeparturesBoard.age(s).count, 4) }
    }

    func testFlightCodesAreStableAndShaped() {
        let a = DeparturesBoard.flightCode("session-abc")
        XCTAssertEqual(a, DeparturesBoard.flightCode("session-abc"))
        XCTAssertEqual(a.count, 6)
        XCTAssertTrue(a.hasPrefix("DR"))
        XCTAssertNotEqual(a, DeparturesBoard.flightCode("session-abd"))
    }

    func testSanitizeKeepsOnlyFlapCharacters() {
        XCTAssertEqual(DeparturesBoard.sanitize("feat(api): add /v2 — retries"), "FEAT API : ADD /V2 RETRIES")
        for ch in DeparturesBoard.sanitize("Ünïcödé 日本 🚀 #12 & 'x'") { XCTAssertNotNil(SplitFlap.index[ch]) }
    }

    func testFitPadsAndTruncates() {
        XCTAssertEqual(DeparturesBoard.fit("AB", 4), "AB  ")
        XCTAssertEqual(DeparturesBoard.fit("ABCDEF", 4), "ABC…")
        XCTAssertEqual(DeparturesBoard.fit("AB CDEF", 4), "AB… ")
        XCTAssertEqual(DeparturesBoard.fit("ABC", 1), "…")
        XCTAssertEqual(DeparturesBoard.fit("ABC", 0), "")
        XCTAssertEqual(DeparturesBoard.fitRight("4M", 4), "  4M")
    }

    // MARK: Geometry

    func testColumnsDropGracefullyAndNeverOverflow() {
        let wide = DeparturesBoard.columns(totalChars: 80).map(\.column)
        XCTAssertEqual(wide, [.time, .flight, .destination, .gate, .status, .remark])
        XCTAssertEqual(DeparturesBoard.columns(totalChars: 30).map(\.column), [.time, .destination, .status])
        XCTAssertEqual(DeparturesBoard.columns(totalChars: 25).map(\.column), [.time, .destination, .status])
        XCTAssertEqual(DeparturesBoard.columns(totalChars: 24).map(\.column), [.destination, .status])
        XCTAssertEqual(DeparturesBoard.columns(totalChars: 12).map(\.column), [.destination, .status])
        for total in 6...160 {
            let cols = DeparturesBoard.columns(totalChars: total)
            let end = cols.last.map { $0.start + $0.width } ?? 0
            XCTAssertLessThanOrEqual(end, total, "\(total)")
            XCTAssertTrue(cols.contains { $0.column == .destination })
            for (a, b) in zip(cols, cols.dropFirst()) { XCTAssertEqual(b.start, a.start + a.width + 1) }
        }
    }

    func testStripFitsSegmentsInsideItsWidth() {
        for total in 8...200 {
            let s = DeparturesBoard.strip(totalChars: total)
            XCTAssertGreaterThanOrEqual(s.perPage, 1)
            XCTAssertGreaterThan(s.destinationWidth, 0)
            if total >= 26 {
                XCTAssertLessThanOrEqual(s.segmentStart(s.perPage - 1) + s.segmentWidth, total, "\(total)")
                XCTAssertGreaterThanOrEqual(s.destinationWidth, 10)
            }
        }
        XCTAssertEqual(DeparturesBoard.strip(totalChars: 120).perPage, 4)
        XCTAssertFalse(DeparturesBoard.strip(totalChars: 15).showTime)
    }

    func testPagingCyclesOnPeriodBoundaries() {
        XCTAssertEqual(DeparturesBoard.pageCount(items: 0, perPage: 5), 1)
        XCTAssertEqual(DeparturesBoard.pageCount(items: 60, perPage: 7), 9)
    }

    func testBalancedPagesSplitRowsEvenly() {
        XCTAssertEqual(DeparturesBoard.balancedPerPage(items: 24, capacity: 19), 12)
        XCTAssertEqual(DeparturesBoard.balancedPerPage(items: 25, capacity: 19), 13)
        XCTAssertEqual(DeparturesBoard.balancedPerPage(items: 5, capacity: 19), 5)
        XCTAssertEqual(DeparturesBoard.balancedPerPage(items: 0, capacity: 19), 19)
        XCTAssertEqual(DeparturesBoard.balancedPerPage(items: 60, capacity: 7), 7)
        // Balanced pages never need more pages than full ones, so page indices stay valid.
        for items in 1...80 {
            for capacity in 1...30 {
                let per = DeparturesBoard.balancedPerPage(items: items, capacity: capacity)
                XCTAssertLessThanOrEqual(per, capacity)
                XCTAssertEqual(DeparturesBoard.pageCount(items: items, perPage: per),
                               DeparturesBoard.pageCount(items: items, perPage: capacity), "\(items) in \(capacity)")
            }
        }
        let t0 = Date(timeIntervalSince1970: 1000) // 100 * period
        XCTAssertEqual(DeparturesBoard.page(at: t0, pages: 3), 1)
        XCTAssertEqual(DeparturesBoard.page(at: t0.addingTimeInterval(9.99), pages: 3), 1)
        XCTAssertEqual(DeparturesBoard.page(at: t0.addingTimeInterval(10), pages: 3), 2)
        XCTAssertEqual(DeparturesBoard.page(at: t0, pages: 1), 0)
        XCTAssertEqual(DeparturesBoard.tick(Date(timeIntervalSince1970: 1239.9)).timeIntervalSince1970, 1230)
        XCTAssertEqual(60.0.truncatingRemainder(dividingBy: DeparturesBoard.pagePeriod), 0)
    }

    func testHitTesting() {
        XCTAssertNil(DeparturesBoard.rowIndex(atY: 10, top: 20, rowHeight: 10, count: 3))
        XCTAssertEqual(DeparturesBoard.rowIndex(atY: 35, top: 20, rowHeight: 10, count: 3), 1)
        XCTAssertNil(DeparturesBoard.rowIndex(atY: 55, top: 20, rowHeight: 10, count: 3))
        let s = DeparturesBoard.strip(totalChars: 120)
        XCTAssertEqual(DeparturesBoard.segmentIndex(atX: 5, left: 0, cell: 1, layout: s, count: 4), 0)
        XCTAssertNil(DeparturesBoard.segmentIndex(atX: CGFloat(s.segmentWidth) + 1, left: 0, cell: 1, layout: s, count: 4))
        XCTAssertEqual(DeparturesBoard.segmentIndex(atX: CGFloat(s.segmentStart(2)) + 1, left: 0, cell: 1, layout: s, count: 4), 2)
        XCTAssertNil(DeparturesBoard.segmentIndex(atX: CGFloat(s.segmentStart(2)) + 1, left: 0, cell: 1, layout: s, count: 2))
    }

    func testFramesAreDenseOnlyWhileFlipping() {
        let b = DeparturesBoard.self
        let boundary = Date(timeIntervalSince1970: 1000)
        // Just after a page flip: 30 fps.
        XCTAssertEqual(b.nextFrame(after: boundary.addingTimeInterval(0.1), busyUntil: .distantPast)
            .timeIntervalSince(boundary.addingTimeInterval(0.1)), 1 / 30, accuracy: 1e-6)
        // Settled mid-page: sleep until the next boundary.
        XCTAssertEqual(b.nextFrame(after: boundary.addingTimeInterval(4), busyUntil: .distantPast), boundary.addingTimeInterval(10))
        // A data change keeps frames coming until it settles.
        let t = boundary.addingTimeInterval(4)
        XCTAssertEqual(b.nextFrame(after: t, busyUntil: t.addingTimeInterval(0.3)).timeIntervalSince(t), 1 / 30, accuracy: 1e-6)
    }

    // MARK: Flaps

    func testFlapsWalkTheDrumForwardAndEndOnTarget() {
        XCTAssertEqual(SplitFlap.flaps(from: "A", to: "D"), ["B", "C", "D"])
        XCTAssertEqual(SplitFlap.flaps(from: "A", to: "A"), [])
        XCTAssertEqual(SplitFlap.flaps(from: "B", to: "A").count, SplitFlap.maxFlaps)
        XCTAssertEqual(SplitFlap.flaps(from: "B", to: "A").last, "A")
        XCTAssertEqual(SplitFlap.flaps(from: "A", to: "…"), ["…"])
    }

    func testGlyphTimeline() {
        let g0 = SplitFlap.glyph(from: "A", to: "C", elapsed: 0, cell: 0)
        XCTAssertEqual(g0.current, "A"); XCTAssertEqual(g0.next, "B"); XCTAssertEqual(g0.phase, 0)
        let mid = SplitFlap.glyph(from: "A", to: "C", elapsed: SplitFlap.step * 1.5, cell: 0)
        XCTAssertEqual(mid.current, "B"); XCTAssertEqual(mid.next, "C"); XCTAssertEqual(mid.phase, 0.5, accuracy: 1e-9)
        let done = SplitFlap.glyph(from: "A", to: "C", elapsed: 1, cell: 0)
        XCTAssertFalse(done.isMoving); XCTAssertEqual(done.current, "C")
        // Later cells wait their turn.
        let late = SplitFlap.glyph(from: "A", to: "C", elapsed: SplitFlap.stagger, cell: 5)
        XCTAssertEqual(late.current, "A"); XCTAssertEqual(late.phase, 0)
    }

    func testDurationCoversEveryCell() {
        XCTAssertEqual(SplitFlap.duration(from: "AB", to: "AB"), 0)
        let d = SplitFlap.duration(from: "     ", to: "HELLO")
        XCTAssertGreaterThan(d, 0)
        for i in 0..<5 {
            let g = SplitFlap.glyph(from: " ", to: Array("HELLO")[i], elapsed: d + 1e-9, cell: i)
            XCTAssertFalse(g.isMoving)
        }
        // Even a full-width change settles inside the page window the scheduler keeps dense.
        let wide = SplitFlap.duration(from: String(repeating: "A", count: 120), to: String(repeating: "Z", count: 120))
        XCTAssertLessThan(wide, 1.6)
    }

    func testMemoryFlipsFromPreviousText() {
        let m = SplitFlapMemory()
        let t = now
        m.set("k", "AB", now: t)
        XCTAssertFalse(m.isBusy(at: t))
        XCTAssertEqual(m.glyphs("k", now: t).map(\.current), ["A", "B"], "a new cell opens settled; only changes flip")

        // Same text again is a no-op.
        m.set("k", "AB", now: t.addingTimeInterval(6))
        XCTAssertFalse(m.isBusy(at: t.addingTimeInterval(6)))

        m.set("k", "AC", now: t.addingTimeInterval(6))
        let g = m.glyphs("k", now: t.addingTimeInterval(6))
        XCTAssertFalse(g[0].isMoving)
        XCTAssertEqual(g[1].current, "B")
        XCTAssertEqual(m.glyphs("k", now: t.addingTimeInterval(8)).map(\.current), ["A", "C"])
    }

    func testMemoryWithoutAnimationJumps() {
        let m = SplitFlapMemory()
        m.set("k", "HI", now: now, animate: false)
        XCTAssertEqual(m.glyphs("k", now: now).map(\.current), ["H", "I"])
        XCTAssertFalse(m.isBusy(at: now))
    }

    func testMemoryRetainDropsStaleCells() {
        let m = SplitFlapMemory()
        m.set("a", "A", now: now); m.set("b", "B", now: now)
        m.retain(["a"])
        XCTAssertEqual(m.count, 1)
        XCTAssertEqual(m.glyphs("b", now: now), [])
    }

    func testSixtyDroidsBuildQuickly() {
        let inputs = (0..<60).map { i in
            input("d\(i)", DepartureStatus.allCases[i % 5], startedMinsAgo: Double(i * 7), activeMinsAgo: Double(i % 13))
        }
        let rows = DeparturesBoard.rows(inputs, now: now)
        XCTAssertEqual(rows.count, 60)
        XCTAssertEqual(Set(rows.map(\.id)).count, 60)
    }
}
