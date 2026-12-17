import XCTest
@testable import DroidHUDCore

final class ModeFrameworkTests: XCTestCase {
    func testSizeClassForContractExamples() {
        XCTAssertEqual(HUDSizeClass.classify(width: 900, height: 60), .strip)
        XCTAssertEqual(HUDSizeClass.classify(width: 1400, height: 120), .strip)
        XCTAssertEqual(HUDSizeClass.classify(width: 600, height: 140), .strip)
        XCTAssertEqual(HUDSizeClass.classify(width: 220, height: 700), .column)
        XCTAssertEqual(HUDSizeClass.classify(width: 260, height: 480), .column)
        XCTAssertEqual(HUDSizeClass.classify(width: 240, height: 240), .compact)
        XCTAssertEqual(HUDSizeClass.classify(width: 320, height: 300), .compact)
        XCTAssertEqual(HUDSizeClass.classify(width: 420, height: 520), .regular)
        XCTAssertEqual(HUDSizeClass.classify(width: 380, height: 520), .regular)
        XCTAssertEqual(HUDSizeClass.classify(width: 800, height: 600), .large)
        XCTAssertEqual(HUDSizeClass.classify(width: 1600, height: 1000), .large)
    }

    func testEveryPresetClassifiesAsItsOwnSizeClass() {
        for preset in HUDSizePreset.allCases {
            guard let size = preset.size else { XCTAssertEqual(preset, .free); continue }
            XCTAssertEqual(HUDSizeClass.classify(width: size.width, height: size.height), preset.sizeClass, "\(preset)")
        }
    }

    func testDegenerateSizesDoNotCrash() {
        XCTAssertEqual(HUDSizeClass.classify(width: 0, height: 0), .strip)
        XCTAssertEqual(HUDSizeClass.classify(width: -5, height: 400), .column)
    }

    func testNearestReturnsSelfWhenSupported() {
        for sc in HUDSizeClass.allCases {
            XCTAssertEqual(sc.nearest(in: Set(HUDSizeClass.allCases)), sc)
            XCTAssertEqual(sc.nearest(in: [sc]), sc)
            XCTAssertEqual(sc.nearest(in: []), sc)
        }
    }

    func testNearestFallsBackToMostSimilar() {
        XCTAssertEqual(HUDSizeClass.strip.nearest(in: [.compact, .regular, .large]), .compact)
        XCTAssertEqual(HUDSizeClass.strip.nearest(in: [.regular, .large]), .regular)
        XCTAssertEqual(HUDSizeClass.column.nearest(in: [.regular, .large]), .regular)
        XCTAssertEqual(HUDSizeClass.compact.nearest(in: [.regular, .large]), .regular)
        XCTAssertEqual(HUDSizeClass.large.nearest(in: [.compact, .regular]), .regular)
        XCTAssertEqual(HUDSizeClass.regular.nearest(in: [.large, .strip]), .large)
        XCTAssertEqual(HUDSizeClass.large.nearest(in: [.strip]), .strip)
    }

    func testFallbackOrderCoversEveryOtherClass() {
        for sc in HUDSizeClass.allCases {
            XCTAssertEqual(Set(sc.fallbackOrder + [sc]), Set(HUDSizeClass.allCases))
            XCTAssertFalse(sc.fallbackOrder.contains(sc))
        }
    }

    func testModeSelectionStepWraps() {
        let ids = ["cards", "dots", "list", "strip"]
        XCTAssertEqual(ModeSelection.step("cards", ids: ids, by: 1), "dots")
        XCTAssertEqual(ModeSelection.step("strip", ids: ids, by: 1), "cards")
        XCTAssertEqual(ModeSelection.step("cards", ids: ids, by: -1), "strip")
        XCTAssertEqual(ModeSelection.step("gone", ids: ids, by: 1), "cards")
        XCTAssertNil(ModeSelection.step("cards", ids: [], by: 1))
    }

    func testModeSelectionResolve() {
        let ids = ["cards", "list"]
        XCTAssertEqual(ModeSelection.resolve("list", ids: ids, fallback: "cards"), "list")
        XCTAssertEqual(ModeSelection.resolve("radar", ids: ids, fallback: "cards"), "cards")
        XCTAssertEqual(ModeSelection.resolve(nil, ids: ["x"], fallback: "cards"), "x")
    }

    func testLegacyHUDModeMigration() {
        XCTAssertEqual(ModeSelection.migrateLegacyHUDMode("compact"), "list")
        XCTAssertEqual(ModeSelection.migrateLegacyHUDMode("expanded"), "cards")
        XCTAssertEqual(ModeSelection.migrateLegacyHUDMode(nil), "cards")
    }

    func testDemoFixtureIsDeterministicAndVaried() {
        XCTAssertEqual(ModeDroid.demo.count, 12)
        XCTAssertEqual(ModeDroid.demo, ModeDroid.demo(count: 12))
        XCTAssertEqual(Set(ModeDroid.demo.map(\.status)), Set(ModeStatus.allCases))
        XCTAssertEqual(Set(ModeDroid.demo.map(\.id)).count, 12)
        let sixty = ModeDroid.demo(count: 60)
        XCTAssertEqual(Set(sixty.map(\.id)).count, 60)
        XCTAssertTrue(ModeDroid.demo(count: 0).isEmpty)
        for d in sixty {
            if let p = d.progress { XCTAssertTrue((0...1).contains(p)) }
            if let s = d.startedAt { XCTAssertLessThanOrEqual(s, ModeDroid.demoNow) }
        }
    }

    func testModeStatusFromSession() {
        let t = Date(timeIntervalSince1970: 0)
        var s = DroidSession(id: "a", title: "A", status: .running, state: .running, createdAt: t, updatedAt: t)
        XCTAssertEqual(ModeStatus(session: s), .working)
        s.computerOnline = false
        XCTAssertEqual(ModeStatus(session: s), .error)
        s.state = .needsInput
        XCTAssertEqual(ModeStatus(session: s), .waiting)
        s.state = .idle
        XCTAssertEqual(ModeStatus(session: s), .idle)
        s.completedAt = t
        XCTAssertEqual(ModeStatus(session: s), .done)
        s.state = .queued; s.computerOnline = nil
        XCTAssertEqual(ModeStatus(session: s), .working)
    }

    func testModeDroidFromSnapshotFillsWorkstreamTitle() {
        let t = Date(timeIntervalSince1970: 0)
        var s = DroidSession(id: "a", title: "A", status: .running, state: .running, createdAt: t, updatedAt: t)
        s.workstreamId = "w1"; s.computerName = "mac"
        s.usage = TokenUsage(inputTokens: 100, outputTokens: 50)
        let snap = HUDSnapshot(sessions: [s], workstreams: [DroidWorkstream(id: "w1", title: "HUD", status: .running, createdAt: t, updatedAt: t)])
        let d = ModeDroid.from(snap.sessions, in: snap)[0]
        XCTAssertEqual(d.workstream, "HUD")
        XCTAssertEqual(d.machine, "mac")
        XCTAssertEqual(d.tokens, 150)
        XCTAssertEqual(d.startedAt, t)
    }

    func testStripFitCountShowsEverythingThatFits() {
        XCTAssertEqual(StripLayout.fitCount(widths: [], available: 100, spacing: 8, overflowWidth: 30), 0)
        XCTAssertEqual(StripLayout.fitCount(widths: [40, 40], available: 88, spacing: 8, overflowWidth: 30), 2)
    }

    func testStripFitCountLeavesRoomForTheOverflowBadge() {
        // 3 x 40 + 2 x 8 = 136 > 120, so the badge needs room: 30 + (40 + 8) = 78 fits, 126 does not.
        XCTAssertEqual(StripLayout.fitCount(widths: [40, 40, 40], available: 120, spacing: 8, overflowWidth: 30), 1)
        XCTAssertEqual(StripLayout.fitCount(widths: [200, 10], available: 100, spacing: 8, overflowWidth: 30), 0)
    }

    func testStripWindowNeedsStripFallbackOnlyForModesWithoutStrip() {
        XCTAssertTrue(HUDSizeClass.strip.needsStripFallback(supported: [.column, .regular]))
        XCTAssertFalse(HUDSizeClass.strip.needsStripFallback(supported: [.strip, .regular]))
        XCTAssertFalse(HUDSizeClass.strip.needsStripFallback(supported: []))
        XCTAssertFalse(HUDSizeClass.column.needsStripFallback(supported: [.regular]))
    }
}
