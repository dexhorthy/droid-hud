import XCTest
@testable import DroidHUDCore

final class SequencerLayoutTests: XCTestCase {
    let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    func fleet(_ n: Int) -> [SequencerTrack] {
        let statuses = SequencerStatus.allCases
        return (0..<n).map { (i: Int) -> SequencerTrack in
            let d = Double(i)
            let started: Date = now.addingTimeInterval(-d * 600)
            let active: Date = now.addingTimeInterval(-d * 20)
            let progress: Double = Double(i % 10) / 10
            return SequencerTrack(id: "d\(i)", title: "Droid \(i)", status: statuses[i % statuses.count],
                                  startedAt: started, lastActivity: active, progress: progress)
        }
    }

    func testOrderPutsWaitingFirstAndDoneLastThenOldestFirst() {
        let t = SequencerLayout.ordered(fleet(10))
        XCTAssertEqual(t.first?.status, .waiting)
        XCTAssertEqual(t.last?.status, .done)
        let waiting = t.filter { $0.status == .waiting }
        XCTAssertEqual(waiting.map(\.id), ["d5", "d0"]) // d5 started earlier
    }

    func testTempoScalesWithWorkingDroidsAndClamps() {
        XCTAssertEqual(SequencerLayout.bpm(working: 0), 72)
        XCTAssertEqual(SequencerLayout.bpm(working: 3), 96)
        XCTAssertEqual(SequencerLayout.bpm(working: 50), 128)
    }

    func testPhaseStaysInLoopAndAdvances() {
        for i in 0..<200 {
            let p = SequencerLayout.phase(at: now.addingTimeInterval(Double(i) * 0.37), bpm: 104, steps: 16)
            XCTAssert(p >= 0 && p < 16)
        }
        // At 120 BPM an eighth-note step lasts 0.25 s.
        let a = SequencerLayout.phase(at: Date(timeIntervalSinceReferenceDate: 100), bpm: 120, steps: 16)
        let b = SequencerLayout.phase(at: Date(timeIntervalSinceReferenceDate: 100.25), bpm: 120, steps: 16)
        XCTAssertEqual((b - a + 16).truncatingRemainder(dividingBy: 16), 1, accuracy: 1e-6)
    }

    func testTransport() {
        XCTAssertEqual(SequencerLayout.transport(phase: 0).bar, 1)
        XCTAssertEqual(SequencerLayout.transport(phase: 0).beat, 1)
        XCTAssertEqual(SequencerLayout.transport(phase: 7.9).beat, 4)
        XCTAssertEqual(SequencerLayout.transport(phase: 9).bar, 2)
        XCTAssertEqual(SequencerLayout.transport(phase: 9).beat, 1)
    }

    func testEnvelopeAttackDecayAndWrap() {
        XCTAssertEqual(SequencerLayout.envelope(noteStep: 4, length: 1, playhead: 4, steps: 16), 1)
        XCTAssertEqual(SequencerLayout.envelope(noteStep: 4, length: 1, playhead: 3.9, steps: 16), 0)
        XCTAssertEqual(SequencerLayout.envelope(noteStep: 4, length: 1, playhead: 5.1, steps: 16), 0)
        let mid = SequencerLayout.envelope(noteStep: 4, length: 1, playhead: 4.5, steps: 16)
        XCTAssert(mid > 0 && mid < 1)
        // A note at the end of the loop that runs over the wrap.
        XCTAssert(SequencerLayout.envelope(noteStep: 15, length: 2, playhead: 0.5, steps: 16) > 0)
        // A long note holds its sustain floor.
        XCTAssertEqual(SequencerLayout.envelope(noteStep: 0, length: 16, playhead: 10, steps: 16), 0.3)
    }

    func testRecency() {
        XCTAssertEqual(SequencerLayout.recency(lastActivity: nil, now: now), 0)
        XCTAssertEqual(SequencerLayout.recency(lastActivity: now.addingTimeInterval(-5), now: now), 1)
        let old = SequencerLayout.recency(lastActivity: now.addingTimeInterval(-3600), now: now)
        XCTAssert(old < 0.01)
    }

    func testEuclidSpreadsHits() {
        XCTAssertEqual(SequencerLayout.euclid(hits: 4, steps: 16), [0, 4, 8, 12])
        XCTAssertEqual(SequencerLayout.euclid(hits: 0, steps: 16), [])
        XCTAssertEqual(SequencerLayout.euclid(hits: 3, steps: 8).count, 3)
        XCTAssertEqual(SequencerLayout.euclid(hits: 99, steps: 8).count, 8)
        XCTAssertEqual(SequencerLayout.euclid(hits: 4, steps: 16, rotate: 1), [1, 5, 9, 13])
    }

    func testPatternsAreDeterministicAndReflectStatus() {
        let base = SequencerTrack(id: "abc", title: "x", status: .working, lastActivity: now, progress: 0.8)
        let a = SequencerLayout.pattern(for: base, now: now)
        let b = SequencerLayout.pattern(for: base, now: now)
        XCTAssertEqual(a.map(\.step), b.map(\.step))
        XCTAssertEqual(a.map(\.pitch), b.map(\.pitch))

        var stale = base
        stale.lastActivity = now.addingTimeInterval(-3600)
        XCTAssert(SequencerLayout.pattern(for: stale, now: now).count < a.count, "recent activity is busier")

        var waiting = base
        waiting.status = .waiting
        XCTAssertEqual(SequencerLayout.pattern(for: waiting, now: now).map(\.step), [0, 4, 8, 12])

        var done = base
        done.status = .done
        XCTAssertEqual(SequencerLayout.pattern(for: done, now: now).count, 1)

        var err = base
        err.status = .error
        XCTAssert(SequencerLayout.pattern(for: err, now: now).allSatisfy { $0.length == 0.5 })

        for status in SequencerStatus.allCases {
            var t = base
            t.status = status
            for n in SequencerLayout.pattern(for: t, now: now) {
                XCTAssert(n.step >= 0 && n.step + n.length <= 16, "\(status)")
                XCTAssert((0...1).contains(n.velocity) && (0...1).contains(n.pitch), "\(status)")
            }
        }
    }

    func testWorkingMelodyClimbsTowardProgress() {
        let t = SequencerTrack(id: "climb", title: "x", status: .working, lastActivity: now, progress: 1)
        let p = SequencerLayout.pattern(for: t, now: now).map(\.pitch)
        XCTAssert(p.last! > p.first! + 0.3)
    }

    func testSceneHandlesEmptyOneTwelveSixty() {
        for (n, length) in [(0, 100.0), (1, 100.0), (12, 100.0), (60, 100.0), (60, 520.0)] {
            let s = SequencerLayout.scene(tracks: fleet(n), steps: 16, trackAxisLength: CGFloat(length), now: now)
            if n == 0 {
                XCTAssertTrue(s.rows.isEmpty)
                XCTAssertTrue(s.notes.isEmpty)
                continue
            }
            let ids = Set(s.rows.flatMap(\.droidIDs))
            XCTAssertEqual(ids.count, n, "every droid has a row")
            XCTAssert(s.notes.allSatisfy { $0.row < s.rows.count && $0.voice < s.rows[$0.row].voices })
            XCTAssertEqual(Set(s.notes.map(\.droidID)), ids, "every droid plays")
        }
        let grouped = SequencerLayout.scene(tracks: fleet(60), steps: 16, trackAxisLength: 100, now: now)
        XCTAssertTrue(grouped.grouped)
        XCTAssertEqual(grouped.rows.map(\.label), ["CUE", "ERR", "RUN", "IDL", "END"])
        let roomy = SequencerLayout.scene(tracks: fleet(12), steps: 16, trackAxisLength: 100, now: now)
        XCTAssertFalse(roomy.grouped)
        XCTAssertEqual(roomy.rows.count, 12)
    }

    func testThirtyTwoStepsRepeatsPatternAndDoneSpansLoop() {
        let s = SequencerLayout.scene(tracks: fleet(5), steps: 32, trackAxisLength: 400, now: now)
        XCTAssert(s.notes.allSatisfy { $0.step + $0.length <= 32 })
        let done = s.notes.filter { $0.status == .done }
        XCTAssertEqual(done.count, 1)
        XCTAssertEqual(done.first?.length, 32)
        XCTAssertEqual(s.notes.filter { $0.status == .waiting }.count, 8)
    }

    func testGeometryHorizontalAndVertical() {
        let h = SequencerGeometry(grid: CGRect(x: 10, y: 20, width: 320, height: 100), axis: .horizontal,
                                  steps: 16, rows: 4)
        XCTAssertEqual(h.stepLength, 20)
        XCTAssertEqual(h.rowRect(1), CGRect(x: 10, y: 45, width: 320, height: 25))
        XCTAssertEqual(h.playhead(2).0, CGPoint(x: 50, y: 20))
        XCTAssertEqual(h.locate(CGPoint(x: 55, y: 80))?.row, 2)
        XCTAssertNil(h.locate(CGPoint(x: 0, y: 0)))

        let v = SequencerGeometry(grid: CGRect(x: 0, y: 0, width: 100, height: 320), axis: .vertical,
                                  steps: 16, rows: 4)
        XCTAssertEqual(v.rowRect(1), CGRect(x: 25, y: 0, width: 25, height: 320))
        XCTAssertEqual(v.playhead(4).0, CGPoint(x: 0, y: 80))
        XCTAssertEqual(v.locate(CGPoint(x: 60, y: 10))?.row, 2)
    }

    func testNotesStayInsideTheirRowAndPitchRises() {
        let g = SequencerGeometry(grid: CGRect(x: 0, y: 0, width: 640, height: 400), axis: .horizontal,
                                  steps: 32, rows: 8)
        func note(_ pitch: Double) -> SequencerNote {
            SequencerNote(droidID: "a", status: .working, row: 3, voice: 0, step: 5, length: 1, velocity: 1, pitch: pitch)
        }
        let low = g.noteRect(note(0), voices: 1)
        let high = g.noteRect(note(1), voices: 1)
        XCTAssert(high.minY < low.minY, "higher pitch draws higher")
        XCTAssert(g.rowRect(3).contains(low) && g.rowRect(3).contains(high))

        let gv = SequencerGeometry(grid: CGRect(x: 0, y: 0, width: 400, height: 640), axis: .vertical,
                                   steps: 32, rows: 8)
        let vl = gv.noteRect(note(0), voices: 1)
        let vh = gv.noteRect(note(1), voices: 1)
        XCTAssert(vh.minX > vl.minX, "higher pitch draws further right")
        XCTAssert(gv.rowRect(3).contains(vl) && gv.rowRect(3).contains(vh))

        // Stacked voices stay inside the lane.
        var n = note(0.5)
        n.voice = 3
        XCTAssert(g.rowRect(3).contains(g.noteRect(n, voices: 4)))
    }

    func testHitTestingTracksAndLanes() {
        let size = CGRect(x: 0, y: 0, width: 640, height: 120)
        let s = SequencerLayout.scene(tracks: fleet(12), steps: 16, trackAxisLength: size.height, now: now)
        let g = SequencerGeometry(grid: size, axis: .horizontal, steps: s.steps, rows: s.rows.count)
        XCTAssertEqual(s.droid(at: CGPoint(x: 3, y: g.rowRect(0).midY), in: g), s.rows[0].droidIDs.first)

        let big = SequencerLayout.scene(tracks: fleet(60), steps: 16, trackAxisLength: size.height, now: now)
        XCTAssertTrue(big.grouped)
        let gb = SequencerGeometry(grid: size, axis: .horizontal, steps: big.steps, rows: big.rows.count)
        let n = big.notes[0]
        let r = gb.noteRect(n, voices: big.rows[n.row].voices)
        let hit = big.droid(at: CGPoint(x: r.midX, y: r.midY), in: gb)
        XCTAssertNotNil(hit)
        XCTAssertEqual(big.rows[n.row].droidIDs.contains(hit!), true)
    }

    func testAgeLabel() {
        XCTAssertEqual(SequencerLayout.ageLabel(10), "<1m")
        XCTAssertEqual(SequencerLayout.ageLabel(600), "10m")
        XCTAssertEqual(SequencerLayout.ageLabel(7200), "2h")
        XCTAssertEqual(SequencerLayout.ageLabel(200_000), "2d")
    }
}
