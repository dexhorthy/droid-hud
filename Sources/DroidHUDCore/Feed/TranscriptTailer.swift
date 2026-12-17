import Foundation

/// Reads only the bytes appended to transcript files since the last read and returns whole lines.
/// A file seen for the first time starts from its last `seedBytes`, so recent history shows at once
/// without reading whole transcripts. Not thread-safe: use it from one queue.
public final class TranscriptTailer {
    private struct FileState {
        var offset: UInt64
        var carry = Data()
        /// Drop bytes up to the next newline (after starting mid-line or dropping an oversized line).
        var skipping: Bool
    }

    public let seedBytes: UInt64
    public let maxLineBytes: Int
    private var files: [String: FileState] = [:]

    public init(seedBytes: Int = 64 * 1024, maxLineBytes: Int = 4 * 1024 * 1024) {
        self.seedBytes = UInt64(max(0, seedBytes))
        self.maxLineBytes = max(1, maxLineBytes)
    }

    /// The session id a transcript path belongs to: its file name without `.jsonl`.
    public static func sessionId(forPath path: String) -> String {
        ((path as NSString).lastPathComponent as NSString).deletingPathExtension
    }

    public var trackedPaths: [String] { Array(files.keys) }

    public func forget(_ path: String) { files[path] = nil }

    /// Complete new lines in `path` since the last call. A file that shrank is read again from its seed.
    public func readNewLines(path: String) -> [Data] {
        guard let handle = FileHandle(forReadingAtPath: path) else { files[path] = nil; return [] }
        defer { try? handle.close() }
        let size = handle.seekToEndOfFile()
        var state = files[path] ?? seed(size: size)
        if size < state.offset { state = seed(size: size) }
        // More than a seed's worth behind (a huge write): jump ahead rather than read it all.
        if size - state.offset > max(seedBytes, UInt64(maxLineBytes)) * 4 { state = seed(size: size) }
        guard size > state.offset else { files[path] = state; return [] }
        handle.seek(toFileOffset: state.offset)
        let chunk = handle.readData(ofLength: Int(size - state.offset))
        state.offset += UInt64(chunk.count)
        let lines = split(chunk, state: &state)
        files[path] = state
        return lines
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
            } else {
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
}
