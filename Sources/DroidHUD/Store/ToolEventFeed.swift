#if os(macOS)
import CoreServices
import DroidHUDCore
import Foundation

/// Recent tool calls for view modes: from local Droid transcripts when live, simulated in demo mode.
/// Runs only while some shown mode reads events (`acquire`/`release`), and publishes at most twice a
/// second so a busy fleet doesn't redraw the HUD on every line.
@MainActor
final class ToolEventFeed: ObservableObject {
    enum Source {
        case off
        /// `~/.factory/sessions` (or another folder of transcript folders).
        case live(root: String)
        /// Simulated calls from the working droids the closure returns.
        case demo(droids: @MainActor () -> [ModeDroid])
    }

    @Published private(set) var events: [ToolEvent] = []

    private var source: Source = .off
    private var demand = 0
    private var gate = EventFeedGate(capacity: 2000)
    private var watcher: TranscriptWatcher?
    private var demoTimer: Timer?
    private var demoUntil = Date()

    static var defaultRoot: String { NSHomeDirectory() + "/.factory/sessions" }

    /// Where events come from; takes effect now if a mode is reading them, otherwise when one is shown.
    func setSource(_ source: Source) {
        self.source = source
        if demand > 0 { run() } else { halt() }
    }

    /// A view that shows events appeared.
    func acquire() {
        demand += 1
        if demand == 1 { run() }
    }

    /// A view that showed events went away.
    func release() {
        demand = max(0, demand - 1)
        if demand == 0 { halt() }
    }

    private func run() {
        let token = halt()
        switch source {
        case .off:
            break
        case .live(let root):
            let watcher = TranscriptWatcher(root: root) { [weak self] new in
                Task { @MainActor in self?.receive(new, from: token) }
            }
            self.watcher = watcher
            watcher.start()
        case .demo(let droids):
            demoUntil = Date().addingTimeInterval(-60)
            demoTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    let now = Date()
                    self.receive(DemoToolEvents.events(for: droids(), from: self.demoUntil, to: now), from: token)
                    self.demoUntil = now
                }
            }
        }
    }

    /// Stops the current source and opens a new generation; batches still in flight from the old one are dropped.
    @discardableResult
    private func halt() -> Int {
        watcher?.stop()
        watcher = nil
        demoTimer?.invalidate()
        demoTimer = nil
        let token = gate.begin()
        if !events.isEmpty { events = [] }
        return token
    }

    private func receive(_ new: [ToolEvent], from token: Int) {
        if gate.accept(new, from: token) { events = gate.ring.events }
    }
}
/// Tails `*.jsonl` transcripts under a folder with FSEvents and hands parsed tool events to `deliver` in
/// batches. All file work happens on its own utility queue; nothing on the main thread waits for it.
final class TranscriptWatcher: @unchecked Sendable {
    private let root: String
    private let deliver: @Sendable ([ToolEvent]) -> Void
    private let queue = DispatchQueue(label: "droidhud.transcripts", qos: .utility)
    private let reader: TranscriptReader
    private let stateLock = NSLock()
    private var stopped = false
    private var stream: FSEventStreamRef?
    private var pending: [ToolEvent] = []
    private var flushScheduled = false
    /// Transcripts written within this long before launch are read at start.
    private let recentWindow: TimeInterval = 15 * 60
    private let retryInterval: TimeInterval = 60

    init(root: String, deliver: @escaping @Sendable ([ToolEvent]) -> Void) {
        self.root = root
        self.deliver = deliver
        reader = TranscriptReader(root: root)
    }

    /// The stream holds this watcher unretained, so it must not outlive it, even without `stop()`.
    deinit {
        guard let stream else { return }
        FSEventStreamStop(stream)
        FSEventStreamInvalidate(stream)
        FSEventStreamRelease(stream)
    }

    private var isStopped: Bool {
        stateLock.lock(); defer { stateLock.unlock() }
        return stopped
    }

    /// Opens the stream and reads recent transcripts. While the folder is missing (no local droid has run
    /// yet), it checks again every minute.
    func start() {
        queue.async { [self] in
            guard !isStopped else { return }
            guard reader.tailer.rootExists else {
                queue.asyncAfter(deadline: .now() + retryInterval) { [weak self] in self?.start() }
                return
            }
            openStream()
            pending += reader.readRecent(since: Date().addingTimeInterval(-recentWindow))
            flush()
        }
    }

    /// Returns at once; the stream is torn down on the watcher's queue, and queued work sees `stopped`.
    func stop() {
        stateLock.lock(); stopped = true; stateLock.unlock()
        queue.async { [self] in
            pending = []
            guard let stream else { return }
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            self.stream = nil
        }
    }

    private func openStream() {
        var context = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                           retain: nil, release: nil, copyDescription: nil)
        let callback: FSEventStreamCallback = { _, info, count, paths, _, _ in
            guard let info else { return }
            let watcher = Unmanaged<TranscriptWatcher>.fromOpaque(info).takeUnretainedValue()
            let list = unsafeBitCast(paths, to: NSArray.self)
            watcher.changed((0..<count).compactMap { list[$0] as? String })
        }
        let flags = FSEventStreamCreateFlags(kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagUseCFTypes)
        guard let s = FSEventStreamCreate(nil, callback, &context, [root] as CFArray,
                                          FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 0.2, flags) else { return }
        FSEventStreamSetDispatchQueue(s, queue)
        FSEventStreamStart(s)
        stream = s
    }

    /// Runs on `queue` (the stream's dispatch queue). The reader refuses paths outside `root`, symlinks
    /// and anything but regular files.
    private func changed(_ paths: [String]) {
        guard !isStopped else { return }
        for path in Set(paths) where path.hasSuffix(".jsonl") { pending += reader.read(path) }
        scheduleFlush()
    }

    private func scheduleFlush() {
        guard !flushScheduled, !pending.isEmpty else { return }
        flushScheduled = true
        queue.asyncAfter(deadline: .now() + 0.5) { [self] in flushScheduled = false; flush() }
    }

    private func flush() {
        guard !pending.isEmpty, !isStopped else { pending = []; return }
        let batch = pending
        pending = []
        deliver(batch)
    }
}
#endif
