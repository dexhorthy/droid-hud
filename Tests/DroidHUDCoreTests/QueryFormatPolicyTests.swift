import XCTest
@testable import DroidHUDCore

final class QueryAndFormatTests: XCTestCase {
    func droid(_ id: String, _ state: DroidState, title: String = "Fix login", repo: String? = nil, model: String? = nil) -> DroidSession {
        var d = DroidSession(id: id, title: title, status: .idle, state: state, createdAt: Date(timeIntervalSince1970: 0), updatedAt: Date(timeIntervalSince1970: 10))
        d.repo = repo; d.model = model
        return d
    }

    func testQueryParsing() {
        let q = SessionQuery(#"is:running -repo:web "login bug" model:opus"#)
        XCTAssertEqual(q.terms.count, 4)
        XCTAssertEqual(q.terms[1], .init(key: "repo", value: "web", negated: true))
        XCTAssertEqual(q.terms[2].value, "login bug")
        XCTAssertNil(q.terms[2].key)
        XCTAssertEqual(SessionQuery("unknown:thing").terms[0].key, nil)
    }

    func testQueryMatching() {
        let sessions = [droid("1", .running, repo: "acme/web", model: "claude-opus-4-5"),
                        droid("2", .needsInput, title: "Deploy", repo: "acme/api"),
                        droid("3", .idle, title: "Docs")]
        XCTAssertEqual(SessionQuery("is:running").filter(sessions).map(\.id), ["1"])
        XCTAssertEqual(SessionQuery("is:needs").filter(sessions).map(\.id), ["2"])
        XCTAssertEqual(SessionQuery("-is:idle repo:acme").filter(sessions).map(\.id), ["1", "2"])
        XCTAssertEqual(SessionQuery("model:opus").filter(sessions).map(\.id), ["1"])
        XCTAssertEqual(SessionQuery("docs").filter(sessions).map(\.id), ["3"])
        XCTAssertEqual(SessionQuery("is:pinned").filter(sessions, context: .init(pinned: ["3"])).map(\.id), ["3"])
        XCTAssertEqual(SessionQuery("").filter(sessions).count, 3)
    }

    func testSortPinnedFirst() {
        let s = [droid("a", .running), droid("b", .needsInput), droid("c", .idle)]
        XCTAssertEqual(SessionSort.attention.sort(s).map(\.id), ["b", "a", "c"])
        XCTAssertEqual(SessionSort.attention.sort(s, pinned: ["c"]).map(\.id), ["c", "b", "a"])
    }

    func testSessionLookupFollowsMutationsCopiesAndDecoding() throws {
        var snap = HUDSnapshot(sessions: [droid("a", .running), droid("b", .idle)])
        XCTAssertEqual(snap.session("b")?.state, .idle)
        let before = snap
        snap.sessions.insert(droid("c", .needsInput), at: 0)
        snap.sessions[2].title = "Renamed"
        XCTAssertEqual(snap.session("c")?.state, .needsInput)
        XCTAssertEqual(snap.session("b")?.title, "Renamed")
        XCTAssertEqual(before.session("b")?.title, "Fix login", "a copy keeps its own sessions and index")
        XCTAssertNil(before.session("c"))
        XCTAssertNotEqual(before, snap)
        XCTAssertEqual(before, HUDSnapshot(fetchedAt: before.fetchedAt, sessions: before.sessions), "the cache never affects equality")
        let enc = JSONEncoder(); enc.dateEncodingStrategy = .iso8601
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        let decoded = try dec.decode(HUDSnapshot.self, from: enc.encode(snap))
        XCTAssertEqual(decoded.session("b")?.title, "Renamed")
        XCTAssertNil(decoded.session("zzz"))
    }

    func testWorkstreamMapsMatchPerRowLookups() {
        var lead = droid("ws1", .running, title: "Lead")
        lead.role = .orchestrator
        var a1 = droid("a1", .idle); a1.workstreamId = "ws1"
        var a2 = droid("a2", .needsInput); a2.workstreamId = "ws1"
        var ws = DroidWorkstream(id: "ws1", title: "Rollout", status: .running, createdAt: Date(), updatedAt: Date())
        ws.agentIds = ["a1", "a2", "missing"]
        let snap = HUDSnapshot(sessions: [lead, a1, a2], workstreams: [ws])
        XCTAssertEqual(snap.agentsByWorkstream()["ws1"]?.map(\.id), snap.agents(of: ws).map(\.id))
        XCTAssertEqual(snap.workstreamProgress()["ws1"], snap.progress(of: ws))
        XCTAssertEqual(snap.progress(of: ws).label, "1/2 done · 1 waiting")
    }

    func testSessionActivityLabelsAreNeverClocks() {
        let now = Date(timeIntervalSince1970: 4 * 3600)
        var waiting = droid("w", .needsInput)
        waiting.attention = Attention(kind: .permission, since: now.addingTimeInterval(-20).epochMillis)
        XCTAssertEqual(waiting.activityLabel(now: now), "waiting <1m")
        XCTAssertEqual(waiting.shortActivityLabel(now: now), "<1m")
        waiting.attention = Attention(kind: .permission, since: now.addingTimeInterval(-18 * 60).epochMillis)
        XCTAssertEqual(waiting.activityLabel(now: now), "waiting 18m")
        XCTAssertEqual(droid("r", .running).activityLabel(now: now), "running 4h")
        XCTAssertEqual(droid("q", .queued).shortActivityLabel(now: now), "4h")
        XCTAssertEqual(droid("i", .idle).activityLabel(now: now), "updated 3h ago")
        XCTAssertEqual(droid("i", .idle).shortActivityLabel(now: now), "3h ago")
    }

    func testFormatting() {
        XCTAssertEqual(HUDFormat.shortAge(3), "now")
        XCTAssertEqual(HUDFormat.shortAge(42), "42s")
        XCTAssertEqual(HUDFormat.shortAge(3_700), "1h")
        XCTAssertEqual(HUDFormat.duration(725), "12m 05s")
        XCTAssertEqual(HUDFormat.duration(4_320), "1h 12m")
        XCTAssertEqual(HUDFormat.clock(252), "04:12")
        XCTAssertEqual(HUDFormat.clock(3_852), "1:04:12")
        XCTAssertEqual(HUDFormat.since(0), "<1m")
        XCTAssertEqual(HUDFormat.since(59), "<1m")
        XCTAssertEqual(HUDFormat.since(18 * 60), "18m")
        XCTAssertEqual(HUDFormat.since(3 * 3600 + 31), "3h")
        XCTAssertEqual(HUDFormat.compact(950), "950")
        XCTAssertEqual(HUDFormat.compact(12_340), "12k")
        XCTAssertEqual(HUDFormat.compact(1_500), "1.5k")
        XCTAssertEqual(HUDFormat.compact(416_433), "416k")
        XCTAssertEqual(HUDFormat.compact(2_000_000), "2M")
        XCTAssertEqual(HUDFormat.bytes(1_536), "1.5 KB")
        XCTAssertEqual(HUDFormat.model("claude-opus-4-5-20251101"), "opus 4.5")
        XCTAssertEqual(HUDFormat.model("gpt-5.1-codex"), "gpt-5.1-codex")
        XCTAssertEqual(HUDFormat.truncate("hello world", 6), "hello…")
        XCTAssertEqual(HUDFormat.cleanSnippet("<system-reminder>Title:  x</system-reminder>\n y"), "Title: x y")
        XCTAssertEqual(HUDFormat.relative(Date(timeIntervalSince1970: 0), now: Date(timeIntervalSince1970: 300)), "5m ago")
    }

    func testCron() {
        XCTAssertEqual(CronDescriber.describe("0 */2 * * *"), "Every 2 hours")
        XCTAssertEqual(CronDescriber.describe("*/30 * * * *"), "Every 30 minutes")
        XCTAssertEqual(CronDescriber.describe("0 3 * * *"), "Daily at 03:00")
        XCTAssertEqual(CronDescriber.describe("30 9 * * 1-5"), "Weekdays at 09:30")
        XCTAssertEqual(CronDescriber.describe("0 9 * * 1"), "Mondays at 09:00")
        XCTAssertEqual(CronDescriber.describe("15 * * * *"), "Hourly at :15")
        XCTAssertEqual(CronDescriber.describe(nil), "Manual")
        XCTAssertEqual(CronDescriber.describe("0 0 1 1 *"), "0 0 1 1 *")
    }

    func testSparkline() {
        XCTAssertEqual(Sparkline.render([0, 1, 2, 3, 4, 5, 6, 7]), "▁▂▃▄▅▆▇█")
        XCTAssertEqual(Sparkline.render([0, 0]), "▁▁")
        XCTAssertEqual(Sparkline.normalized([1, 2]), [0.5, 1])
    }

    func testHistoryBucketsAndBurn() {
        var h = ActivityHistory(capacity: 3)
        let t0 = Date(timeIntervalSince1970: 10_000)
        for i in 0..<5 {
            h.record(ActivitySample(date: t0.addingTimeInterval(Double(i) * 600), running: i, needsInput: 0, queued: 0, idle: 0, credits: Double(i) * 1_000))
        }
        XCTAssertEqual(h.samples.count, 3)
        let now = t0.addingTimeInterval(2_400)
        XCTAssertEqual(h.buckets(2, window: 1_800, now: now) { Double($0.running) }, [2, 4])
        XCTAssertEqual(h.creditBurnPerHour(window: 3_600, now: now) ?? 0, 6_000, accuracy: 0.01)
    }

    func testThemeHex() {
        let c = RGBA(hex: "#FF8000")!
        XCTAssertEqual(c.r, 1); XCTAssertEqual(c.g, 128.0 / 255, accuracy: 0.0001); XCTAssertEqual(c.b, 0)
        XCTAssertNil(RGBA(hex: "nope"))
        XCTAssertEqual(RGBA(hex: "00000080")!.a, 128.0 / 255, accuracy: 0.0001)
        for t in HUDTheme.all {
            for hex in [t.background, t.panel, t.text, t.accent, t.running, t.needsInput, t.idle, t.queued, t.danger, t.secondaryText]
                + [t.border].compactMap({ $0 }) {
                XCTAssertNotNil(RGBA(hex: hex), "\(t.id) \(hex)")
            }
        }
        XCTAssertEqual(HUDTheme.named("contrast").id, "contrast")
        XCTAssertEqual(HUDTheme.named("phosphor").id, "factory", "retired themes fall back to the closest Factory theme")
        XCTAssertEqual(HUDTheme.named("paper").id, "factory-light")
        XCTAssertEqual(HUDTheme.named("missing").id, "factory")
        XCTAssertEqual(HUDTheme.all.first?.id, HUDTheme.defaultTheme.id)
        // Filled buttons pick dark text on Factory Dark's light accent and white text on Factory Light's ink.
        XCTAssertTrue(RGBA(hex: HUDTheme.factory.accent)!.prefersDarkText)
        XCTAssertFalse(RGBA(hex: HUDTheme.factoryLight.accent)!.prefersDarkText)
        XCTAssertFalse(RGBA(hex: HUDTheme.factory.danger)!.prefersDarkText)
        XCTAssertTrue(HUDTheme.factory.isFlat && HUDTheme.factory.usesUppercaseLabels)
        XCTAssertTrue(HUDTheme.all.allSatisfy { $0.isFlat && !$0.glow && !$0.scanlines })
    }
}

final class PolicyTests: XCTestCase {
    var utc: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "UTC")!; return c }
    func at(_ h: Int, _ m: Int = 0) -> Date { Date(timeIntervalSince1970: TimeInterval(h * 3600 + m * 60)) }

    func testQuietHoursWrapMidnight() {
        let q = QuietHours(enabled: true, startMinute: 22 * 60, endMinute: 7 * 60)
        XCTAssertTrue(q.contains(at(23), calendar: utc))
        XCTAssertTrue(q.contains(at(3), calendar: utc))
        XCTAssertFalse(q.contains(at(12), calendar: utc))
        XCTAssertFalse(q.contains(at(7), calendar: utc))
        XCTAssertFalse(QuietHours(enabled: false).contains(at(23), calendar: utc))
        XCTAssertTrue(QuietHours(enabled: true, startMinute: 9 * 60, endMinute: 17 * 60).contains(at(12), calendar: utc))
    }

    func testPolicy() {
        var s = NotificationSettings()
        let finished = HUDEvent(kind: .sessionFinished, date: at(12), sessionId: "a", title: "t")
        let needs = HUDEvent(kind: .needsInput, date: at(12), sessionId: "a", title: "t")
        let started = HUDEvent(kind: .sessionStarted, date: at(12), sessionId: "a", title: "t")
        XCTAssertEqual(NotificationPolicy.decide(finished, settings: s, muted: [], pinned: [], now: at(12), calendar: utc),
                       NotificationDecision(show: true, sound: .success))
        XCTAssertFalse(NotificationPolicy.decide(started, settings: s, muted: [], pinned: [], now: at(12), calendar: utc).show)
        XCTAssertFalse(NotificationPolicy.decide(finished, settings: s, muted: ["a"], pinned: [], now: at(12), calendar: utc).show)
        s.quietHours = QuietHours(enabled: true, startMinute: 22 * 60, endMinute: 7 * 60)
        XCTAssertFalse(NotificationPolicy.decide(finished, settings: s, muted: [], pinned: [], now: at(23), calendar: utc).show)
        XCTAssertEqual(NotificationPolicy.decide(needs, settings: s, muted: [], pinned: [], now: at(23), calendar: utc),
                       NotificationDecision(show: true, sound: nil))
        s.onlyPinned = true
        XCTAssertFalse(NotificationPolicy.decide(finished, settings: s, muted: [], pinned: [], now: at(12), calendar: utc).show)
        XCTAssertTrue(NotificationPolicy.decide(finished, settings: s, muted: [], pinned: ["a"], now: at(12), calendar: utc).show)
    }

    func testCoalesce() {
        let events = (0..<6).map { HUDEvent(kind: .sessionFinished, date: at(1), sessionId: "\($0)", title: "S\($0)") }
            + [HUDEvent(kind: .needsInput, date: at(1), title: "N")]
        let out = NotificationPolicy.coalesce(events, limit: 3)
        XCTAssertEqual(out.filter { $0.kind == .sessionFinished }.count, 3)
        XCTAssertEqual(out.filter { $0.kind == .sessionFinished }.last?.title, "4 more: droid finished")
        XCTAssertEqual(out.filter { $0.kind == .needsInput }.count, 1)
    }

    func testScheduler() {
        let s = PollScheduler()
        XCTAssertEqual(s.nextDelay(anyActive: true, hudVisible: false, consecutiveFailures: 0), 5)
        XCTAssertEqual(s.nextDelay(anyActive: false, hudVisible: true, consecutiveFailures: 0), 20)
        XCTAssertEqual(s.nextDelay(anyActive: false, hudVisible: false, consecutiveFailures: 0), 60)
        XCTAssertEqual(s.nextDelay(anyActive: true, hudVisible: true, consecutiveFailures: 1, jitter: 0.5), 10)
        XCTAssertEqual(s.nextDelay(anyActive: true, hudVisible: true, consecutiveFailures: 3, jitter: 0.5), 40)
        XCTAssertEqual(s.nextDelay(anyActive: true, hudVisible: true, consecutiveFailures: 20, jitter: 0.5), 300)
        XCTAssertEqual(s.nextDelay(anyActive: true, hudVisible: true, consecutiveFailures: 2, retryAfter: 17), 17)
        let lo = s.nextDelay(anyActive: true, hudVisible: true, consecutiveFailures: 2, jitter: 0)
        let hi = s.nextDelay(anyActive: true, hudVisible: true, consecutiveFailures: 2, jitter: 1)
        XCTAssertEqual(lo, 16, accuracy: 0.001); XCTAssertEqual(hi, 24, accuracy: 0.001)
    }
}

final class LinksConfigExportTests: XCTestCase {
    func testDeepLinksRoundTrip() {
        let links: [DeepLink] = [.toggle, .show, .hide, .dashboard, .refresh, .settings, .session("abc"), .open("abc"),
                                 .reply("abc", text: "ship it & go"), .reply("abc", text: nil), .search("flaky test"),
                                 .filter("is:running"), .demo(true), .demo(nil), .theme("phosphor")]
        for l in links { XCTAssertEqual(DeepLink(url: l.url), l, l.url.absoluteString) }
        XCTAssertNil(DeepLink(url: URL(string: "https://x.com")!))
        XCTAssertNil(DeepLink(url: URL(string: "droidhud://nope")!))
        XCTAssertNil(DeepLink(url: URL(string: "droidhud://session")!))
    }

    func testCredentialResolutionOrder() {
        let env = ["FACTORY_API_KEY": "env-key-aaaaaaaaaaaaaaaa", "FACTORY_API_BASE_URL": "https://staging.example.com"]
        let cfg = HUDConfigFile(apiKey: "cfg-key-aaaaaaaaaaaaaaaa", baseURL: "https://cfg.example.com", orgId: "org9")
        let kc = CredentialResolver.resolve(keychainKey: "kc-key", environment: env, config: cfg)
        XCTAssertEqual(kc?.source, .keychain)
        XCTAssertEqual(kc?.credentials.baseURL.absoluteString, "https://staging.example.com")
        XCTAssertEqual(kc?.credentials.orgId, "org9")
        XCTAssertEqual(CredentialResolver.resolve(keychainKey: "  ", environment: env, config: cfg)?.source, .environment)
        let fromCfg = CredentialResolver.resolve(keychainKey: nil, environment: [:], dotenv: nil, config: cfg)
        XCTAssertEqual(fromCfg?.source, .configFile)
        XCTAssertEqual(fromCfg?.credentials.baseURL.absoluteString, "https://cfg.example.com")
        XCTAssertNil(CredentialResolver.resolve(keychainKey: nil, environment: [:], dotenv: nil, config: nil))
        XCTAssertEqual(CredentialResolver.resolve(keychainKey: "k", environment: [:], dotenv: nil, config: nil)?.credentials.baseURL, APICredentials.defaultBaseURL)
        let dot = DotEnvFile(apiKey: "dot-key-aaaaaaaaaaaaaaaa", baseURL: "https://dot.example.com")
        XCTAssertEqual(CredentialResolver.resolve(keychainKey: nil, environment: env, dotenv: dot, config: cfg)?.source, .environment)
        let fromDot = CredentialResolver.resolve(keychainKey: nil, environment: [:], dotenv: dot, config: cfg)
        XCTAssertEqual(fromDot?.source, .dotenv)
        XCTAssertEqual(fromDot?.credentials.apiKey, "dot-key-aaaaaaaaaaaaaaaa")
        XCTAssertEqual(fromDot?.credentials.baseURL.absoluteString, "https://dot.example.com")
        XCTAssertEqual(CredentialResolver.resolve(keychainKey: nil, environment: [:], dotenv: DotEnvFile(apiKey: " "), config: cfg)?.source, .configFile)
        XCTAssertEqual(CredentialSource.dotenv.label, "~/.env")
    }

    func testDotEnvParsing() {
        let text = """
        # Factory
        OTHER_SECRET=nope

        export FACTORY_API_KEY="fk-quoted-1234 # not a comment"
        FACTORY_API_BASE_URL = https://api.example.com # comment
        """
        let d = DotEnvFile.parse(text)
        XCTAssertEqual(d.apiKey, "fk-quoted-1234 # not a comment")
        XCTAssertEqual(d.baseURL, "https://api.example.com")
        XCTAssertEqual(DotEnvFile.parse("FACTORY_API_KEY='fk-single'\r\n").apiKey, "fk-single")
        XCTAssertEqual(DotEnvFile.parse("export FACTORY_API_KEY=fk-bare").apiKey, "fk-bare")
        XCTAssertEqual(DotEnvFile.parse("#FACTORY_API_KEY=x\nFACTORY_API_KEYS=y\nNOEQUALS").apiKey, nil)
        XCTAssertEqual(DotEnvFile.parse("FACTORY_API_KEY=").apiKey, "")
    }

    func testKeyMaskAndShape() {
        XCTAssertEqual(CredentialResolver.mask("fk-abcdefghijklmnop1234"), "fk-ab…1234")
        XCTAssertEqual(CredentialResolver.mask("short"), "•••••")
        XCTAssertTrue(CredentialResolver.looksLikeAPIKey("fk-abcdefghijklmnopqrstu"))
        XCTAssertFalse(CredentialResolver.looksLikeAPIKey("not a key"))
    }

    func testLinks() {
        XCTAssertEqual(FactoryLinks.session("s1", webBase: "https://app.factory.ai/")?.absoluteString, "https://app.factory.ai/sessions/s1")
    }

    func testExports() throws {
        var d = DroidSession(id: "s1", title: "=cmd, \"quoted\"", status: .running, state: .running,
                             createdAt: Date(timeIntervalSince1970: 0), updatedAt: Date(timeIntervalSince1970: 60))
        d.credits = 1234
        let snap = HUDSnapshot(fetchedAt: Date(timeIntervalSince1970: 120), sessions: [d])
        let csv = SnapshotExporter.csv(snap.sessions)
        XCTAssertTrue(csv.hasPrefix("id,title,state"))
        XCTAssertTrue(csv.contains(#""'=cmd, ""quoted""""#), csv)
        let json = try SnapshotExporter.json(snap)
        XCTAssertTrue(json.contains("\"fetchedAt\" : \"1970-01-01T00:02:00Z\""))
        let back = try { () throws -> HUDSnapshot in
            let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
            return try dec.decode(HUDSnapshot.self, from: Data(json.utf8))
        }()
        XCTAssertEqual(back.sessions.first?.id, "s1")
        let md = SnapshotExporter.markdown(snap, now: Date(timeIntervalSince1970: 120))
        XCTAssertTrue(md.contains("# Droid HUD report"))
        XCTAssertTrue(md.contains("| Running |"))
    }
}
