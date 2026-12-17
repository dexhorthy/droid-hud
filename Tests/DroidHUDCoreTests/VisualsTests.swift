import XCTest
@testable import DroidHUDCore

final class VisualsTests: XCTestCase {
    // MARK: Themes and contrast

    func testThemeIdsAreUniqueAndResolvable() {
        let ids = HUDTheme.all.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count)
        XCTAssertEqual(Array(ids.prefix(4)), ["factory", "factory-light", "contrast", "contrast-light"])
        XCTAssertEqual(Array(ids.dropFirst(4)), HUDTheme.palettes.map(\.id))
        XCTAssertEqual(HUDTheme.all.first, HUDTheme.defaultTheme)
        for t in HUDTheme.all { XCTAssertEqual(HUDTheme.named(t.id), t) }
        for (old, new) in HUDTheme.retiredThemeIds {
            XCTAssertEqual(HUDTheme.named(old).id, new)
            XCTAssertEqual(HUDTheme.named(old).prefersDark, !["paper", "daylight"].contains(old), old)
        }
    }

    func testEveryThemeMeetsStandardContrast() {
        for t in HUDTheme.all {
            XCTAssertEqual(t.contrastIssues(.standard), [], "\(t.id)")
        }
    }

    func testHighContrastThemesMeetIncreasedContrastNatively() {
        for t in [HUDTheme.highContrast, .highContrastLight] {
            XCTAssertEqual(t.contrastIssues(.increased), [], "\(t.id)")
        }
    }

    func testIncreasedContrastFixesEveryTheme() {
        for t in HUDTheme.all {
            let boosted = t.increasedContrast()
            XCTAssertEqual(boosted.contrastIssues(.increased), [], "\(t.id)")
            XCTAssertEqual(boosted.id, t.id)
            XCTAssertFalse(boosted.scanlines)
            XCTAssertFalse(boosted.glow)
        }
        // Colors that already pass are left alone.
        XCTAssertEqual(HUDTheme.highContrast.increasedContrast().text, HUDTheme.highContrast.text)
    }

    func testContrastMath() {
        XCTAssertEqual(Contrast.ratio("#000000", "#FFFFFF"), 21, accuracy: 0.01)
        XCTAssertEqual(Contrast.ratio("#777777", "#777777"), 1, accuracy: 0.001)
        XCTAssertEqual(Contrast.mix("#000000", "#FFFFFF", 0.5), "#808080")
        let fixed = Contrast.ensure("#333333", on: "#000000", minimum: 7)
        XCTAssertGreaterThanOrEqual(Contrast.ratio(fixed, "#000000"), 7)
    }

    func testThemeStylesAndFamilies() {
        XCTAssertEqual(HUDTheme.highContrast.style.ring, .plain)
        XCTAssertEqual(HUDTheme.highContrast.style.family, .accessible)
        for t in [HUDTheme.factory, .factoryLight] {
            XCTAssertEqual(t.style.family, .factory)
            XCTAssertEqual(t.style.soundPack, .factory)
            XCTAssertEqual(t.style.ring, .arc)
        }
        for t in HUDTheme.all {
            XCTAssertTrue(t.isFlat && !t.glow && !t.scanlines, "\(t.id) is flat")
            XCTAssertLessThanOrEqual(t.cornerRadius, 8, "\(t.id) keeps a small radius")
            XCTAssertNotNil(t.border, "\(t.id) draws hairlines")
        }
        XCTAssertEqual(HUDTheme.byFamily.first?.family, .factory)
        let families = HUDTheme.byFamily
        XCTAssertEqual(families.flatMap(\.themes).count, HUDTheme.all.count)
        // Mockup builder parses these declarations with a regex; keep each one on the `static let x = HUDTheme(` form.
        XCTAssertTrue(HUDTheme.all.allSatisfy { !$0.name.isEmpty })
    }

    // MARK: Motion

    func testReduceMotionTurnsMotionOff() {
        XCTAssertEqual(MotionSpec.effectiveLevel(.full, systemReduceMotion: true), .off)
        XCTAssertEqual(MotionSpec.effectiveLevel(.full, systemReduceMotion: true, followSystem: false), .full)
        XCTAssertEqual(MotionSpec.effectiveLevel(.subtle, systemReduceMotion: false), .subtle)
        for s in DroidState.allCases { XCTAssertFalse(MotionSpec.status(s, level: .off).isAnimated) }
    }

    func testStatusMotionPerState() {
        // Only working droids move, with a slow steady spin; nothing pulses, ripples or breathes.
        let running = MotionSpec.status(.running, level: .full)
        XCTAssertTrue(running.spin)
        XCTAssertFalse(running.ripple || running.breathe)
        XCTAssertEqual(running.period, 2.8)
        XCTAssertGreaterThan(MotionSpec.status(.running, level: .subtle).period, running.period)
        for s in DroidState.allCases where s != .running {
            XCTAssertFalse(MotionSpec.status(s, level: .full).isAnimated, "\(s)")
        }
    }

    // MARK: Celebrations

    func testCelebrationsOnePerSessionPullRequestWins() {
        let now = Date()
        let events = [
            HUDEvent(kind: .sessionFinished, date: now, sessionId: "a", title: "A"),
            HUDEvent(kind: .pullRequestOpened, date: now, sessionId: "a", title: "A"),
            HUDEvent(kind: .sessionFinished, date: now, sessionId: "b", title: "B"),
            HUDEvent(kind: .needsInput, date: now, sessionId: "c", title: "C"),
            HUDEvent(kind: .sessionFinished, date: now, sessionId: "a", title: "A"),
        ]
        let c = CelebrationPolicy.celebrations(for: events, enabled: true)
        XCTAssertEqual(c.map(\.sessionId), ["a", "b"])
        XCTAssertEqual(c.map(\.kind), [.pullRequest, .droidFinished])
        XCTAssertEqual(CelebrationPolicy.celebrations(for: events, enabled: false), [])
    }

    func testParticleCountsRespectMotion() {
        for k in CelebrationKind.allCases {
            XCTAssertEqual(CelebrationPolicy.particleCount(k, level: .off), 0)
            XCTAssertLessThan(CelebrationPolicy.particleCount(k, level: .subtle), CelebrationPolicy.particleCount(k, level: .full))
        }
        XCTAssertGreaterThan(CelebrationPolicy.particleCount(.allClear, level: .full), CelebrationPolicy.particleCount(.droidFinished, level: .full))
    }

    func testConfettiIsDeterministicRisesThenFallsAndFades() {
        let a = ConfettiBurst(seed: 42, count: 40, colors: 5)
        let b = ConfettiBurst(seed: 42, count: 40, colors: 5)
        XCTAssertEqual(a.particles, b.particles)
        XCTAssertNotEqual(a.particles, ConfettiBurst(seed: 43, count: 40, colors: 5).particles)
        for p in a.particles {
            XCTAssert((0..<5).contains(p.colorIndex))
            XCTAssertLessThan(p.vy, 0, "launches upward")
            let early = a.pose(p, at: p.delay + 0.1)!
            XCTAssertLessThan(early.y, 0)
            let late = a.pose(p, at: p.delay + a.duration - 0.001)
            XCTAssertNotNil(late)
            XCTAssertGreaterThan(late!.y, early.y, "gravity wins")
            XCTAssertLessThan(late!.opacity, 0.05)
            XCTAssertNil(a.pose(p, at: a.duration + p.delay + 0.01))
        }
    }

    // MARK: Menu bar icon

    func testMenuBarStatePriority() {
        XCTAssertEqual(MenuBarIcon.state(connection: .noKey, needs: 3, running: 1, snoozed: false, celebrating: false), .signedOut)
        XCTAssertEqual(MenuBarIcon.state(connection: .offline("x", retryAt: Date()), needs: 3, running: 1, snoozed: false, celebrating: false), .offline)
        XCTAssertEqual(MenuBarIcon.state(connection: .live, needs: 2, running: 1, snoozed: true, celebrating: true), .needsYou(2))
        XCTAssertEqual(MenuBarIcon.state(connection: .live, needs: 0, running: 1, snoozed: true, celebrating: true), .celebrating)
        XCTAssertEqual(MenuBarIcon.state(connection: .live, needs: 0, running: 1, snoozed: true, celebrating: false), .snoozed)
        XCTAssertEqual(MenuBarIcon.state(connection: .demo, needs: 0, running: 4, snoozed: false, celebrating: false), .working(4))
        XCTAssertEqual(MenuBarIcon.state(connection: .live, needs: 0, running: 0, snoozed: false, celebrating: false), .idle)
    }

    func testMenuBarFramesAreStillAndDistinct() {
        let states: [MenuBarIconState] = [.idle, .working(2), .needsYou(1), .offline, .signedOut, .snoozed, .celebrating]
        for s in states {
            XCTAssertFalse(s.isAnimated, "\(s)")
            XCTAssertEqual(MenuBarIcon.frame(s, time: 0.1, motion: .full), MenuBarIcon.frame(s, time: 0.9, motion: .off), "\(s)")
            XCTAssertEqual(MenuBarIcon.frame(s, time: 0, motion: .full).sparkle, 0)
        }
        let idle = MenuBarIcon.frame(.idle, time: 0, motion: .full)
        XCTAssertNotNil(MenuBarIcon.frame(.working(2), time: 0, motion: .full).orbitAngle, "working differs from idle")
        XCTAssertTrue(MenuBarIcon.frame(.needsYou(1), time: 0, motion: .full).tinted)
        XCTAssertGreaterThan(MenuBarIcon.frame(.needsYou(1), time: 0, motion: .full).haloOpacity, 0, "steady ring")
        XCTAssertEqual(MenuBarIcon.frame(.working(1), time: 0, motion: .full).halo, 0)
        XCTAssertEqual(idle.orbitAngle, nil)
        XCTAssertTrue(MenuBarIcon.frame(.snoozed, time: 0, motion: .full).showsZ)
        XCTAssertTrue(MenuBarIconState.needsYou(1).accessibilityLabel.contains("1 droid needs you"))
    }

    // MARK: Sound

    func testEverySynthesizedCueRendersCleanly() {
        for pack in SoundPack.allCases where pack.isSynthesized {
            for cue in HUDSound.allCases {
                let tones = SoundSynth.score(cue, pack: pack)
                XCTAssertFalse(tones.isEmpty, "\(pack).\(cue)")
                let samples = SoundSynth.render(tones)
                let seconds = Double(samples.count) / Double(SoundSynth.sampleRate)
                XCTAssert(seconds > 0.03 && seconds < 1.6, "\(pack).\(cue) lasts \(seconds)s")
                let peak = samples.map(abs).max() ?? 0
                XCTAssertEqual(peak, SoundSynth.peak, accuracy: 0.001, "\(pack).\(cue) normalized")
                XCTAssertFalse(samples.contains { $0.isNaN })
                // Ends near silence: no click.
                XCTAssertLessThan(abs(samples.last ?? 1), 0.02, "\(pack).\(cue) tail")
            }
        }
    }

    func testSystemAndSilentPacksDontSynthesize() {
        XCTAssertNil(SoundSynth.wav(.chime, pack: .system))
        XCTAssertNil(SoundSynth.wav(.chime, pack: .silent))
    }

    /// Writes every synthesized cue as `<pack>-<cue>.wav` when DROIDHUD_EXPORT_SOUNDS names a directory
    /// so the packs can be auditioned. Does nothing otherwise.
    func testExportSoundsWhenAsked() throws {
        guard let dir = ProcessInfo.processInfo.environment["DROIDHUD_EXPORT_SOUNDS"], !dir.isEmpty else { return }
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        for pack in SoundPack.allCases where pack.isSynthesized {
            for cue in HUDSound.allCases {
                let data = try XCTUnwrap(SoundSynth.wav(cue, pack: pack))
                try data.write(to: URL(fileURLWithPath: dir).appendingPathComponent("\(pack.rawValue)-\(cue.rawValue).wav"))
            }
        }
    }

    func testWavHeaderAndDeterminism() throws {
        let data = try XCTUnwrap(SoundSynth.wav(.success, pack: .holo))
        XCTAssertEqual(String(decoding: data[0..<4], as: UTF8.self), "RIFF")
        XCTAssertEqual(String(decoding: data[8..<12], as: UTF8.self), "WAVE")
        XCTAssertEqual(String(decoding: data[36..<40], as: UTF8.self), "data")
        func u32(_ at: Int) -> UInt32 { data[at..<at + 4].enumerated().reduce(0) { $0 | UInt32($1.element) << (8 * UInt32($1.offset)) } }
        XCTAssertEqual(u32(4), UInt32(data.count - 8))
        XCTAssertEqual(u32(24), 44_100)
        XCTAssertEqual(u32(40), UInt32(data.count - 44))
        XCTAssertEqual(SoundSynth.wav(.success, pack: .holo), data)
        XCTAssertNotEqual(SoundSynth.wav(.success, pack: .arcade), data)
    }

    // MARK: Accessibility

    func testSpokenDurations() {
        XCTAssertEqual(HUDAccessibility.spokenDuration(10), "less than a minute")
        XCTAssertEqual(HUDAccessibility.spokenDuration(60), "1 minute")
        XCTAssertEqual(HUDAccessibility.spokenDuration(4 * 60 + 59), "4 minutes")
        XCTAssertEqual(HUDAccessibility.spokenDuration(3900), "1 hour 5 minutes")
        XCTAssertEqual(HUDAccessibility.spokenDuration(7200), "2 hours")
        XCTAssertEqual(HUDAccessibility.spokenDuration(86_400 + 3600 * 3), "1 day 3 hours")
    }

    func testSessionLabelReadsStateFirst() {
        let now = Date()
        var s = DroidSession(id: "s1", title: "Fix login bug", status: .running, state: .running,
                             createdAt: now.addingTimeInterval(-300), updatedAt: now)
        s.repo = "acme/web"; s.branch = "fix-login"; s.pullRequests = ["https://github.com/acme/web/pull/1"]
        let label = HUDAccessibility.sessionLabel(s, now: now, pinned: true)
        XCTAssertEqual(label, "Fix login bug. Running for 5 minutes. acme/web, branch fix-login. 1 pull request. Pinned")
        s.state = .idle
        s.updatedAt = now.addingTimeInterval(-7200)
        XCTAssertTrue(HUDAccessibility.sessionLabel(s, now: now).hasPrefix("Fix login bug. Idle, last active 2 hours ago"))
    }

    func testCounterLabels() {
        XCTAssertEqual(HUDAccessibility.counterLabel(1, state: .needsInput), "1 droid needs you")
        XCTAssertEqual(HUDAccessibility.counterLabel(3, state: .needsInput), "3 droids need you")
        XCTAssertEqual(HUDAccessibility.counterLabel(0, state: .running), "No droids running")
        XCTAssertEqual(Set(DroidState.allCases.map(\.shapeSymbol)).count, DroidState.allCases.count)
    }

    // MARK: Settings

    func testVisualSettingsDecodeOldAndPartialPayloads() throws {
        let empty = try JSONDecoder().decode(VisualSettings.self, from: Data("{}".utf8))
        XCTAssertEqual(empty, VisualSettings())
        let partial = try JSONDecoder().decode(VisualSettings.self, from: Data(#"{"motion":"subtle","soundVolume":4,"soundPack":"arcade","textSize":"nope"}"#.utf8))
        XCTAssertEqual(partial.motion, .subtle)
        XCTAssertEqual(partial.soundVolume, 1)
        XCTAssertEqual(partial.soundPack, .arcade)
        XCTAssertEqual(partial.textSize, .standard)
        let round = try JSONDecoder().decode(VisualSettings.self, from: JSONEncoder().encode(partial))
        XCTAssertEqual(round, partial)
    }

    func testVisualSettingsResolution() {
        var v = VisualSettings()
        XCTAssertEqual(v.effectiveSoundPack(for: .factory), .factory)
        XCTAssertEqual(v.effectiveSoundPack(for: .highContrast), .glass)
        v.soundPack = .arcade
        XCTAssertEqual(v.effectiveSoundPack(for: .factory), .arcade)
        XCTAssertEqual(v.resolve(.factoryLight, systemIncreaseContrast: false), .factoryLight)
        XCTAssertEqual(v.resolve(.factoryLight, systemIncreaseContrast: true).contrastIssues(.increased), [])
        v.contrast = .standard
        XCTAssertEqual(v.resolve(.factoryLight, systemIncreaseContrast: true), .factoryLight)
        XCTAssertTrue(v.wantsShapes(systemDifferentiateWithoutColor: false, theme: .highContrast))
        XCTAssertFalse(v.wantsShapes(systemDifferentiateWithoutColor: false, theme: .factory))
        XCTAssertTrue(v.wantsShapes(systemDifferentiateWithoutColor: true, theme: .factory))
        XCTAssertEqual(v.effectiveMotion(systemReduceMotion: true), .off)
    }
}
