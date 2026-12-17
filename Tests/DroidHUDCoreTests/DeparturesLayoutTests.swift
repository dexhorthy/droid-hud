import XCTest
@testable import DroidHUDCore

final class DeparturesLayoutTests: XCTestCase {
    let utc = TimeZone(identifier: "UTC")!
    let now = Date(timeIntervalSince1970: 1_800_000_000) // 08:00 UTC

    func input(_ id: String, _ status: DepartureStatus, title: String? = nil, workstream: String? = nil,
               startedMinsAgo: Double? = 30, activeMinsAgo: Double? = 1) -> DepartureInput {
        DepartureInput(id: id, title: title ?? "Fix \(id)", status: status, workstream: workstream,
                       startedAt: startedMinsAgo.map { now.addingTimeInterval(-$0 * 60) },
                       lastActivity: activeMinsAgo.map { now.addingTimeInterval(-$0 * 60) })
    }

    // MARK: Model

    func testSectionsFollowStateInBoardOrder() {
        let m = DeparturesBoard.model([
            input("a", .done), input("b", .working, startedMinsAgo: 5), input("c", .waiting),
            input("d", .working, startedMinsAgo: 50), input("e", .error), input("f", .idle),
            input("g", .working, activeMinsAgo: 11), input("h", .idle),
        ], now: now)
        XCTAssertEqual(m.sections.map(\.section), [.gateCall, .inFlight, .delayed, .cancelled])
        XCTAssertEqual(m.sections.map { $0.rows.map(\.id) }, [["c"], ["d", "b"], ["g"], ["e"]])
        XCTAssertEqual(m.gateCalls, 1)
        XCTAssertEqual(m.rowCount, 5)
        XCTAssertEqual(m.parked, 2)
        XCTAssertEqual(m.landed, 1)
        XCTAssertEqual(m.restLine, "2 parked · 1 landed")
    }

    func testCalmBoardHasNoSectionsAndNoZeroCounts() {
        let m = DeparturesBoard.model([input("a", .idle), input("b", .idle)], now: now)
        XCTAssertTrue(m.sections.isEmpty)
        XCTAssertEqual(m.gateCalls, 0)
        XCTAssertEqual(m.restLine, "2 parked")
        XCTAssertNil(DeparturesBoard.model([], now: now).restLine)
        XCTAssertEqual(DeparturesBoard.model([input("x", .done)], now: now).restLine, "1 landed")
    }

    func testOnlyQuietWorkingFlightsAreDelayed() {
        let m = DeparturesBoard.model([
            input("w", .working, activeMinsAgo: 9), input("s", .working, activeMinsAgo: 10),
            input("q", .waiting, activeMinsAgo: 30),
        ], now: now)
        XCTAssertEqual(m.allRows.first { $0.id == "w" }?.section, .inFlight)
        XCTAssertEqual(m.allRows.first { $0.id == "s" }?.section, .delayed)
        XCTAssertEqual(m.allRows.first { $0.id == "q" }?.section, .gateCall)
    }

    func testGateCallsLongestWaitingFirstAndMissingTimesLast() {
        let m = DeparturesBoard.model([
            input("new", .waiting, activeMinsAgo: 2), input("old", .waiting, activeMinsAgo: 40),
            input("x", .working, startedMinsAgo: nil, activeMinsAgo: nil), input("y", .working),
        ], now: now)
        XCTAssertEqual(m.sections[0].rows.map(\.id), ["old", "new"])
        XCTAssertEqual(m.sections[1].rows.map(\.id), ["y", "x"])
    }

    func testRowAgeIsTimeInCurrentState() {
        let m = DeparturesBoard.model([
            input("w", .working, startedMinsAgo: 90, activeMinsAgo: 1),
            input("q", .waiting, startedMinsAgo: 90, activeMinsAgo: 4),
            input("s", .working, startedMinsAgo: 90, activeMinsAgo: 25),
            input("n", .working, startedMinsAgo: nil, activeMinsAgo: nil),
        ], now: now)
        let age = Dictionary(uniqueKeysWithValues: m.allRows.map { ($0.id, $0.age) })
        XCTAssertEqual(age["w"], "1h30")
        XCTAssertEqual(age["q"], "4m")
        XCTAssertEqual(age["s"], "25m")
        XCTAssertEqual(age["n"], "")
    }

    func testRowFields() {
        let m = DeparturesBoard.model([
            DepartureInput(id: "s1", title: "Café: añadir login!", status: .working, workstream: "droid-hud",
                           startedAt: now.addingTimeInterval(-90 * 60), lastActivity: now),
            DepartureInput(id: "s2", title: "  ✨  ", status: .waiting),
        ], now: now)
        let r = m.allRows.first { $0.id == "s1" }!
        XCTAssertEqual(r.destination, "Cafe: anadir login!")
        XCTAssertEqual(r.gate, "droid-hud")
        let blank = m.allRows.first { $0.id == "s2" }!
        XCTAssertEqual(blank.destination, "Untitled")
        XCTAssertEqual(blank.gate, "")
        XCTAssertEqual(blank.age, "")
    }

    func testSharedPrefixIsStripped() {
        let d = DeparturesBoard.destinations([
            "Mac views: radar, RTS and arcade", "Mac views: Subway", "Mac views: Tiny", "Fix login: retry on 401",
            "A sentence that happens to be long enough: with a colon", "Solo title",
        ])
        XCTAssertEqual(d[0], "Radar, RTS and arcade")
        XCTAssertEqual(d[1], "Subway", "a stripped title of six characters is kept")
        XCTAssertEqual(d[2], "Mac views: Tiny", "too little left after stripping, so the prefix stays")
        XCTAssertEqual(d[3], "Fix login: retry on 401", "a prefix only one title has is context, not noise")
        XCTAssertEqual(d[4], "A sentence that happens to be long enough: with a colon")
        XCTAssertEqual(d[5], "Solo title")
    }

    func testAgeFitsFourCells() {
        let cases: [(TimeInterval, String)] = [(-5, "now"), (30, "now"), (60, "1m"), (59 * 60, "59m"),
                                               (65 * 60, "1h05"), (9 * 3600 + 59 * 60, "9h59"), (10 * 3600, "10h"),
                                               (47 * 3600, "47h"), (49 * 3600, "2d"), (400 * 86400, "400d")]
        for (s, want) in cases { XCTAssertEqual(DeparturesBoard.age(s), want) }
        for (s, _) in cases.dropLast() { XCTAssertLessThanOrEqual(DeparturesBoard.age(s).count, DeparturesBoard.ageWidth) }
    }

    func testClock() {
        XCTAssertEqual(DeparturesBoard.clock(now, timeZone: utc), "08:00")
    }

    func testSanitizeKeepsCaseAndOnlyFlapCharacters() {
        XCTAssertEqual(DeparturesBoard.sanitize("feat(api): add /v2 — retries"), "feat(api): add /v2 retries")
        for ch in DeparturesBoard.sanitize("Ünïcödé 日本 🚀 #12 & 'x'") { XCTAssertNotNil(SplitFlap.index[ch]) }
    }

    func testFitPadsAndTruncates() {
        XCTAssertEqual(DeparturesBoard.fit("AB", 4), "AB  ")
        XCTAssertEqual(DeparturesBoard.fit("ABCDEF", 4), "ABC…")
        XCTAssertEqual(DeparturesBoard.fit("AB CDEF", 4), "AB… ")
        XCTAssertEqual(DeparturesBoard.fit("ABC", 1), "…")
        XCTAssertEqual(DeparturesBoard.fit("ABC", 0), "")
        XCTAssertEqual(DeparturesBoard.fitRight("4m", 4), "  4m")
    }

    func testWrapBreaksOnWordsAndMarksLeftovers() {
        XCTAssertEqual(DeparturesBoard.wrap("Radar view for droids", width: 10, maxLines: 2), ["Radar view", "for droids"])
        XCTAssertEqual(DeparturesBoard.wrap("Radar view for droids", width: 10, maxLines: 1), ["Radar vie…"])
        XCTAssertEqual(DeparturesBoard.wrap("Radar view for all droids", width: 10, maxLines: 2), ["Radar view", "for all d…"])
        XCTAssertEqual(DeparturesBoard.wrap("Supercalifragilistic", width: 8, maxLines: 3), ["Supercal", "ifragili", "stic"])
        XCTAssertEqual(DeparturesBoard.wrap("", width: 8, maxLines: 2), [""])
        for w in 3...30 {
            for line in DeparturesBoard.wrap("Mac views: radar, RTS and arcade boards with depth", width: w, maxLines: 2) {
                XCTAssertLessThanOrEqual(line.count, w, "\(w)")
            }
        }
    }

    // MARK: Pages

    func testPagesPinGateCallsAndRepeatSplitHeadings() {
        var inputs = [input("c1", .waiting), input("c2", .waiting)]
        inputs += (0..<10).map { input("w\($0)", .working, startedMinsAgo: Double(100 - $0)) }
        inputs += [input("p", .idle), input("l", .done)]
        let m = DeparturesBoard.model(inputs, now: now)
        let cap = 7
        let pages = DeparturesBoard.pages(m, capacity: cap, destinationWidth: 30, maxLines: 1)
        XCTAssertGreaterThan(pages.count, 1)
        var seen: [String] = []
        for (i, page) in pages.enumerated() {
            XCTAssertLessThanOrEqual(page.count, cap)
            XCTAssertEqual(page.first, .heading(.gateCall, count: 2, continued: false), "page \(i)")
            XCTAssertEqual(page.prefix(3).compactMap(\.rowID), ["c1", "c2"])
            seen += page.dropFirst(3).compactMap(\.rowID)
            let inFlightHeadings = page.filter { if case .heading(.inFlight, _, _) = $0 { return true }; return false }
            XCTAssertLessThanOrEqual(inFlightHeadings.count, 1)
            if i > 0, let h = inFlightHeadings.first { XCTAssertEqual(h, .heading(.inFlight, count: 10, continued: true)) }
        }
        XCTAssertEqual(seen, (0..<10).map { "w\($0)" }, "every flight once, oldest first")
        for page in pages { XCTAssertEqual(page.last, .rest("1 parked · 1 landed")) }
    }

    func testWrappedFlightsStayOnOnePage() {
        let m = DeparturesBoard.model((0..<6).map {
            input("w\($0)", .working, title: "A title long enough to wrap onto two lines", startedMinsAgo: Double(60 - $0))
        }, now: now)
        let pages = DeparturesBoard.pages(m, capacity: 6, destinationWidth: 24, maxLines: 2)
        for page in pages {
            XCTAssertLessThanOrEqual(page.count, 6)
            var parts: [String: [Int]] = [:]
            for case let .flight(r, _, part) in page { parts[r.id, default: []].append(part) }
            for (id, p) in parts { XCTAssertEqual(p, [0, 1], id) }
        }
        XCTAssertEqual(Set(pages.flatMap { $0.compactMap(\.rowID) }).count, 6)
    }

    func testEmptyAndCalmPages() {
        XCTAssertEqual(DeparturesBoard.pages(DeparturesBoard.model([], now: now), capacity: 10, destinationWidth: 20, maxLines: 1), [[]])
        let calm = DeparturesBoard.model([input("a", .idle)], now: now)
        XCTAssertEqual(DeparturesBoard.pages(calm, capacity: 10, destinationWidth: 20, maxLines: 1), [[.rest("1 parked")]])
    }

    func testTooManyGateCallsStillPage() {
        let m = DeparturesBoard.model((0..<20).map { input("c\($0)", .waiting, activeMinsAgo: Double(40 - $0)) }, now: now)
        let pages = DeparturesBoard.pages(m, capacity: 6, destinationWidth: 20, maxLines: 1)
        for page in pages { XCTAssertLessThanOrEqual(page.count, 6) }
        XCTAssertEqual(pages.flatMap { $0.compactMap(\.rowID) }, (0..<20).map { "c\($0)" })
    }

    // MARK: Geometry

    func testStripFitsSegmentsInsideItsWidth() {
        for total in 8...200 {
            let s = DeparturesBoard.strip(totalChars: total)
            XCTAssertGreaterThanOrEqual(s.perPage, 1)
            XCTAssertGreaterThan(s.destinationWidth, 0)
            if total >= 29 {
                XCTAssertLessThanOrEqual(s.segmentStart(s.perPage - 1) + s.segmentWidth, total, "\(total)")
                XCTAssertGreaterThanOrEqual(s.destinationWidth, 14)
            }
        }
        XCTAssertEqual(DeparturesBoard.strip(totalChars: 120).perPage, 2)
    }

    func testPagingCyclesOnPeriodBoundaries() {
        XCTAssertEqual(DeparturesBoard.pageCount(items: 0, perPage: 5), 1)
        XCTAssertEqual(DeparturesBoard.pageCount(items: 60, perPage: 7), 9)
        let t0 = Date(timeIntervalSince1970: 1000) // 100 * period
        XCTAssertEqual(DeparturesBoard.page(at: t0, pages: 3), 1)
        XCTAssertEqual(DeparturesBoard.page(at: t0.addingTimeInterval(9.99), pages: 3), 1)
        XCTAssertEqual(DeparturesBoard.page(at: t0.addingTimeInterval(10), pages: 3), 2)
        XCTAssertEqual(DeparturesBoard.page(at: t0, pages: 1), 0)
        XCTAssertEqual(DeparturesBoard.tick(Date(timeIntervalSince1970: 1239.9)).timeIntervalSince1970, 1230)
        XCTAssertEqual(60.0.truncatingRemainder(dividingBy: DeparturesBoard.pagePeriod), 0)
    }

    func testStripHitTesting() {
        let s = DeparturesBoard.strip(totalChars: 120)
        XCTAssertEqual(DeparturesBoard.segmentIndex(atX: 5, left: 0, cell: 1, layout: s, count: 2), 0)
        XCTAssertNil(DeparturesBoard.segmentIndex(atX: CGFloat(s.segmentWidth) + 1, left: 0, cell: 1, layout: s, count: 2))
        XCTAssertEqual(DeparturesBoard.segmentIndex(atX: CGFloat(s.segmentStart(1)) + 1, left: 0, cell: 1, layout: s, count: 2), 1)
        XCTAssertNil(DeparturesBoard.segmentIndex(atX: CGFloat(s.segmentStart(1)) + 1, left: 0, cell: 1, layout: s, count: 1))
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
        XCTAssertEqual(SplitFlap.flaps(from: "A", to: "€"), ["€"], "a character off the drum just drops in")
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
        let start = Date()
        let m = DeparturesBoard.model(inputs, now: now)
        let pages = DeparturesBoard.pages(m, capacity: 19, destinationWidth: 22, maxLines: 2)
        XCTAssertLessThan(Date().timeIntervalSince(start), 0.5)
        XCTAssertEqual(m.rowCount + m.parked + m.landed, 60)
        XCTAssertEqual(Set(pages.flatMap { $0.compactMap(\.rowID) }).count, m.rowCount)
    }
}
