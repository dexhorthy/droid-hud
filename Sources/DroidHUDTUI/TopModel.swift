import DroidHUDCore
import Foundation

/// The panes of `droidhud top`, in Tab order.
public enum TopPane: String, CaseIterable, Sendable {
    case needs, droids, workstreams, events

    public var title: String {
        switch self {
        case .needs: return "NEEDS YOU"
        case .droids: return "DROIDS"
        case .workstreams: return "WORKSTREAMS"
        case .events: return "EVENTS"
        }
    }
}

/// A write the user asked for, waiting on their confirmation. Each maps to one documented endpoint.
public enum TopWrite: Hashable, Sendable {
    case answer(sessionId: String, requestId: String, answer: ElicitationAnswer)
    case message(sessionId: String, text: String)
    case interrupt(sessionId: String)

    public var sessionId: String {
        switch self {
        case .answer(let id, _, _), .message(let id, _), .interrupt(let id): return id
        }
    }

    public var action: WriteAction {
        switch self {
        case .answer: return .answerPrompt
        case .message: return .sendMessage
        case .interrupt: return .interrupt
        }
    }
}

public struct ConfirmState: Hashable, Sendable {
    public var write: TopWrite
    public var title: String
    public var detail: [String]
    /// Broad grants (auto-run and similar) need a capital Y, so a stray keypress can't send them.
    public var strong: Bool
    public var returnTo: TopMode
    public init(write: TopWrite, title: String, detail: [String], strong: Bool = false, returnTo: TopMode = .normal) {
        self.write = write; self.title = title; self.detail = detail; self.strong = strong; self.returnTo = returnTo
    }
}

/// Answering a droid's prompt from the terminal.
public struct PromptState: Hashable, Sendable {
    public var sessionId: String
    public var elicitation: Elicitation
    public var question = 0
    public var answers: [Int: String] = [:]
    public var picked: Set<Int> = []
    public var typing: String?
    public init(sessionId: String, elicitation: Elicitation) { self.sessionId = sessionId; self.elicitation = elicitation }
}

/// Searching session messages (POST /api/v0/sessions/search).
public struct SearchState: Hashable, Sendable {
    public var query: String
    public var editing = true
    public var loading = false
    /// nil until a search comes back.
    public var results: [SearchSessionResult]?
    public var error: String?
    public var index = 0
    public init(query: String = "") { self.query = query }
}

public indirect enum TopMode: Hashable, Sendable {
    case normal
    case filter(String)
    case reply(sessionId: String, text: String)
    case confirm(ConfirmState)
    case prompt(PromptState)
    case detail(String)
    case help
    case themes(Int)
    case search(SearchState)
}

public struct Toast: Hashable, Sendable {
    public enum Kind: Hashable, Sendable { case info, success, warning, error }
    public var text: String
    public var kind: Kind
    public var expires: Date
    public init(_ text: String, _ kind: Kind = .info, expires: Date) { self.text = text; self.kind = kind; self.expires = expires }
}

/// What the run loop should do after a key.
public enum TopEffect: Hashable, Sendable {
    case quit
    case refresh
    case write(TopWrite)
    case loadMessages(String)
    case open(URL)
    case setPaused(Bool)
    case search(String)
}

/// One line of the droids table: a session, or a workstream heading above its agents.
public enum DroidRow: Hashable, Sendable {
    case workstream(DroidWorkstream)
    case session(DroidSession, depth: Int)

    public var sessionId: String? {
        if case .session(let s, _) = self { return s.id }
        return nil
    }
}

/// Everything `droidhud top` shows, and the pure logic that changes it. The run loop owns one
/// of these, feeds it snapshots and keys, and carries out the effects it returns.
public struct TopModel: Sendable {
    public var snapshot: HUDSnapshot = .empty
    public var hasData = false
    public var history = ActivityHistory(capacity: 1440)
    public var events: [HUDEvent] = []
    public var connection: ConnectionState = .connecting
    public var lastUpdated: Date?
    public var lastError: String?
    public var isDemo: Bool

    public var mode: TopMode = .normal
    public var focus: TopPane = .needs
    public var zoomed = false
    public var filter = ""
    public var sort: SessionSort = .attention
    public var groupByWorkstream = true
    public var showIdle = true
    public var paused = false
    public var palette: TUIPalette
    public var colorMode: ColorMode

    public var selection: [TopPane: String] = [:]
    public var scroll: [TopPane: Int] = [:]
    public var toast: Toast?
    public var messages: [String: [SessionMessage]] = [:]
    /// Per-droid credits over the last snapshots, for the burn sparkline in the droids table.
    public var creditTrail: [String: [Double]] = [:]
    public var inFlight: Set<String> = []
    public var stallAfter: TimeInterval = 20 * 60
    /// Droids waiting on you in the last snapshot. Each fresh snapshot that adds one bumps
    /// `alertCount`, which the run loop turns into a bell when `--bell` is on.
    public var waitingIds: Set<String> = []
    public var alertCount = 0

    public init(palette: TUIPalette = .named(HUDTheme.defaultTheme.id), colorMode: ColorMode = .truecolor, isDemo: Bool = false) {
        self.palette = palette
        self.colorMode = colorMode
        self.isDemo = isDemo
    }

    // MARK: Data

    public mutating func apply(snapshot: HUDSnapshot, events new: [HUDEvent], connection: ConnectionState,
                               history: ActivityHistory? = nil, error: String? = nil, now: Date = Date()) {
        self.connection = connection
        lastError = error
        // A failed refresh carries the last good snapshot (or an empty one before the first success).
        guard snapshot.fetchedAt != HUDSnapshot.empty.fetchedAt else { return }
        if hasData && snapshot.fetchedAt == lastUpdated && new.isEmpty { return }
        self.snapshot = snapshot
        let waiting = Set(snapshot.waitingQueue(now: now).map(\.id))
        // Replayed history (demo warm-up) and the first load are not news.
        if hasData && abs(now.timeIntervalSince(snapshot.fetchedAt)) < 30 {
            alertCount += waiting.subtracting(waitingIds).count
        }
        waitingIds = waiting
        hasData = true
        if let history { self.history = history } else { self.history.record(ActivitySample(snapshot: snapshot)) }
        if !new.isEmpty { events = Array((new.reversed() + events).prefix(200)) }
        lastUpdated = snapshot.fetchedAt
        for s in snapshot.sessions {
            var trail = creditTrail[s.id] ?? []
            if let c = s.credits, trail.last != c { trail.append(c) }
            creditTrail[s.id] = Array(trail.suffix(16))
        }
        let live = Set(snapshot.sessions.map(\.id))
        creditTrail = creditTrail.filter { live.contains($0.key) }
        clampSelections(now: now)
        if case .prompt(let p) = mode, snapshot.session(p.sessionId)?.elicitations.contains(where: { $0.requestId == p.elicitation.requestId }) != true {
            mode = .normal
            showToast("That prompt is no longer pending.", .info, now: now)
        }
    }

    /// Terminal window title: what needs you, so a background tab still tells you.
    public var windowTitle: String {
        guard hasData else { return "droidhud top" }
        let running = snapshot.sessions.filter { $0.state == .running }.count
        if !waitingIds.isEmpty { return "◆ \(waitingIds.count) need you · \(running) running · droidhud" }
        return "\(running) running · droidhud"
    }

    public mutating func showToast(_ text: String, _ kind: Toast.Kind = .info, now: Date = Date(), seconds: TimeInterval = 5) {
        toast = Toast(text, kind, expires: now.addingTimeInterval(seconds))
    }

    // MARK: Derived lists

    var queryContext: SessionQuery.Context {
        var ctx = SessionQuery.Context(workstreamTitles: Dictionary(snapshot.workstreams.map { ($0.id, $0.title) }, uniquingKeysWith: { a, _ in a }))
        ctx.stallAfter = stallAfter
        return ctx
    }

    public func filtered(now: Date = Date()) -> [DroidSession] {
        var ctx = queryContext
        ctx.now = now
        return SessionQuery(filter).filter(snapshot.sessions, context: ctx).filter { $0.state != .archived }
    }

    public func needsQueue(now: Date = Date()) -> [DroidSession] {
        let visible = Set(filtered(now: now).map(\.id))
        return snapshot.waitingQueue(now: now).filter { visible.contains($0.id) }
    }

    /// The droids table, grouped under workstreams when grouping is on.
    public func droidRows(now: Date = Date()) -> [DroidRow] {
        var list = filtered(now: now)
        if !showIdle { list = list.filter { $0.state != .idle } }
        list = sort.sort(list)
        guard groupByWorkstream, !snapshot.workstreams.isEmpty else { return list.map { .session($0, depth: 0) } }
        var rows: [DroidRow] = []
        var used = Set<String>()
        let wsIds = Set(snapshot.workstreams.map(\.id))
        let standalone = list.filter { $0.workstreamId == nil && !wsIds.contains($0.id) }
        for s in standalone where s.state != .idle { rows.append(.session(s, depth: 0)); used.insert(s.id) }
        for ws in snapshot.workstreams {
            let members = list.filter { $0.id == ws.id || $0.workstreamId == ws.id }
            guard !members.isEmpty else { continue }
            rows.append(.workstream(ws))
            let orchestrator = members.filter { $0.id == ws.id }
            for s in orchestrator + members.filter({ $0.id != ws.id }) { rows.append(.session(s, depth: 1)); used.insert(s.id) }
        }
        for s in standalone where !used.contains(s.id) { rows.append(.session(s, depth: 0)) }
        return rows
    }

    public func ids(for pane: TopPane, now: Date = Date()) -> [String] {
        switch pane {
        case .needs: return needsQueue(now: now).map(\.id)
        case .droids: return droidRows(now: now).compactMap(\.sessionId)
        case .workstreams: return snapshot.workstreams.map(\.id)
        case .events: return events.map { $0.id.uuidString }
        }
    }

    /// The droid the keys act on: the selection in the focused pane, or in Needs You.
    public func selectedSession(now: Date = Date()) -> DroidSession? {
        switch focus {
        case .needs, .droids:
            return selection[focus].flatMap { snapshot.session($0) }
        case .workstreams:
            return selection[.workstreams].flatMap { snapshot.session($0) }
        case .events:
            let e = selection[.events].flatMap { id in events.first { $0.id.uuidString == id } }
            return e?.sessionId.flatMap { snapshot.session($0) }
        }
    }

    mutating func clampSelections(now: Date = Date()) {
        for pane in TopPane.allCases {
            let ids = self.ids(for: pane, now: now)
            if let cur = selection[pane], ids.contains(cur) { continue }
            selection[pane] = ids.first
        }
        if focus == .needs && ids(for: .needs, now: now).isEmpty && hasData { focus = .droids }
    }

    // MARK: Keys

    public mutating func handle(_ key: Key, now: Date = Date()) -> [TopEffect] {
        if let t = toast, t.expires <= now { toast = nil }
        switch mode {
        case .normal: return handleNormal(key, now: now)
        case .filter(let text): return handleFilter(key, text: text, now: now)
        case .reply(let id, let text): return handleReply(key, id: id, text: text, now: now)
        case .confirm(let c): return handleConfirm(key, c, now: now)
        case .prompt(let p): return handlePrompt(key, p, now: now)
        case .detail(let id): return handleDetail(key, id: id, now: now)
        case .help:
            mode = .normal
            return []
        case .themes(let i): return handleThemes(key, index: i)
        case .search(let s): return handleSearch(key, s, now: now)
        }
    }

    mutating func handleSearch(_ key: Key, _ state: SearchState, now: Date) -> [TopEffect] {
        var s = state
        if s.editing {
            switch key {
            case .escape: mode = .normal; return []
            case .enter:
                let q = s.query.trimmingCharacters(in: .whitespaces)
                guard !q.isEmpty else { return [] }
                s.query = q; s.editing = false; s.loading = true; s.results = nil; s.error = nil; s.index = 0
                mode = .search(s)
                return [.search(q)]
            default:
                if let next = Self.edit(s.query, key) { s.query = String(next.prefix(200)) }
                mode = .search(s)
                return []
            }
        }
        let results = s.results ?? []
        switch key {
        case .escape, .char("q"): mode = .normal
        case .char("f"), .char("/"): s.editing = true; mode = .search(s)
        case .char("j"), .down: s.index = min(max(0, results.count - 1), s.index + 1); mode = .search(s)
        case .char("k"), .up: s.index = max(0, s.index - 1); mode = .search(s)
        case .enter, .char("v"):
            guard let hit = results[safe: s.index] else { return [] }
            if snapshot.session(hit.sessionId) != nil {
                mode = .detail(hit.sessionId)
                return [.loadMessages(hit.sessionId)]
            }
            return openInFactory(hit.sessionId, why: "That session isn't in the current list", now: now)
        case .char("o"):
            guard let hit = results[safe: s.index] else { return [] }
            return openInFactory(hit.sessionId, why: nil, now: now)
        default: break
        }
        return []
    }

    mutating func openInFactory(_ id: String, why: String?, now: Date) -> [TopEffect] {
        guard let url = FactoryLinks.session(id) else { return [] }
        showToast((why.map { $0 + ". " } ?? "") + "Opening \(url.absoluteString)", now: now, seconds: 4)
        return [.open(url)]
    }

    /// Results for the search the user is looking at; stale ones (an older query) are dropped.
    public mutating func searchFinished(query: String, results: [SearchSessionResult], error: String?) {
        guard case .search(var s) = mode, s.loading, s.query == query else { return }
        s.loading = false
        s.results = error == nil ? results : nil
        s.error = error
        s.index = 0
        mode = .search(s)
    }

    /// A click or wheel turn over `target` (from the frame on screen). Clicking a row focuses
    /// and selects it; clicking the selected row again acts like Enter. Modals ignore the mouse.
    public mutating func handleMouse(_ m: Mouse, target: HitTarget?, now: Date = Date()) -> [TopEffect] {
        if let t = toast, t.expires <= now { toast = nil }
        guard case .normal = mode, let target else { return [] }
        let pane: TopPane
        switch target { case .pane(let p), .row(let p, _): pane = p }
        switch m.action {
        case .wheelUp, .wheelDown:
            focus = pane
            move(m.action == .wheelUp ? -3 : 3, now: now)
        case .press where m.button == 0:
            if case .row(_, let id) = target, focus == pane, selection[pane] == id { return handleNormal(.enter, now: now) }
            focus = pane
            if case .row(_, let id) = target { selection[pane] = id }
        default: break
        }
        return []
    }

    mutating func move(_ delta: Int, now: Date) {
        let ids = self.ids(for: focus, now: now)
        selection[focus] = ListNavigation.move(in: ids, from: selection[focus], by: delta)
    }

    mutating func handleNormal(_ key: Key, now: Date) -> [TopEffect] {
        switch key {
        case .char("q"), .ctrl("c"): return [.quit]
        case .char("j"), .down: move(1, now: now)
        case .char("k"), .up: move(-1, now: now)
        case .pageDown, .ctrl("d"): move(10, now: now)
        case .pageUp, .ctrl("u"): move(-10, now: now)
        case .char("g"), .home: selection[focus] = ids(for: focus, now: now).first
        case .char("G"), .end: selection[focus] = ids(for: focus, now: now).last
        case .tab, .char("l"), .right: cycleFocus(1)
        case .backTab, .char("h"), .left: cycleFocus(-1)
        case .char("1"): focus = .needs
        case .char("2"): focus = .droids
        case .char("3"): focus = .workstreams
        case .char("4"): focus = .events
        case .char("z"): zoomed.toggle()
        case .char("/"): mode = .filter(filter)
        case .char("?"): mode = .help
        case .char("s"):
            let all = SessionSort.allCases
            sort = all[(all.firstIndex(of: sort)! + 1) % all.count]
            showToast("Sort: \(sort.label)", now: now, seconds: 2)
        case .char("w"):
            groupByWorkstream.toggle()
            showToast(groupByWorkstream ? "Grouped by workstream" : "Flat list", now: now, seconds: 2)
        case .char("."):
            showIdle.toggle()
            showToast(showIdle ? "Showing idle droids" : "Hiding idle droids", now: now, seconds: 2)
        case .char("t"):
            mode = .themes(TUIPalette.all.firstIndex { $0.id == palette.id } ?? 0)
        case .char("T"):
            let all = TUIPalette.all
            palette = all[((all.firstIndex { $0.id == palette.id } ?? 0) + 1) % all.count]
            showToast("Theme: \(palette.name)", now: now, seconds: 2)
        case .char("p"), .char(" "):
            paused.toggle()
            showToast(paused ? "Paused. Press p to resume." : "Resumed", now: now, seconds: 3)
            return [.setPaused(paused)] + (paused ? [] : [.refresh])
        case .char("R"), .ctrl("r"):
            showToast("Refreshing…", now: now, seconds: 1.5)
            return [.refresh]
        case .char("n"):
            if let next = snapshot.nextNeedingSession(after: selection[.needs], now: now), needsQueue(now: now).contains(where: { $0.id == next.id }) {
                focus = .needs
                selection[.needs] = next.id
            } else {
                showToast("Nobody is waiting on you.", .success, now: now, seconds: 2)
            }
        case .escape:
            if zoomed { zoomed = false } else if !filter.isEmpty { filter = ""; clampSelections(now: now) }
        case .enter:
            if focus == .workstreams, let id = selection[.workstreams] {
                filter = "ws:" + String(id.prefix(8))
                focus = .droids
                clampSelections(now: now)
                showToast("Showing one workstream. Esc clears the filter.", now: now, seconds: 3)
                return []
            }
            guard let s = selectedSession(now: now) else { return [] }
            if s.needsInput, let e = s.elicitations.first {
                mode = .prompt(PromptState(sessionId: s.id, elicitation: e))
            } else {
                mode = .detail(s.id)
                return [.loadMessages(s.id)]
            }
        case .char("v"):
            guard let s = selectedSession(now: now) else { return [] }
            mode = .detail(s.id)
            return [.loadMessages(s.id)]
        case .char("f"): mode = .search(SearchState())
        case .char("a"): return allowOnce(now: now)
        case .char("d"), .char("x"): return deny(now: now)
        case .char("r"):
            guard let s = selectedSession(now: now) else { return [] }
            mode = .reply(sessionId: s.id, text: "")
        case .char("i"): return interrupt(now: now)
        case .char("o"):
            guard let s = selectedSession(now: now), let url = FactoryLinks.session(s.id) else { return [] }
            showToast("Opening \(url.absoluteString)", now: now, seconds: 4)
            return [.open(url)]
        default: break
        }
        return []
    }

    mutating func cycleFocus(_ delta: Int) {
        let panes = TopPane.allCases
        focus = panes[(panes.firstIndex(of: focus)! + delta + panes.count) % panes.count]
    }

    mutating func allowOnce(now: Date, returnTo: TopMode = .normal) -> [TopEffect] {
        guard let s = selectedSession(now: now) else { return [] }
        guard case .permission(let p)? = s.elicitations.first(where: { $0.kind == .permission }) else {
            if s.needsInput, let e = s.elicitations.first { mode = .prompt(PromptState(sessionId: s.id, elicitation: e)) }
            else { showToast("\(TextWidth.truncate(s.title, 40)) has no permission prompt.", .warning, now: now, seconds: 3) }
            return []
        }
        guard let option = p.allowOnceOption else {
            showToast("This prompt can only be answered in Factory. Press o to open it.", .warning, now: now)
            return []
        }
        mode = .confirm(confirmation(for: option, p, s, returnTo: returnTo))
        return []
    }

    func confirmation(for option: PermissionOption, _ p: PermissionRequest, _ s: DroidSession, returnTo: TopMode) -> ConfirmState {
        var detail = p.toolUses.map { $0.summary + ($0.impactLevel.map { "  [\($0) impact]" } ?? "") }
        if option.isBroadGrant { detail.append("This lets the droid run similar actions without asking again.") }
        return ConfirmState(write: .answer(sessionId: s.id, requestId: p.requestId, answer: .option(option.value)),
                            title: "\(option.label) for “\(s.title)”?", detail: detail, strong: option.isBroadGrant, returnTo: returnTo)
    }

    mutating func deny(now: Date) -> [TopEffect] {
        guard let s = selectedSession(now: now), let e = s.elicitations.first else {
            showToast("Nothing to deny: that droid isn't waiting on a prompt.", .warning, now: now, seconds: 3)
            return []
        }
        let answer: ElicitationAnswer
        let title: String
        switch e {
        case .permission: answer = .option("cancel"); title = "Deny “\(e.headline)”?"
        case .askUser: answer = .cancel; title = "Dismiss the question from “\(s.title)”?"
        case .unknown:
            showToast("This prompt can only be answered in Factory. Press o to open it.", .warning, now: now)
            return []
        }
        mode = .confirm(ConfirmState(write: .answer(sessionId: s.id, requestId: e.requestId, answer: answer), title: title,
                                     detail: [s.title]))
        return []
    }

    mutating func interrupt(now: Date) -> [TopEffect] {
        guard let s = selectedSession(now: now) else { return [] }
        guard s.isActive else {
            showToast("\(TextWidth.truncate(s.title, 40)) isn't running.", .warning, now: now, seconds: 3)
            return []
        }
        mode = .confirm(ConfirmState(write: .interrupt(sessionId: s.id), title: "Interrupt “\(s.title)”?",
                                     detail: ["The droid stops its current turn. You can reply to start it again."]))
        return []
    }

    mutating func handleFilter(_ key: Key, text: String, now: Date) -> [TopEffect] {
        switch key {
        case .enter: filter = text; mode = .normal
        case .escape: filter = ""; mode = .normal
        default:
            guard let next = Self.edit(text, key) else { return [] }
            filter = next
            mode = .filter(next)
        }
        clampSelections(now: now)
        return []
    }

    mutating func handleReply(_ key: Key, id: String, text: String, now: Date) -> [TopEffect] {
        switch key {
        case .escape: mode = .normal
        case .enter:
            let t = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !t.isEmpty else { mode = .normal; return [] }
            let title = snapshot.session(id)?.title ?? String(id.prefix(8))
            mode = .confirm(ConfirmState(write: .message(sessionId: id, text: t), title: "Send to “\(title)”?", detail: ["“\(t)”"]))
        default:
            if let next = Self.edit(text, key) { mode = .reply(sessionId: id, text: next) }
        }
        return []
    }

    /// Basic line editing: type, Backspace, Ctrl-U clears, Ctrl-W deletes a word. Nil for keys it ignores.
    static func edit(_ text: String, _ key: Key) -> String? {
        switch key {
        case .char(let c): return text + String(c)
        case .backspace: return String(text.dropLast())
        case .ctrl("u"): return ""
        case .ctrl("w"):
            var t = text
            while t.last == " " { t.removeLast() }
            while let l = t.last, l != " " { t.removeLast() }
            return t
        default: return nil
        }
    }

    mutating func handleConfirm(_ key: Key, _ c: ConfirmState, now: Date) -> [TopEffect] {
        let yes: Bool
        switch key {
        case .char("Y"): yes = true
        case .char("y"), .enter: yes = !c.strong
        case .char("n"), .char("N"), .escape, .char("q"):
            mode = c.returnTo
            return []
        default: return []
        }
        guard yes else {
            showToast("This grants more than one request. Press Y (capital) to confirm.", .warning, now: now, seconds: 3)
            return []
        }
        mode = .normal
        inFlight.insert(c.write.sessionId)
        return [.write(c.write)]
    }

    mutating func handlePrompt(_ key: Key, _ state: PromptState, now: Date) -> [TopEffect] {
        var p = state
        guard let session = snapshot.session(p.sessionId) else { mode = .normal; return [] }
        if let typing = p.typing {
            switch key {
            case .escape: p.typing = nil
            case .enter:
                let t = typing.trimmingCharacters(in: .whitespaces)
                p.typing = nil
                if !t.isEmpty { return advance(&p, answer: t, session: session) }
            default: if let next = Self.edit(typing, key) { p.typing = next }
            }
            mode = .prompt(p)
            return []
        }
        switch key {
        case .escape, .char("q"): mode = .normal; return []
        case .char("o"):
            guard let url = FactoryLinks.session(p.sessionId) else { return [] }
            return [.open(url)]
        case .char("d"), .char("x"):
            mode = .normal
            selection[focus] = p.sessionId
            let effects = deny(now: now)
            if case .confirm(var c) = mode { c.returnTo = .prompt(p); mode = .confirm(c) }
            return effects
        default: break
        }
        switch p.elicitation {
        case .permission(let req):
            let options = req.answerableOptions
            if case .char(let ch) = key, let n = ch.wholeNumberValue, n >= 1, n <= options.count {
                mode = .confirm(confirmation(for: options[n - 1], req, session, returnTo: .prompt(p)))
                return []
            }
            if key == .char("a") || key == .enter, let once = req.allowOnceOption {
                mode = .confirm(confirmation(for: once, req, session, returnTo: .prompt(p)))
                return []
            }
        case .askUser(let req):
            guard req.questions.indices.contains(p.question) else { return [] }
            let q = req.questions[p.question]
            if case .char(let ch) = key, let n = ch.wholeNumberValue, n >= 1, n <= q.options.count {
                if q.multiSelect == true {
                    if p.picked.contains(n - 1) { p.picked.remove(n - 1) } else { p.picked.insert(n - 1) }
                } else {
                    return advance(&p, answer: q.options[n - 1], session: session)
                }
            } else if key == .char("t") || key == .char("e") {
                p.typing = ""
            } else if key == .enter, q.multiSelect == true, !p.picked.isEmpty {
                let answer = p.picked.sorted().map { q.options[$0] }.joined(separator: ", ")
                return advance(&p, answer: answer, session: session)
            } else if key == .backspace || key == .left, p.question > 0 {
                p.question -= 1
                p.picked = []
            }
        case .unknown:
            break
        }
        mode = .prompt(p)
        return []
    }

    /// Records an answer to the current question and moves on, or asks to confirm once all are answered.
    mutating func advance(_ p: inout PromptState, answer: String, session: DroidSession) -> [TopEffect] {
        guard case .askUser(let req) = p.elicitation else { return [] }
        let q = req.questions[p.question]
        p.answers[q.index] = answer
        p.picked = []
        if p.question + 1 < req.questions.count {
            p.question += 1
            mode = .prompt(p)
            return []
        }
        let items = req.questions.map { ElicitationAnswerItem(index: $0.index, question: $0.question, answer: p.answers[$0.index] ?? "") }
        mode = .confirm(ConfirmState(write: .answer(sessionId: p.sessionId, requestId: req.requestId, answer: .answers(items)),
                                     title: "Answer “\(session.title)”?",
                                     detail: items.map { "\(TextWidth.truncate($0.question, 48)) → \($0.answer)" }, returnTo: .prompt(p)))
        return []
    }

    mutating func handleDetail(_ key: Key, id: String, now: Date) -> [TopEffect] {
        switch key {
        case .escape, .char("q"), .enter: mode = .normal
        case .char("r"): mode = .reply(sessionId: id, text: "")
        case .char("o"):
            if let url = FactoryLinks.session(id) { return [.open(url)] }
        case .char("i"):
            mode = .normal
            selection[focus] = id
            return interrupt(now: now)
        case .char("a"):
            mode = .normal
            selection[focus] = id
            return allowOnce(now: now)
        default: break
        }
        return []
    }

    mutating func handleThemes(_ key: Key, index: Int) -> [TopEffect] {
        let all = TUIPalette.all
        switch key {
        case .char("j"), .down: let i = min(all.count - 1, index + 1); palette = all[i]; mode = .themes(i)
        case .char("k"), .up: let i = max(0, index - 1); palette = all[i]; mode = .themes(i)
        case .char(let c) where c.wholeNumberValue.map { (1...all.count).contains($0) } == true:
            let i = c.wholeNumberValue! - 1; palette = all[i]; mode = .themes(i)
        case .enter, .escape, .char("t"), .char("q"): mode = .normal
        default: break
        }
        return []
    }

    // MARK: Write results

    public mutating func finished(_ write: TopWrite, error: APIError?, now: Date = Date()) {
        inFlight.remove(write.sessionId)
        guard let error else {
            let msg: String
            switch write {
            case .answer(_, _, let a):
                if case .option(let v, _) = a { msg = v == "cancel" ? "✗ Denied." : "✓ Allowed." }
                else if case .cancel = a { msg = "✗ Dismissed." } else { msg = "✓ Answered." }
            case .message: msg = "✓ Sent."
            case .interrupt: msg = "■ Interrupted."
            }
            showToast(msg, .success, now: now, seconds: 3)
            return
        }
        let failure = WriteFailure(error)
        var text = failure.message(for: write.action)
            .replacingOccurrences(of: " Opening it in Factory instead.", with: "")
            .replacingOccurrences(of: " Opening it in Factory.", with: "")
        if failure.shouldOpenInFactory { text += " Press o to open it in Factory." }
        showToast(text, .error, now: now, seconds: 10)
    }
}
