import DroidHUDCore
import Foundation

/// Options for `droidhud top`.
public struct TopOptions: Sendable {
    public var theme = HUDTheme.defaultTheme.id
    public var colorMode: ColorMode = .ansi256
    public var interval: TimeInterval?
    public var filter = ""
    public var thresholds = WatchThresholds()
    public var demo = false
    /// Ring the terminal bell when a droid starts waiting on you.
    public var bell = false
    /// Report clicks and the wheel (SGR mouse mode). Shift-drag still selects text in most terminals.
    public var mouse = true
    public init() {}
}

/// Messages from background work to the run loop.
final class Inbox: @unchecked Sendable {
    enum Item {
        case update(HUDEngine.Update)
        case wrote(TopWrite, APIError?)
        case messages(String, [SessionMessage])
        case searched(String, [SearchSessionResult], String?)
    }
    private let lock = NSLock()
    private var items: [Item] = []
    private var wake = false
    private var paused = false

    func post(_ item: Item) { lock.lock(); items.append(item); lock.unlock() }
    func drain() -> [Item] { lock.lock(); defer { items = []; lock.unlock() }; return items }
    func requestRefresh() { lock.lock(); wake = true; lock.unlock() }
    func takeRefresh() -> Bool { lock.lock(); defer { wake = false; lock.unlock() }; return wake }
    func setPaused(_ p: Bool) { lock.lock(); paused = p; lock.unlock() }
    var isPaused: Bool { lock.lock(); defer { lock.unlock() }; return paused }
}

/// The `droidhud top` run loop: polls Factory through the shared engine, reads keys, and redraws
/// only what changed. Writes go through the same documented endpoints as the rest of the CLI.
public final class TopApp {
    let client: FactoryClient
    let engine: HUDEngine
    let options: TopOptions
    let open: (URL) -> Void
    let terminal = Terminal()
    let inbox = Inbox()

    public init(client: FactoryClient, loader: SnapshotLoader, options: TopOptions, open: @escaping (URL) -> Void) {
        self.client = client
        var scheduler = PollScheduler()
        if options.demo { scheduler.activeInterval = 2; scheduler.idleInterval = 4 }
        if let i = options.interval { scheduler.activeInterval = i; scheduler.idleInterval = i }
        self.engine = HUDEngine(loader: loader, scheduler: scheduler, isDemo: options.demo)
        self.options = options
        self.open = open
    }

    public func run() async {
        var model = TopModel(palette: .named(options.theme), colorMode: options.colorMode, isDemo: options.demo)
        model.filter = options.filter
        model.stallAfter = options.thresholds.stallAfter ?? 20 * 60
        await engine.setThresholds(options.thresholds)

        terminal.enter(mouse: options.mouse)
        defer { terminal.leave() }

        let poller = Task { [engine, inbox, options] in
            if options.demo {
                // Replay ten minutes of the simulated fleet so the charts have a past on first draw.
                let start = Date().addingTimeInterval(-600)
                for k in 0..<40 { inbox.post(.update(await engine.tick(now: start.addingTimeInterval(Double(k) * 15)))) }
            }
            while !Task.isCancelled {
                if !inbox.isPaused {
                    let update = await engine.tick()
                    inbox.post(.update(update))
                }
                let active = await engine.currentSnapshot?.sessions.contains { $0.isActive } ?? false
                let delay = await engine.scheduler.nextDelay(anyActive: active, hudVisible: true, consecutiveFailures: 0)
                let deadline = Date().addingTimeInterval(delay)
                while Date() < deadline && !Task.isCancelled {
                    if inbox.takeRefresh() { break }
                    try? await Task.sleep(nanoseconds: 100_000_000)
                }
            }
        }
        defer { poller.cancel() }

        var parser = KeyParser()
        var previous: ScreenBuffer?
        var lastDraw = Date.distantPast
        var lastSize = terminal.size
        var dirty = true
        var title = ""
        var alerts = 0
        loop: while true {
            let bytes = terminal.read(timeoutMs: 60)
            var keys = parser.feed(bytes)
            if bytes.isEmpty && parser.hasPending { keys += parser.flush() }
            let now = Date()
            for key in keys {
                dirty = true
                if key == .ctrl("l") { previous = nil; continue }
                let effects: [TopEffect]
                if case .mouse(let m) = key {
                    effects = model.handleMouse(m, target: previous?.hit(x: m.x, y: m.y), now: now)
                } else {
                    effects = model.handle(key, now: now)
                }
                for effect in effects {
                    switch effect {
                    case .quit: break loop
                    case .refresh: inbox.requestRefresh()
                    case .setPaused(let p): inbox.setPaused(p)
                    case .open(let url): open(url)
                    case .loadMessages(let id): loadMessages(id)
                    case .write(let w): perform(w)
                    case .search(let q): search(q)
                    }
                }
            }
            for item in inbox.drain() {
                dirty = true
                switch item {
                case .update(let u):
                    model.apply(snapshot: u.snapshot, events: u.events, connection: u.connection, history: u.history,
                                error: u.lastError?.description, now: now)
                case .wrote(let w, let error):
                    model.finished(w, error: error, now: now)
                    inbox.requestRefresh()
                    if case .detail(let id) = model.mode { loadMessages(id) }
                case .messages(let id, let list):
                    model.messages[id] = list
                case .searched(let q, let results, let error):
                    model.searchFinished(query: q, results: results, error: error)
                }
            }
            if model.windowTitle != title {
                title = model.windowTitle
                terminal.write("\u{1B}]2;\(title)\u{07}")
            }
            if model.alertCount != alerts {
                if options.bell && model.alertCount > alerts { terminal.write("\u{07}") }
                alerts = model.alertCount
            }
            let size = terminal.size
            if size != lastSize { lastSize = size; previous = nil; dirty = true }
            // Redraw at least four times a second so spinners, clocks and the pulse move.
            if dirty || now.timeIntervalSince(lastDraw) >= 0.25 {
                let frame = TopRenderer(model: model, width: size.width, height: size.height, now: now).render()
                let out = frame.diff(from: previous, mode: model.colorMode)
                if !out.isEmpty { terminal.write(out) }
                previous = frame
                lastDraw = now
                dirty = false
            }
        }
    }

    /// One frame, rendered after a single refresh (demo mode replays its history first), for
    /// `droidhud top --once`. `ok` is false when the refresh failed and nothing could be shown.
    public func renderOnce(width: Int, height: Int, now: Date = Date()) async -> (text: String, ok: Bool) {
        var model = TopModel(palette: .named(options.theme), colorMode: options.colorMode, isDemo: options.demo)
        model.filter = options.filter
        model.stallAfter = options.thresholds.stallAfter ?? 20 * 60
        await engine.setThresholds(options.thresholds)
        var updates: [HUDEngine.Update] = []
        if options.demo {
            let start = now.addingTimeInterval(-600)
            for k in 0..<40 { updates.append(await engine.tick(now: start.addingTimeInterval(Double(k) * 15))) }
        }
        updates.append(await engine.tick(now: now))
        for u in updates {
            model.apply(snapshot: u.snapshot, events: u.events, connection: u.connection, history: u.history,
                        error: u.lastError?.description, now: now)
        }
        let frame = TopRenderer(model: model, width: width, height: height, now: now).render()
        return (frame.lines(mode: model.colorMode).joined(separator: "\n"), model.hasData)
    }

    func loadMessages(_ id: String) {
        Task { [client, inbox] in
            let list = (try? await client.messages(of: id, limit: 20))?.messages ?? []
            inbox.post(.messages(id, list.sorted { $0.createdAt < $1.createdAt }))
        }
    }

    func search(_ query: String) {
        Task { [client, inbox] in
            do {
                inbox.post(.searched(query, try await client.search(query, limit: 20), nil))
            } catch {
                inbox.post(.searched(query, [], ((error as? APIError) ?? .transport(String(describing: error))).description))
            }
        }
    }

    func perform(_ w: TopWrite) {
        Task { [client, inbox] in
            do {
                switch w {
                case .answer(let id, let requestId, let answer): _ = try await client.answer(session: id, requestId: requestId, with: answer)
                case .message(let id, let text): _ = try await client.sendMessage(to: id, text: text)
                case .interrupt(let id): _ = try await client.interrupt(id)
                }
                inbox.post(.wrote(w, nil))
            } catch {
                inbox.post(.wrote(w, (error as? APIError) ?? .transport(String(describing: error))))
            }
        }
    }
}
