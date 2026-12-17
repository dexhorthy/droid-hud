import Foundation
#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif

/// Reads only the bytes appended to transcript files since the last read and returns whole lines.
/// A file seen for the first time starts from its last `seedBytes`, so recent history shows at once
/// without reading whole transcripts. Not thread-safe: use it from one queue.
///
/// Only `<root>/<folder>/<name>.jsonl` is read, where the folder is a real folder and the file a regular
/// file, never through a symlink. Pipes and devices are refused without blocking, and I/O errors end
/// the read instead of raising.
public final class TranscriptTailer {
    private struct FileState {
        var offset: UInt64
        var carry = Data()
        /// Drop bytes up to the next newline (after starting mid-line or dropping an oversized line).
        var skipping: Bool
    }

    public let root: String
    public let seedBytes: UInt64
    public let maxLineBytes: Int
    private var files: [String: FileState] = [:]

    public init(root: String, seedBytes: Int = 64 * 1024, maxLineBytes: Int = 4 * 1024 * 1024) {
        var r = root
        while r.count > 1 && r.hasSuffix("/") { r.removeLast() }
        self.root = r
        self.seedBytes = UInt64(max(0, seedBytes))
        self.maxLineBytes = max(1, maxLineBytes)
    }

    /// The session id a transcript path belongs to: its file name without `.jsonl`.
    public static func sessionId(forPath path: String) -> String {
        ((path as NSString).lastPathComponent as NSString).deletingPathExtension
    }

    public var trackedPaths: [String] { Array(files.keys) }

    /// Whether `root` is a real folder (not a symlink).
    public var rootExists: Bool { Self.fileType(root) == S_IFDIR }

    public func forget(_ path: String) { files[path] = nil }

    /// Whether `path` names a transcript directly inside a real (not symlinked) folder of `root`.
    public func isTranscriptPath(_ path: String) -> Bool {
        guard path.hasPrefix(root + "/"), path.hasSuffix(".jsonl") else { return false }
        let parts = path.dropFirst(root.count + 1).split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 2, parts.allSatisfy({ !$0.isEmpty && $0 != "." && $0 != ".." }) else { return false }
        return Self.fileType(root + "/" + parts[0]) == S_IFDIR
    }

    /// Transcripts under `root` modified after `since`, without following links.
    public func recentTranscripts(since: Date) -> [String] {
        let fm = FileManager.default
        var out: [String] = []
        for folder in (try? fm.contentsOfDirectory(atPath: root)) ?? [] {
            let dir = root + "/" + folder
            guard Self.fileType(dir) == S_IFDIR else { continue }
            for name in (try? fm.contentsOfDirectory(atPath: dir)) ?? [] where name.hasSuffix(".jsonl") {
                var st = stat()
                let path = dir + "/" + name
                guard lstat(path, &st) == 0, st.st_mode & S_IFMT == S_IFREG,
                      Double(Self.mtime(st)) > since.timeIntervalSince1970 else { continue }
                out.append(path)
            }
        }
        return out
    }

    /// Complete new lines in `path` since the last call. A file that shrank is read again from its seed.
    public func readNewLines(path: String) -> [Data] {
        guard isTranscriptPath(path), let handle = openTranscript(path) else { files[path] = nil; return [] }
        defer { try? handle.close() }
        do {
            let size = try handle.seekToEnd()
            var state = files[path] ?? seed(size: size)
            if size < state.offset { state = seed(size: size) }
            // Far behind (a huge write): jump ahead rather than read it all.
            if size - state.offset > max(seedBytes, UInt64(maxLineBytes)) * 4 { state = seed(size: size) }
            guard size > state.offset else { files[path] = state; return [] }
            try handle.seek(toOffset: state.offset)
            let chunk = try handle.read(upToCount: Int(size - state.offset)) ?? Data()
            state.offset += UInt64(chunk.count)
            let lines = split(chunk, state: &state)
            files[path] = state
            return lines
        } catch {
            files[path] = nil
            return []
        }
    }

    /// The first line of `path` if it ends within `limit` bytes (the transcript's `session_start`).
    public func firstLine(path: String, limit: Int = 64 * 1024) -> Data? {
        guard isTranscriptPath(path), let handle = openTranscript(path) else { return nil }
        defer { try? handle.close() }
        guard let head = try? handle.read(upToCount: limit), let nl = head.firstIndex(of: 0x0A) else { return nil }
        return head[head.startIndex..<nl]
    }

    private func seed(size: UInt64) -> FileState {
        let start = size > seedBytes ? size - seedBytes : 0
        return FileState(offset: start, skipping: start > 0)
    }

    private func split(_ chunk: Data, state: inout FileState) -> [Data] {
        var lines: [Data] = []
        var start = chunk.startIndex
        while let nl = chunk[start...].firstIndex(of: 0x0A) {
            if state.skipping {
                state.skipping = false
            } else if state.carry.count + (nl - start) <= maxLineBytes {
                var line = state.carry
                line.append(chunk[start..<nl])
                if !line.isEmpty { lines.append(line) }
            }
            state.carry = Data()
            start = chunk.index(after: nl)
        }
        if !state.skipping {
            state.carry.append(chunk[start...])
            if state.carry.count > maxLineBytes { state.carry = Data(); state.skipping = true }
        }
        return lines
    }

    // MARK: Files

    /// Opens `<root>/<folder>/<name>` as a regular file. The folder is opened first without following a
    /// link and the file is opened relative to it, so neither part can be swapped for a symlink in between;
    /// a pipe or device is refused without blocking.
    private func openTranscript(_ path: String) -> FileHandle? {
        let parts = path.dropFirst(root.count + 1).split(separator: "/")
        guard parts.count == 2 else { return nil }
        let dir = open(root + "/" + parts[0], O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC)
        guard dir >= 0 else { return nil }
        defer { close(dir) }
        let fd = openat(dir, String(parts[1]), O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC)
        guard fd >= 0 else { return nil }
        var st = stat()
        guard fstat(fd, &st) == 0, st.st_mode & S_IFMT == S_IFREG else { close(fd); return nil }
        return FileHandle(fileDescriptor: fd, closeOnDealloc: true)
    }

    static func fileType(_ path: String) -> mode_t? {
        var st = stat()
        guard lstat(path, &st) == 0 else { return nil }
        return st.st_mode & S_IFMT
    }

    private static func mtime(_ st: stat) -> Int {
        #if canImport(Darwin)
        return Int(st.st_mtimespec.tv_sec)
        #else
        return Int(st.st_mtim.tv_sec)
        #endif
    }
}

/// Turns transcript files into tool events: tails each file, remembers each session's working folder
/// from its first line, and parses new lines. Not thread-safe: use it from one queue.
public final class TranscriptReader {
    public let tailer: TranscriptTailer
    private let relativizer: PathRelativizer
    private var cwds: [String: String?] = [:]

    public init(root: String, home: String = NSHomeDirectory(), seedBytes: Int = 64 * 1024) {
        tailer = TranscriptTailer(root: root, seedBytes: seedBytes)
        relativizer = PathRelativizer(home: home)
    }

    /// Tool events from lines appended to `path` since the last read.
    public func read(_ path: String) -> [ToolEvent] {
        let lines = tailer.readNewLines(path: path)
        guard !lines.isEmpty else {
            if !tailer.trackedPaths.contains(path) { cwds[path] = nil }
            return []
        }
        if cwds[path] == nil {
            cwds[path] = .some(tailer.firstLine(path: path).flatMap(TranscriptParser.sessionCwd(in:)))
        }
        let cwd = cwds[path] ?? nil
        let session = TranscriptTailer.sessionId(forPath: path)
        return lines.flatMap { TranscriptParser.events(in: $0, sessionId: session, relativizer: relativizer, cwd: cwd) }
    }

    /// Events from transcripts written since `since`, read from their seeds.
    public func readRecent(since: Date) -> [ToolEvent] {
        tailer.recentTranscripts(since: since).flatMap(read)
    }
}

/// Which feed is current. Every start takes a new generation and empties the ring; batches from an
/// older generation (a watcher stopped while its work was still queued) are dropped, so live events
/// can't land in demo mode after a toggle.
public struct EventFeedGate: Sendable {
    public private(set) var generation = 0
    public private(set) var ring: EventRing

    public init(capacity: Int = 2000) { ring = EventRing(capacity: capacity) }

    /// Starts a new feed and returns its token.
    public mutating func begin() -> Int {
        generation += 1
        ring.removeAll()
        return generation
    }

    /// Adds `events` if they come from the current feed; returns whether anything was added.
    @discardableResult
    public mutating func accept(_ events: [ToolEvent], from token: Int) -> Bool {
        guard token == generation, !events.isEmpty else { return false }
        return ring.append(events) > 0
    }
}
