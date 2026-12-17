#if os(macOS)
import CoreServices
import DroidHUDCore
import Foundation

/// Recent tool calls for view modes: from local Droid transcripts when live, simulated in demo mode.
/// Publishes at most twice a second so a busy fleet doesn't redraw the HUD on every line.
@MainActor
final class ToolEventFeed: ObservableObject {
    @Published private(set) var events: [ToolEvent] = []

    private var ring = EventRing(capacity: 2000)
    private var watcher: TranscriptWatcher?
    private var demoTimer: Timer?
    private var demoUntil = Date()

    /// Watches `~/.factory/sessions` for transcript lines. With no such folder the feed stays empty.
    func startLive(root: String = NSHomeDirectory() + "/.factory/sessions") {
        stop()
        let watcher = TranscriptWatcher(root: root) { [weak self] new in
            Task { @MainActor in self?.receive(new) }
        }
        self.watcher = watcher
        watcher.start()
    }

    /// Simulated calls from the working droids `droids()` returns, starting with the last minute.
    func startDemo(droids: @escaping @MainActor () -> [ModeDroid]) {
        stop()
        demoUntil = Date().addingTimeInterval(-60)
        demoTimer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                let now = Date()
                self.receive(DemoToolEvents.events(for: droids(), from: self.demoUntil, to: now))
                self.demoUntil = now
            }
        }
    }

    func stop() {
        watcher?.stop()
        watcher = nil
        demoTimer?.invalidate()
        demoTimer = nil
        ring.removeAll()
        if !events.isEmpty { events = [] }
    }

    private func receive(_ new: [ToolEvent]) {
        if ring.append(new) > 0 { events = ring.events }
    }
}

/// Tails `*.jsonl` transcripts under a folder with FSEvents, reading only appended bytes, and hands
/// parsed tool events to `deliver` in batches. All file work happens on its own utility queue.
final class TranscriptWatcher: @unchecked Sendable {
    private let root: String
    private let deliver: @Sendable ([ToolEvent]) -> Void
    private let queue = DispatchQueue(label: "droidhud.transcripts", qos: .utility)
    private let tailer = TranscriptTailer()
    private let relativizer = PathRelativizer()
    private var stream: FSEventStreamRef?
    private var pending: [ToolEvent] = []
    private var flushScheduled = false
    /// Transcripts written within this long before launch are read at start.
    private let recentWindow: TimeInterval = 15 * 60

    init(root: String, deliver: @escaping @Sendable ([ToolEvent]) -> Void) {
        self.root = root
        self.deliver = deliver
    }

    func start() {
        queue.async { [self] in
            guard FileManager.default.fileExists(atPath: root) else { return }
            openStream()
            for path in recentTranscripts() { read(path) }
            flush()
        }
    }

    func stop() {
        queue.sync {
            guard let stream else { return }
            FSEventStreamStop(stream)
            FSEventStreamInvalidate(stream)
            FSEventStreamRelease(stream)
            self.stream = nil
        }
    }

    deinit { if let stream { FSEventStreamStop(stream); FSEventStreamInvalidate(stream); FSEventStreamRelease(stream) } }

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

    /// Runs on `queue` (the stream's dispatch queue).
    private func changed(_ paths: [String]) {
        for path in Set(paths) where path.hasSuffix(".jsonl") { read(path) }
        scheduleFlush()
    }

    private func read(_ path: String) {
        guard FileManager.default.fileExists(atPath: path) else { tailer.forget(path); return }
        let session = TranscriptTailer.sessionId(forPath: path)
        for line in tailer.readNewLines(path: path) {
            pending += TranscriptParser.events(in: line, sessionId: session, relativizer: relativizer)
        }
    }

    private func scheduleFlush() {
        guard !flushScheduled, !pending.isEmpty else { return }
        flushScheduled = true
        queue.asyncAfter(deadline: .now() + 0.5) { [self] in flushScheduled = false; flush() }
    }

    private func flush() {
        guard !pending.isEmpty else { return }
        let batch = pending
        pending = []
        deliver(batch)
    }

    /// `<root>/<folder>/<session>.jsonl` files modified within `recentWindow`.
    private func recentTranscripts() -> [String] {
        let fm = FileManager.default
        let cutoff = Date().addingTimeInterval(-recentWindow)
        let folders = (try? fm.contentsOfDirectory(atPath: root)) ?? []
        var out: [String] = []
        for folder in folders {
            let dir = root + "/" + folder
            for name in (try? fm.contentsOfDirectory(atPath: dir)) ?? [] where name.hasSuffix(".jsonl") {
                let path = dir + "/" + name
                if let m = (try? fm.attributesOfItem(atPath: path))?[.modificationDate] as? Date, m > cutoff { out.append(path) }
            }
        }
        return out
    }
}
#endif
