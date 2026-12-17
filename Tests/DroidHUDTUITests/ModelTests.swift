import DroidHUDCore
import XCTest
@testable import DroidHUDTUI

final class ModelTests: XCTestCase {
    let now = Fixture.now

    func permissionDroid(_ m: TopModel) -> (DroidSession, PermissionRequest)? {
        for s in m.needsQueue(now: now) { if case .permission(let p)? = s.elicitations.first { return (s, p) } }
        return nil
    }

    func askDroid(_ m: TopModel) -> (DroidSession, AskUserRequest)? {
        for s in m.needsQueue(now: now) { if case .askUser(let a)? = s.elicitations.first { return (s, a) } }
        return nil
    }

    func testNavigationAndFocus() async throws {
        var (m, _) = try await Fixture.model()
        XCTAssertEqual(m.focus, .needs)
        let needs = m.ids(for: .needs, now: now)
        XCTAssertEqual(m.selection[.needs], needs.first)
        _ = m.handle(.char("j"), now: now)
        XCTAssertEqual(m.selection[.needs], needs[1])
        _ = m.handle(.char("G"), now: now)
        XCTAssertEqual(m.selection[.needs], needs.last)
        _ = m.handle(.tab, now: now)
        XCTAssertEqual(m.focus, .droids)
        _ = m.handle(.backTab, now: now)
        XCTAssertEqual(m.focus, .needs)
        _ = m.handle(.char("3"), now: now)
        XCTAssertEqual(m.focus, .workstreams)
        XCTAssertEqual(m.handle(.char("q"), now: now), [.quit])
    }

    func testAllowOnceAsksFirstThenSendsProceedOnce() async throws {
        var (m, _) = try await Fixture.model()
        let (s, p) = try XCTUnwrap(permissionDroid(m))
        m.selection[.needs] = s.id
        XCTAssertEqual(m.handle(.char("a"), now: now), [], "nothing is sent before confirming")
        guard case .confirm(let c) = m.mode else { return XCTFail("expected a confirmation") }
        XCTAssertFalse(c.strong)
        XCTAssertEqual(m.handle(.char("y"), now: now), [.write(.answer(sessionId: s.id, requestId: p.requestId, answer: .option("proceed_once")))])
        XCTAssertEqual(m.mode, .normal)
        XCTAssertTrue(m.inFlight.contains(s.id))
    }

    func testCancellingAConfirmationSendsNothing() async throws {
        var (m, _) = try await Fixture.model()
        let (s, _) = try XCTUnwrap(permissionDroid(m))
        m.selection[.needs] = s.id
        _ = m.handle(.char("a"), now: now)
        XCTAssertEqual(m.handle(.escape, now: now), [])
        XCTAssertEqual(m.mode, .normal)
    }

    func testBroadGrantNeedsCapitalY() async throws {
        var (m, _) = try await Fixture.model()
        let (s, p) = try XCTUnwrap(permissionDroid(m))
        m.selection[.needs] = s.id
        _ = m.handle(.enter, now: now)
        guard case .prompt = m.mode else { return XCTFail("Enter opens the prompt") }
        let broad = try XCTUnwrap(p.answerableOptions.firstIndex { $0.isBroadGrant })
        _ = m.handle(.char(Character("\(broad + 1)")), now: now)
        guard case .confirm(let c) = m.mode else { return XCTFail() }
        XCTAssertTrue(c.strong)
        XCTAssertEqual(m.handle(.char("y"), now: now), [], "lowercase y is not enough")
        XCTAssertEqual(m.toast?.kind, .warning)
        let effects = m.handle(.char("Y"), now: now)
        XCTAssertEqual(effects, [.write(.answer(sessionId: s.id, requestId: p.requestId, answer: .option(p.answerableOptions[broad].value)))])
    }

    func testAnsweringAQuestionByNumber() async throws {
        var (m, _) = try await Fixture.model()
        let (s, a) = try XCTUnwrap(askDroid(m))
        m.selection[.needs] = s.id
        _ = m.handle(.enter, now: now)
        _ = m.handle(.char("2"), now: now)
        guard case .confirm(let c) = m.mode else { return XCTFail() }
        let q = a.questions[0]
        let expected = TopWrite.answer(sessionId: s.id, requestId: a.requestId,
                                       answer: .answers([ElicitationAnswerItem(index: q.index, question: q.question, answer: q.options[1])]))
        XCTAssertEqual(c.write, expected)
        // Backing out of the confirmation returns to the prompt rather than dropping it.
        _ = m.handle(.char("n"), now: now)
        guard case .prompt = m.mode else { return XCTFail("n goes back to the prompt") }
    }

    func testTypedAnswer() async throws {
        var (m, _) = try await Fixture.model()
        let (s, _) = try XCTUnwrap(askDroid(m))
        m.selection[.needs] = s.id
        _ = m.handle(.enter, now: now)
        _ = m.handle(.char("t"), now: now)
        for ch in "later" { _ = m.handle(.char(ch), now: now) }
        _ = m.handle(.backspace, now: now)
        _ = m.handle(.enter, now: now)
        guard case .confirm(let c) = m.mode, case .answer(_, _, .answers(let items)) = c.write else { return XCTFail() }
        XCTAssertEqual(items.map(\.answer), ["late"])
    }

    func testMultiQuestionPromptStepsThroughEachQuestion() {
        let req = AskUserRequest(requestId: "r1", questions: [
            AskUserQuestion(index: 0, topic: "A", question: "First?", options: ["x", "y"]),
            AskUserQuestion(index: 1, topic: "B", question: "Pick some", options: ["p", "q", "r"], multiSelect: true),
        ])
        var s = DroidSession(id: "s1", title: "Asker", status: .running, state: .needsInput, createdAt: now, updatedAt: now)
        s.elicitations = [.askUser(req)]
        var m = TopModel()
        m.apply(snapshot: HUDSnapshot(fetchedAt: now, sessions: [s]), events: [], connection: .live, now: now)
        m.mode = .prompt(PromptState(sessionId: "s1", elicitation: .askUser(req)))
        _ = m.handle(.char("2"), now: now)
        guard case .prompt(let p) = m.mode else { return XCTFail() }
        XCTAssertEqual(p.question, 1)
        _ = m.handle(.char("1"), now: now)
        _ = m.handle(.char("3"), now: now)
        _ = m.handle(.enter, now: now)
        guard case .confirm(let c) = m.mode, case .answer(_, _, .answers(let items)) = c.write else { return XCTFail() }
        XCTAssertEqual(items.map(\.answer), ["y", "p, r"])
        XCTAssertEqual(items.map(\.index), [0, 1])
    }

    func testDenyAndDismiss() async throws {
        var (m, _) = try await Fixture.model()
        let (s, p) = try XCTUnwrap(permissionDroid(m))
        m.selection[.needs] = s.id
        _ = m.handle(.char("d"), now: now)
        XCTAssertEqual(m.handle(.enter, now: now), [.write(.answer(sessionId: s.id, requestId: p.requestId, answer: .option("cancel")))])
        let (s2, a) = try XCTUnwrap(askDroid(m))
        m.selection[.needs] = s2.id
        _ = m.handle(.char("d"), now: now)
        XCTAssertEqual(m.handle(.char("y"), now: now), [.write(.answer(sessionId: s2.id, requestId: a.requestId, answer: .cancel))])
    }

    func testReplyFlow() async throws {
        var (m, _) = try await Fixture.model()
        _ = m.handle(.char("2"), now: now)
        let id = try XCTUnwrap(m.selection[.droids])
        _ = m.handle(.char("r"), now: now)
        for ch in "ship it" { _ = m.handle(.char(ch), now: now) }
        XCTAssertEqual(m.mode, .reply(sessionId: id, text: "ship it"))
        _ = m.handle(.ctrl("w"), now: now)
        XCTAssertEqual(m.mode, .reply(sessionId: id, text: "ship "))
        for ch in "it!" { _ = m.handle(.char(ch), now: now) }
        _ = m.handle(.enter, now: now)
        XCTAssertEqual(m.handle(.char("y"), now: now), [.write(.message(sessionId: id, text: "ship it!"))])
    }

    func testInterruptOnlyForActiveDroids() async throws {
        var (m, _) = try await Fixture.model()
        _ = m.handle(.char("2"), now: now)
        let idle = try XCTUnwrap(m.snapshot.sessions.first { $0.state == .idle })
        m.selection[.droids] = idle.id
        XCTAssertEqual(m.handle(.char("i"), now: now), [])
        XCTAssertEqual(m.mode, .normal)
        XCTAssertEqual(m.toast?.kind, .warning)
        let running = try XCTUnwrap(m.snapshot.sessions.first { $0.state == .running })
        m.selection[.droids] = running.id
        _ = m.handle(.char("i"), now: now)
        XCTAssertEqual(m.handle(.char("y"), now: now), [.write(.interrupt(sessionId: running.id))])
    }

    func testFilterNarrowsListsLive() async throws {
        var (m, _) = try await Fixture.model()
        let all = m.droidRows(now: now).compactMap(\.sessionId).count
        _ = m.handle(.char("/"), now: now)
        for ch in "is:running" { _ = m.handle(.char(ch), now: now) }
        let running = m.snapshot.sessions.filter { $0.state == .running }.count
        XCTAssertEqual(m.droidRows(now: now).compactMap(\.sessionId).count, running)
        XCTAssertLessThan(running, all)
        _ = m.handle(.enter, now: now)
        XCTAssertEqual(m.filter, "is:running")
        _ = m.handle(.escape, now: now)
        XCTAssertEqual(m.filter, "")
    }

    func testEnterOnAWorkstreamFiltersToIt() async throws {
        var (m, _) = try await Fixture.model()
        _ = m.handle(.char("3"), now: now)
        let ws = try XCTUnwrap(m.snapshot.workstreams.first { $0.id == m.selection[.workstreams] })
        _ = m.handle(.enter, now: now)
        XCTAssertEqual(m.focus, .droids)
        let ids = Set(m.droidRows(now: now).compactMap(\.sessionId))
        XCTAssertEqual(ids, Set([ws.id] + ws.agentIds).intersection(Set(m.snapshot.sessions.map(\.id))))
    }

    func testGroupingPutsAgentsUnderTheirWorkstream() async throws {
        let (m, _) = try await Fixture.model()
        let rows = m.droidRows(now: now)
        guard let i = rows.firstIndex(where: { if case .workstream(let w) = $0 { return w.title == "Payments v3 rollout" }; return false }),
              case .workstream(let ws) = rows[i] else { return XCTFail() }
        let following = rows[(i + 1)...].prefix { if case .session(_, 1) = $0 { return true }; return false }
        XCTAssertEqual(Set(following.compactMap(\.sessionId)), Set([ws.id] + ws.agentIds))
        var flat = m
        _ = flat.handle(.char("w"), now: now)
        XCTAssertFalse(flat.droidRows(now: now).contains { if case .workstream = $0 { return true }; return false })
    }

    func testThemePickerPreviewsLive() async throws {
        var (m, _) = try await Fixture.model()
        let all = TUIPalette.all
        let start = try XCTUnwrap(all.firstIndex { $0.id == m.palette.id })
        _ = m.handle(.char("t"), now: now)
        _ = m.handle(.char("j"), now: now)
        XCTAssertEqual(m.palette.id, all[start + 1].id)
        _ = m.handle(.enter, now: now)
        XCTAssertEqual(m.mode, .normal)
        _ = m.handle(.char("T"), now: now)
        XCTAssertEqual(m.palette.id, all[(start + 2) % all.count].id)
    }

    func testRefusedWriteExplainsAndPointsToFactory() {
        var m = TopModel()
        m.finished(.message(sessionId: "s", text: "hi"), error: .forbidden("nope"), now: now)
        XCTAssertEqual(m.toast?.kind, .error)
        XCTAssertTrue(m.toast!.text.contains("Sending messages through the API isn't enabled for this account."))
        XCTAssertTrue(m.toast!.text.contains("Press o to open it in Factory."))
        m.finished(.interrupt(sessionId: "s"), error: nil, now: now)
        XCTAssertEqual(m.toast?.text, "■ Interrupted.")
    }

    func testPromptClosesWhenItIsAnsweredElsewhere() async throws {
        var (m, _) = try await Fixture.model()
        let (s, _) = try XCTUnwrap(permissionDroid(m))
        m.selection[.needs] = s.id
        _ = m.handle(.enter, now: now)
        var snap = m.snapshot
        let i = snap.sessions.firstIndex { $0.id == s.id }!
        snap.sessions[i].elicitations = []
        snap.sessions[i].state = .running
        snap.fetchedAt = now.addingTimeInterval(5)
        m.apply(snapshot: snap, events: [], connection: .demo, now: now)
        XCTAssertEqual(m.mode, .normal)
        XCTAssertEqual(m.toast?.text, "That prompt is no longer pending.")
    }

    func testFailedRefreshKeepsTheLastGoodData() async throws {
        var (m, _) = try await Fixture.model()
        let count = m.snapshot.sessions.count
        m.apply(snapshot: .empty, events: [], connection: .degraded("boom"), error: "boom", now: now)
        XCTAssertEqual(m.snapshot.sessions.count, count)
        XCTAssertEqual(m.connection, .degraded("boom"))
    }

    /// The writes the model produces go through the real client to the documented endpoints,
    /// served here by the demo world, and the droid stops waiting.
    func testWritesRoundTripThroughTheClient() async throws {
        var (m, client) = try await Fixture.model()
        let (s, _) = try XCTUnwrap(permissionDroid(m))
        m.selection[.needs] = s.id
        _ = m.handle(.char("a"), now: now)
        guard case .write(.answer(let id, let rid, let answer))? = m.handle(.char("y"), now: now).first else { return XCTFail() }
        _ = try await client.answer(session: id, requestId: rid, with: answer)
        let snap = try await SnapshotLoader(client: client).load(includeFleet: false, previous: m.snapshot, now: now.addingTimeInterval(1))
        XCTAssertFalse(snap.session(s.id)!.needsInput)
    }
}
