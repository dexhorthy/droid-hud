import DroidHUDCore
import DroidHUDTUI
import Foundation
#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif

// droidhud — the Droid HUD in your terminal. Shares the core with the macOS app.

let usage = """
droidhud — a heads-up display for your Factory droids

USAGE
  droidhud [status] [filter…]        Snapshot of every droid (default)
  droidhud top [filter…]             Full-screen live dashboard: answer, reply and interrupt from the keyboard
  droidhud watch [filter…]           Live, auto-refreshing HUD with an event feed
  droidhud needs                     Droids waiting on you, longest wait first, with their prompts
  droidhud workstreams               Workstreams and their agents
  droidhud show <id>                 One session in detail, with recent messages
  droidhud search <query>            Search across session messages
  droidhud reply <id> <text…>        Send a message to a session
  droidhud approve <id> [option]     Answer a permission prompt (default: proceed_once)
  droidhud deny <id>                 Deny a permission prompt / dismiss a question
  droidhud answer <id> <text…>       Answer a droid's question
  droidhud interrupt <id>            Stop a running droid
  droidhud automations               Automations, schedules and recent runs
  droidhud computers                 Computers and their health
  droidhud stats                     Fleet statistics
  droidhud export [json|csv|md]      Export a snapshot to stdout
  droidhud whoami                    Show the key's identity and API health
  droidhud doctor                    Check the key, connectivity and API access
  droidhud digest [hours]            What happened today (or in the last N hours)
  droidhud prs [filter…]             Pull requests your droids opened, newest first
  droidhud repos                     Droids, credits and PRs per repository
  droidhud open <id>                 Open a session in Factory (prints the link)
\(coverageUsage)
  droidhud version                   Print the version
  droidhud update [--pre]            Check GitHub for a newer release (no key needed)

OPTIONS
  --demo            Use the built-in simulated account (no key needed)
  --no-color        Disable ANSI colors
  --subagents       Include subagent sessions
  --limit N         Max sessions to fetch (default 150)
  --interval S      Refresh interval for watch (default: adaptive)
  --stall M         watch: flag running droids quiet for M minutes (default 20, 0 = off)
  --budget N        watch: alert once today's credits reach N
  --remind M        watch: remind once a droid has waited on you M minutes (default 15, 0 = off)
  --json            status, needs, prs, repos, update and the commands above: print JSON
  --theme NAME      top: a theme id such as factory, midnight, phosphor, tron or paper (t lists them all)
  --color MODE      top: truecolor, 256 or none (default: detected from the terminal)
  --bell            top: ring the terminal bell when a droid starts waiting on you
  --no-mouse        top: leave the mouse to the terminal (clicks and the wheel select rows by default)
  --once            top: print one frame and exit (works in pipes and CI)
  --size WxH        top --once: frame size (default: the terminal's, or 120x40)

The API key comes from FACTORY_API_KEY, ~/.env or ~/.config/droid-hud/config.json.
Filters use the HUD query language, e.g. `droidhud status is:running repo:web -is:idle`.
"""

struct Options {
    var demo = false
    var color = isatty(STDOUT_FILENO) != 0 && ProcessInfo.processInfo.environment["NO_COLOR"] == nil
    var subagents = false
    var limit = 150
    var interval: Double?
    var stallMinutes: Double? = 20
    var budget: Double?
    var remindMinutes: Double? = 15
    var json = false
    var theme = HUDTheme.defaultTheme.id
    var colorMode: ColorMode?
    var noColor = ProcessInfo.processInfo.environment["NO_COLOR"] != nil
    var bell = false
    var mouse = true
    var once = false
    var size: (width: Int, height: Int)?
    var positional: [String] = []
}

func parse(_ args: [String]) -> Options {
    var o = Options()
    var i = 0
    while i < args.count {
        let a = args[i]
        switch a {
        case "--demo": o.demo = true
        case "--no-color": o.color = false; o.noColor = true
        case "--bell": o.bell = true
        case "--no-mouse": o.mouse = false
        case "--once": o.once = true
        case "--size":
            i += 1
            let parts = (args[safe: i] ?? "").lowercased().split(separator: "x").compactMap { Int($0) }
            if parts.count == 2, parts[0] > 0, parts[1] > 0 { o.size = (min(parts[0], 1000), min(parts[1], 500)) }
        case "--subagents": o.subagents = true
        case "--limit": i += 1; o.limit = Int(args[safe: i] ?? "") ?? o.limit
        case "--interval": i += 1; o.interval = Double(args[safe: i] ?? "")
        case "--stall": i += 1; o.stallMinutes = Double(args[safe: i] ?? "").flatMap { $0 > 0 ? $0 : nil }
        case "--budget": i += 1; o.budget = Double(args[safe: i] ?? "")
        case "--remind": i += 1; o.remindMinutes = Double(args[safe: i] ?? "").flatMap { $0 > 0 ? $0 : nil }
        case "--json": o.json = true
        case "--theme": i += 1; o.theme = args[safe: i] ?? o.theme
        case "--color":
            i += 1
            switch args[safe: i] ?? "" {
            case "truecolor", "24bit": o.colorMode = .truecolor
            case "256", "ansi256": o.colorMode = .ansi256
            case "none", "off", "mono": o.colorMode = ColorMode.none
            default: break
            }
        case "-h", "--help", "help": print(usage); exit(0)
        default: o.positional.append(a)
        }
        i += 1
    }
    return o
}

extension Array {
    subscript(safe i: Int) -> Element? { indices.contains(i) ? self[i] : nil }
}

// MARK: Styling

struct Style {
    let on: Bool
    func c(_ code: String, _ s: String) -> String { on ? "\u{1B}[\(code)m\(s)\u{1B}[0m" : s }
    func bold(_ s: String) -> String { c("1", s) }
    func dim(_ s: String) -> String { c("2", s) }
    func green(_ s: String) -> String { c("32", s) }
    func yellow(_ s: String) -> String { c("33", s) }
    func blue(_ s: String) -> String { c("34", s) }
    func magenta(_ s: String) -> String { c("35", s) }
    func cyan(_ s: String) -> String { c("36", s) }
    func red(_ s: String) -> String { c("31", s) }
    func state(_ st: DroidState, _ s: String) -> String {
        switch st {
        case .needsInput: return c("1;33", s)
        case .running: return green(s)
        case .queued: return blue(s)
        case .idle, .archived: return dim(s)
        }
    }
}

func pad(_ s: String, _ n: Int) -> String {
    let t = HUDFormat.truncate(s, n)
    return t + String(repeating: " ", count: max(0, n - t.count))
}

func terminalWidth() -> Int {
    var w = winsize()
    if ioctl(STDOUT_FILENO, UInt(TIOCGWINSZ), &w) == 0, w.ws_col > 20 { return Int(w.ws_col) }
    return 100
}

// MARK: Rendering

func row(_ s: DroidSession, _ st: Style, width: Int, now: Date) -> String {
    let age = s.shortActivityLabel(now: now)
    let meta = [s.repo, HUDFormat.model(s.model)].compactMap { $0 }.joined(separator: " · ")
    let titleWidth = max(16, width - 56)
    var line = "\(st.state(s.state, s.state.glyph)) \(pad(s.title, titleWidth)) \(st.state(s.state, pad(s.state.label, 9))) "
    line += st.dim(pad(age, 9)) + " " + st.dim(pad(meta, 26)) + " " + st.dim(String(s.id.prefix(8)))
    return line
}

func renderStatus(_ snap: HUDSnapshot, _ st: Style, query: SessionQuery, now: Date = Date(), history: ActivityHistory? = nil) -> String {
    let width = terminalWidth()
    let stats = HUDStats(snapshot: snap, now: now)
    var out = ""
    let title = st.bold(st.magenta("◢◤ DROID HUD"))
    let stalled = snap.sessions.filter { $0.isStalled(now: now, after: 20 * 60) }.count
    let line = [stats.needsInput > 0 ? st.yellow("◆ \(stats.needsInput) need you") : nil,
                st.green("● \(stats.running) running"), stalled > 0 ? st.red("⌛ \(stalled) quiet 20m+") : nil, stats.queued > 0 ? st.blue("◌ \(stats.queued) queued") : nil,
                st.dim("○ \(stats.idle) idle"), st.dim("⚡ \(HUDFormat.credits(stats.totalCredits))")]
        .compactMap { $0 }.joined(separator: "  ")
    out += "\(title)  \(line)\n"
    if let h = history, h.samples.count > 1 {
        let spark = Sparkline.render(h.buckets(40, window: 600, now: now) { Double($0.active) })
        out += st.dim("activity 10m ") + st.green(spark) + "\n"
    }
    out += st.dim(String(repeating: "─", count: min(width, 120))) + "\n"

    let visible = query.filter(snap.sessions, context: .init(workstreamTitles: Dictionary(snap.workstreams.map { ($0.id, $0.title) }, uniquingKeysWith: { a, _ in a })))
    let needs = visible.filter(\.needsInput)
    if !needs.isEmpty {
        out += st.bold(st.yellow("NEEDS YOU")) + "\n"
        for s in needs {
            out += row(s, st, width: width, now: now) + "\n"
            for e in s.elicitations.prefix(2) {
                out += "    " + st.yellow("↳ ") + HUDFormat.truncate(e.headline, width - 8) + "\n"
            }
        }
        out += "\n"
    }
    let wsIds = Set(snap.workstreams.map(\.id))
    var shownInWs = Set<String>()
    let rest = visible.filter { !$0.needsInput }
    // One pass each, so a large fleet doesn't scan every session per workstream.
    var membersByWs: [String: [DroidSession]] = [:]
    for s in rest {
        if wsIds.contains(s.id) { membersByWs[s.id, default: []].append(s) }
        if let w = s.workstreamId, w != s.id, wsIds.contains(w) { membersByWs[w, default: []].append(s) }
    }
    let progressByWs = snap.workstreamProgress()
    for ws in snap.workstreams {
        let members = membersByWs[ws.id] ?? []
        guard !members.isEmpty else { continue }
        let badge = ws.needsInput ? st.yellow(" ◆ \(ws.needsActionCount) waiting") : ""
        let progress = progressByWs[ws.id] ?? WorkstreamProgress()
        let bar = progress.total > 0 ? "  " + st.green(Sparkline.bar(progress.fraction, width: 10)) + st.dim(" " + progress.label) : ""
        out += st.bold(st.cyan("▣ \(ws.title)")) + st.dim("  workstream · \(ws.activityLabel(progress)) · \(HUDFormat.relative(ws.updatedAt, now: now))") + badge + bar + "\n"
        for s in members.sorted(by: SessionSort.attention.areInIncreasingOrder) {
            out += "  " + row(s, st, width: width - 2, now: now) + "\n"
            shownInWs.insert(s.id)
        }
        out += "\n"
    }
    let others = rest.filter { !shownInWs.contains($0.id) && !wsIds.contains($0.id) }
    if !others.isEmpty {
        out += st.bold("SESSIONS") + "\n"
        for s in others { out += row(s, st, width: width, now: now) + "\n" }
    }
    if visible.isEmpty { out += st.dim("No sessions match.") + "\n" }
    return out
}

func renderEvent(_ e: HUDEvent, _ st: Style) -> String {
    let time = String(ISO8601DateFormatter().string(from: e.date).dropFirst(11).prefix(8))
    let color: (String) -> String
    switch e.kind {
    case .needsInput: color = st.yellow
    case .waitingTooLong: color = st.yellow
    case .sessionFinished, .automationSucceeded, .connectionRestored, .computerOnline, .pullRequestOpened: color = st.green
    case .automationFailed, .computerOffline, .connectionLost, .droidStalled, .creditBudget: color = st.red
    default: color = st.cyan
    }
    return st.dim(time) + " " + color(e.kind.label) + " " + e.title + (e.detail.map { st.dim(" — " + $0) } ?? "")
}

// MARK: Commands

func prettyJSON<T: Encodable>(_ value: T) throws -> String {
    let enc = JSONEncoder()
    enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
    enc.dateEncodingStrategy = .iso8601
    return String(decoding: try enc.encode(value), as: UTF8.self)
}

/// Best effort: `open` on macOS, `xdg-open` elsewhere. The link is printed either way.
func openInBrowser(_ url: URL) {
    let p = Process()
    p.executableURL = URL(fileURLWithPath: "/usr/bin/env")
    #if os(macOS)
    p.arguments = ["open", url.absoluteString]
    #else
    p.arguments = ["xdg-open", url.absoluteString]
    #endif
    p.standardOutput = FileHandle.nullDevice
    p.standardError = FileHandle.nullDevice
    try? p.run()
}

func makeClient(_ o: Options) -> FactoryClient {
    if o.demo { return DemoTransport.client(world: DemoWorld(seed: UInt64(Date().timeIntervalSince1970))) }
    guard let resolved = CredentialResolver.resolve(keychainKey: nil) else {
        FileHandle.standardError.write(Data("No API key. Set FACTORY_API_KEY (in the environment or ~/.env), write ~/.config/droid-hud/config.json, or try --demo.\n".utf8))
        exit(2)
    }
    return FactoryClient(credentials: resolved.credentials)
}

/// Runs a write and, if Factory refuses it, explains why and where to do it instead.
func write<T>(_ action: WriteAction, _ id: String, _ body: () async throws -> T) async throws -> T {
    do { return try await body() } catch let error as APIError {
        let failure = WriteFailure(error)
        var text = "error: " + failure.message(for: action).replacingOccurrences(of: " Opening it in Factory instead.", with: "")
            .replacingOccurrences(of: " Opening it in Factory.", with: "")
        if failure.shouldOpenInFactory, let url = FactoryLinks.session(id) { text += "\nOpen it in Factory: \(url.absoluteString)" }
        FileHandle.standardError.write(Data((text + "\n").utf8))
        exit(1)
    }
}

func fail(_ error: Error) -> Never {
    FileHandle.standardError.write(Data("error: \(error)\n".utf8))
    exit(1)
}

func resolveId(_ prefix: String?, in client: FactoryClient, loader: SnapshotLoader) async -> String {
    guard let prefix, !prefix.isEmpty else { fail(APIError.notFound("missing session id")) }
    if prefix.count >= 36 { return prefix }
    let snap = (try? await loader.load(includeFleet: false, previous: nil)) ?? .empty
    let matches = snap.sessions.filter { $0.id.hasPrefix(prefix) }
    if matches.count == 1 { return matches[0].id }
    if matches.isEmpty { fail(APIError.notFound("no session starts with \(prefix)")) }
    fail(APIError.notFound("\(prefix) is ambiguous: \(matches.map { String($0.id.prefix(12)) }.joined(separator: ", "))"))
}

func runMain() async {
    var o = parse(Array(CommandLine.arguments.dropFirst()))
    let st = Style(on: o.color)
    let command = o.positional.first ?? "status"
    if await runVersionCommand(command, o, st) { return }
    let knownCommands = Set<String>(["status", "top", "watch", "needs", "workstreams", "show", "search", "reply", "approve", "deny", "answer",
                                      "interrupt", "automations", "computers", "stats", "export", "whoami", "doctor", "digest", "prs", "repos", "open"])
        .union(coverageCommands)
    let cmd = knownCommands.contains(command) ? command : "status"
    let args = knownCommands.contains(command) ? Array(o.positional.dropFirst()) : o.positional
    o.positional = args
    let client = makeClient(o)
    if cmd != "watch" { client.retryPolicy = .oneShot }
    var lopts = LoaderOptions()
    lopts.maxSessions = o.limit
    lopts.includeSubagents = o.subagents
    let loader = SnapshotLoader(client: client, options: lopts)

    do {
        switch cmd {
        case "status":
            var snap = try await loader.load(includeFleet: false, previous: nil)
            if o.json {
                snap.sessions = SessionQuery(args.joined(separator: " ")).filter(snap.sessions)
                print(try SnapshotExporter.json(snap)); return
            }
            print(renderStatus(snap, st, query: SessionQuery(args.joined(separator: " "))), terminator: "")

        case "needs":
            var snap = try await loader.load(includeFleet: false, previous: nil)
            let queue = snap.waitingQueue()
            if o.json {
                snap.sessions = queue
                print(try SnapshotExporter.json(snap)); return
            }
            if queue.isEmpty { print(st.green("✓ Nobody is waiting on you.")); return }
            for s in queue {
                let waited = s.waited(now: Date()).flatMap { $0 >= 60 ? "  waiting " + HUDFormat.shortAge($0) : nil } ?? ""
                print(st.bold(st.yellow("◆ \(s.title)")) + st.yellow(waited) + st.dim("  \(s.id)"))
                for e in s.elicitations {
                    switch e {
                    case .permission(let p):
                        for t in p.toolUses { print("  wants to: " + st.bold(t.summary) + (t.impactLevel.map { st.dim(" [\($0) impact]") } ?? "")) }
                        print("  options: " + p.options.map { "\($0.label) (\($0.value))" }.joined(separator: ", "))
                    case .askUser(let a):
                        for q in a.questions {
                            print("  " + st.bold(q.question))
                            for (i, opt) in q.options.enumerated() { print("    \(i + 1). \(opt)") }
                        }
                    case .unknown(let t, _): print("  pending \(t)")
                    }
                }
                if s.elicitations.isEmpty { print("  " + (s.attention?.kind?.label ?? "Waiting")) }
                print("")
            }

        case "top":
            guard Terminal.isInteractive || o.once else {
                print("droidhud top needs an interactive terminal. Try `droidhud watch` or `droidhud status`."); exit(2)
            }
            var topts = TopOptions()
            topts.theme = o.theme
            topts.colorMode = o.color ? (o.colorMode ?? ColorMode.detect(ProcessInfo.processInfo.environment)) : .none
            topts.interval = o.interval
            topts.filter = args.joined(separator: " ")
            topts.thresholds = WatchThresholds(stallAfter: o.stallMinutes.map { $0 * 60 }, dailyCreditBudget: o.budget,
                                               remindAfter: o.remindMinutes.map { $0 * 60 })
            topts.demo = o.demo
            topts.bell = o.bell
            topts.mouse = o.mouse
            if o.once {
                let tty = isatty(STDOUT_FILENO) != 0
                topts.colorMode = o.noColor ? .none : (o.colorMode ?? (tty ? ColorMode.detect(ProcessInfo.processInfo.environment) : .none))
                let size = o.size ?? (tty ? Terminal().size : (120, 40))
                let frame = await TopApp(client: client, loader: loader, options: topts, open: openInBrowser)
                    .renderOnce(width: size.width, height: size.height)
                print(frame.text)
                if !frame.ok { exit(1) }
            } else {
                await TopApp(client: client, loader: loader, options: topts, open: openInBrowser).run()
            }

        case "watch":
            var prev: HUDSnapshot?
            var history = ActivityHistory()
            var feed: [HUDEvent] = []
            let scheduler = PollScheduler()
            var failures = 0
            let query = SessionQuery(args.joined(separator: " "))
            while true {
                let now = Date()
                var status = ""
                do {
                    let snap = try await loader.load(includeFleet: prev == nil || Int(now.timeIntervalSince1970) % 60 < 6, previous: prev)
                    feed = (EventDiffer.diff(from: prev, to: snap,
                                                      thresholds: WatchThresholds(stallAfter: o.stallMinutes.map { $0 * 60 }, dailyCreditBudget: o.budget,
                                                                                  remindAfter: o.remindMinutes.map { $0 * 60 })).reversed() + feed).prefix(8).map { $0 }
                    history.record(ActivitySample(snapshot: snap))
                    prev = snap
                    failures = 0
                    status = st.green("● live") + st.dim(" · updated \(String(ISO8601DateFormatter().string(from: now).dropFirst(11).prefix(8)))")
                } catch {
                    failures += 1
                    status = st.red("○ \(error)")
                }
                var screen = "\u{1B}[H\u{1B}[2J"
                if let prev { screen += renderStatus(prev, st, query: query, now: now, history: history) }
                screen += "\n" + st.bold("EVENTS") + "  " + status + "\n"
                screen += feed.isEmpty ? st.dim("Waiting for something to happen…\n") : feed.map { renderEvent($0, st) }.joined(separator: "\n") + "\n"
                screen += st.dim("Ctrl-C to quit")
                print(screen)
                let active = prev?.sessions.contains { $0.isActive } ?? false
                let delay = o.interval ?? scheduler.nextDelay(anyActive: active, hudVisible: true, consecutiveFailures: failures)
                try? await Task.sleep(nanoseconds: UInt64(delay * 1_000_000_000))
            }

        case "workstreams":
            let snap = try await loader.load(includeFleet: false, previous: nil)
            if snap.workstreams.isEmpty { print(st.dim("No workstreams.")); return }
            let agentsByWs = snap.agentsByWorkstream()
            for ws in snap.workstreams {
                let label = ws.activityLabel(HUDSnapshot.progress(of: agentsByWs[ws.id] ?? []))
                print(st.bold(st.cyan("▣ \(ws.title)")) + st.dim("  \(label) · \(HUDFormat.relative(ws.updatedAt)) · \(ws.id)"))
                if let p = ws.preview { print("  " + st.dim("“" + HUDFormat.truncate(p, 100) + "”")) }
                for a in agentsByWs[ws.id] ?? [] { print("  " + row(a, st, width: terminalWidth() - 2, now: Date())) }
                print("")
            }

        case "show":
            let id = await resolveId(args.first, in: client, loader: loader)
            let s = try await client.session(id)
            let msgs = try await client.messages(of: id, limit: 12)
            let d = SnapshotBuilder.build({ var i = SnapshotBuilder.Inputs(); i.sessions = [s]; return i }()).sessions[0]
            print(st.bold(d.title))
            print(st.dim("id       ") + d.id)
            print(st.dim("status   ") + st.state(d.state, d.state.label))
            print(st.dim("created  ") + HUDFormat.relative(d.createdAt) + st.dim("   updated ") + HUDFormat.relative(d.updatedAt))
            if let m = d.model { print(st.dim("model    ") + m + (d.reasoningEffort.map { st.dim(" (\($0))") } ?? "")) }
            if let r = d.repo { print(st.dim("repo     ") + r + (d.branch.map { st.dim(" @ \($0)") } ?? "")) }
            print(st.dim("messages ") + "\(d.messageCount)" + st.dim("   credits ") + HUDFormat.credits(d.credits))
            for pr in d.pullRequests { print(st.dim("PR       ") + pr) }
            if let url = FactoryLinks.session(id) { print(st.dim("open     ") + url.absoluteString) }
            print("\n" + st.bold("RECENT MESSAGES"))
            for m in msgs.messages.reversed() where !m.isToolResultOnly {
                let who = m.role == "user" ? st.cyan("you  ") : st.magenta("droid")
                print("\(who) " + st.dim(HUDFormat.relative(Date(epochMillis: m.createdAt)).padding(toLength: 9, withPad: " ", startingAt: 0)) + HUDFormat.truncate(m.plainText, terminalWidth() - 18))
            }

        case "search":
            let q = args.joined(separator: " ")
            guard !q.isEmpty else { print("usage: droidhud search <query>"); exit(2) }
            let results = try await client.search(q, limit: 20)
            if results.isEmpty { print(st.dim("No matches for “\(q)”.")); return }
            for r in results {
                print(st.bold(String(r.sessionId.prefix(8))) + st.dim("  \(HUDFormat.relative(Date(epochMillis: r.updatedAt)))"))
                for h in r.hits.prefix(3) { print("  " + HUDFormat.truncate(HUDFormat.cleanSnippet(h.snippet), terminalWidth() - 4)) }
            }

        case "reply", "answer":
            let id = await resolveId(args.first, in: client, loader: loader)
            let text = args.dropFirst().joined(separator: " ")
            guard !text.isEmpty else { print("usage: droidhud \(cmd) <id> <text>"); exit(2) }
            if cmd == "answer", case .askUser(let a)? = try await client.elicitations(of: id).first(where: { $0.kind == .askUser }) {
                guard let items = a.answers(fromLine: text) else {
                    print("This prompt has \(a.questions.count) questions; separate the answers with |, e.g. \"1 | staging\""); exit(2)
                }
                try await write(.answerPrompt, id) { try await client.answer(session: id, requestId: a.requestId, with: .answers(items)) }
                print(st.green("✓ Answered."))
            } else {
                let res = try await write(.sendMessage, id) { try await client.sendMessage(to: id, text: text) }
                print(st.green("✓ Sent.") + st.dim(" droid is \(res.status.rawValue)"))
            }

        case "approve", "deny":
            let id = await resolveId(args.first, in: client, loader: loader)
            let pending = try await client.elicitations(of: id)
            guard let e = pending.first else { print(st.dim("Nothing pending for that session.")); return }
            if cmd == "deny" {
                let answer: ElicitationAnswer = { if case .askUser = e { return .cancel } else { return .option("cancel") } }()
                try await write(.answerPrompt, id) { try await client.answer(session: id, requestId: e.requestId, with: answer) }
                print(st.yellow("✗ Denied."))
            } else {
                guard case .permission(let p) = e else { print("That droid asked a question; use `droidhud answer`."); exit(2) }
                let value = args[safe: 1] ?? "proceed_once"
                guard p.answerableOptions.contains(where: { $0.value == value }) else {
                    print("Option must be one of: " + p.answerableOptions.map(\.value).joined(separator: ", ")); exit(2)
                }
                try await write(.answerPrompt, id) { try await client.answer(session: id, requestId: p.requestId, with: .option(value)) }
                print(st.green("✓ Approved: ") + (p.toolUses.first?.summary ?? ""))
            }

        case "interrupt":
            let id = await resolveId(args.first, in: client, loader: loader)
            let res = try await write(.interrupt, id) { try await client.interrupt(id) }
            print(st.yellow("■ Interrupted.") + st.dim(" droid is \(res.status.rawValue)"))

        case "automations":
            let snap = try await loader.load(includeFleet: true, previous: nil)
            if let s = snap.runStats {
                let spark = Sparkline.render(s.daily.map { Double($0.total) })
                print(st.bold("Runs, last \(s.windowDays)d: ") + "\(s.totalRuns)  " + st.green(spark))
            }
            for a in snap.automations {
                let auto = a.automation
                let dot = auto.isActive ? st.green("●") : st.dim("○")
                let runs = a.recentRuns.prefix(10).map { r -> String in
                    switch r.outcome { case .success?: return st.green("▮"); case .failure?: return st.red("▮"); default: return st.blue("▯") }
                }.joined()
                let next = auto.nextExpectedRunAt.map { " · next " + HUDFormat.relative(Date(epochMillis: $0)) } ?? ""
                let paused = auto.isActive ? "" : st.yellow(auto.status ?? "paused") + "  "
                print("\(dot) \(st.bold(auto.name))  " + paused + st.dim(CronDescriber.describe(auto.schedule) + next) + "  " + runs)
                if let fail = a.recentRuns.first(where: { $0.outcome == .failure }), let msg = fail.errorMessage ?? fail.failureReason {
                    print("    " + st.red("last failure: ") + HUDFormat.truncate(msg, 90))
                }
            }
            if snap.automations.isEmpty { print(st.dim("No automations.")) }

        case "computers":
            let snap = try await loader.load(includeFleet: true, previous: nil)
            if snap.computers.isEmpty { print(st.dim("No computers registered.")); return }
            for c in snap.computers {
                let online = c.isOnline()
                let dot = !c.isHealthy ? st.red("✗") : (online ? st.green("●") : st.dim("○"))
                let disk = c.disk.map { " · disk " + HUDFormat.percent($0.usedFraction) } ?? ""
                print("\(dot) \(st.bold(c.name))  " + st.dim("\(c.providerType ?? "?") · \(c.providerStatus ?? c.status ?? "unknown")\(disk)"))
            }

        case "stats":
            let snap = try await loader.load(includeFleet: true, previous: nil)
            let s = HUDStats(snapshot: snap)
            let rows: [(String, String)] = [
                ("Sessions", "\(s.total)  (\(s.summaryLine))"),
                ("Workstreams", "\(s.workstreams)  (\(s.activeWorkstreams) active)"),
                ("Finished last hour", "\(s.finishedLastHour)"),
                ("Active today", "\(s.activeToday)"),
                ("Credits (listed sessions)", HUDFormat.credits(s.totalCredits)),
                ("Credits today", HUDFormat.credits(s.creditsToday)),
                ("Messages", "\(s.totalMessages)"),
                ("Open PRs linked", "\(s.openPullRequests)"),
                ("Top models", s.topModels.map { "\($0.name) ×\($0.count)" }.joined(separator: ", ")),
                ("Top repos", s.topRepos.map { "\($0.name) ×\($0.count)" }.joined(separator: ", ")),
                ("Top spenders", s.topSpenders.prefix(3).map { "\(HUDFormat.truncate($0.title, 28)) \(HUDFormat.credits($0.credits))" }.joined(separator: ", ")),
                ("Credits by repo", s.creditsByRepo.map { "\($0.name) \(HUDFormat.credits($0.credits))" }.joined(separator: ", ")),
                ("Computers online", "\(s.computersOnline)/\(s.computersTotal)"),
                ("Automations active", "\(s.automationsActive)" + (s.automationSuccessRate.map { "  (\(HUDFormat.percent($0)) success)" } ?? "")),
                ("Longest running", s.longestRunning.map { "\($0.title) — \(HUDFormat.duration($0.elapsed()))" } ?? "—"),
            ]
            for (k, v) in rows { print(st.dim(pad(k, 26)) + v) }

        case "export":
            let format = ExportFormat(rawValue: args.first == "md" ? "markdown" : (args.first ?? "json")) ?? .json
            let snap = try await loader.load(includeFleet: true, previous: nil)
            print(try SnapshotExporter.export(snap, as: format))

        case "whoami":
            async let me = client.whoami()
            async let health = client.health()
            let (m, h) = try await (me, health)
            print(st.dim("principal ") + m.userId + (m.isServiceAccount ? st.dim(" (service account)") : ""))
            print(st.dim("org       ") + (m.orgId ?? "—"))
            print(st.dim("api       ") + client.credentials.baseURL.absoluteString + "  " + (h.isOK ? st.green("healthy") : st.red(h.status)))

        case "digest":
            let now = Date()
            let since = args.first.flatMap(Double.init).map { now.addingTimeInterval(-$0 * 3600) } ?? Calendar.current.startOfDay(for: now)
            let snap = try await loader.load(includeFleet: false, previous: nil)
            print(Digest.build(snap, since: since, now: now), terminator: "")

        case "prs":
            let snap = try await loader.load(includeFleet: false, previous: nil)
            let links = snap.pullRequestLinks(in: SessionQuery(args.joined(separator: " ")).filter(snap.sessions))
            if o.json { print(try prettyJSON(links)); return }
            if links.isEmpty { print(st.dim("No linked pull requests.")); return }
            let width = terminalWidth()
            for l in links {
                let label = pad(l.label, 32)
                let state = st.state(l.state, pad(l.state.label, 10))
                print(st.bold(label) + " " + state + " " + HUDFormat.truncate(l.sessionTitle, max(10, width - 64)) + st.dim("  " + HUDFormat.relative(l.updatedAt)))
                print(st.dim("  " + l.url))
            }

        case "repos":
            let snap = try await loader.load(includeFleet: false, previous: nil)
            let repos = snap.repoSummaries()
            if o.json { print(try prettyJSON(repos)); return }
            if repos.isEmpty { print(st.dim("No sessions with a known repository. The repo comes from a session's worktree or its GitHub links.")); return }
            print(st.dim(pad("REPO", 30) + pad("DROIDS", 8) + pad("RUN", 5) + pad("WAIT", 6) + pad("IDLE", 6) + pad("PRS", 5) + pad("CREDITS", 10) + "ACTIVE"))
            for r in repos {
                let wait = r.waiting > 0 ? st.yellow(pad("\(r.waiting)", 6)) : pad("\(r.waiting)", 6)
                let run = r.running > 0 ? st.green(pad("\(r.running)", 5)) : pad("\(r.running)", 5)
                print(st.bold(pad(r.name, 30)) + pad("\(r.total)", 8) + run + wait + pad("\(r.idle)", 6) + pad("\(r.pullRequests)", 5)
                      + pad(HUDFormat.credits(r.credits), 10) + st.dim(HUDFormat.relative(r.lastActive)))
            }

        case "open":
            let id = await resolveId(args.first, in: client, loader: loader)
            guard let url = FactoryLinks.session(id) else { fail(APIError.notFound("no Factory link for \(id)")) }
            print(url.absoluteString)
            if isatty(STDOUT_FILENO) != 0 { openInBrowser(url) }

        case "doctor":
            let source = o.demo ? CredentialSource.demo : CredentialResolver.resolve(keychainKey: nil)?.source
            let checks = await Diagnostics.run(client: client, source: source)
            for c in checks {
                let mark = c.status == .ok ? st.green("✓") : (c.status == .warn ? st.yellow("!") : st.red("✗"))
                print("\(mark) \(pad(c.name, 13))" + c.detail)
            }
            let overall = Diagnostics.overall(checks)
            print(overall == .fail ? st.red("\nSome checks failed.") : st.green("\nAll good."))
            if overall == .fail { exit(1) }

        default:
            if try await runCoverageCommand(cmd, args, client: client, st: st, json: o.json) { return }
            print(usage)
        }
    } catch {
        fail(error)
    }
}

let done = DispatchSemaphore(value: 0)
Task {
    await runMain()
    done.signal()
}
done.wait()
