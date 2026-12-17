import Foundation
#if canImport(Glibc)
import Glibc
#elseif canImport(Darwin)
import Darwin
#endif

/// Raw-mode terminal on the alternate screen, using only termios and ANSI escapes.
public final class Terminal {
    private var original = termios()
    private var active = false
    let input: Int32 = STDIN_FILENO
    let output: Int32 = STDOUT_FILENO

    public init() {}

    public static var isInteractive: Bool { isatty(STDIN_FILENO) != 0 && isatty(STDOUT_FILENO) != 0 }

    public func enter(mouse: Bool = false) {
        guard !active else { return }
        tcgetattr(input, &original)
        var raw = original
        cfmakeraw(&raw)
        // Keep output post-processing off (cfmakeraw does) and let reads block; poll decides when to read.
        tcsetattr(input, TCSAFLUSH, &raw)
        active = true
        Terminal.saved = original
        atexit { Terminal.restoreSaved() }
        write("\u{1B}[22;0t\u{1B}[?1049h\u{1B}[?25l\u{1B}[?7l\u{1B}[H\u{1B}[2J" + (mouse ? "\u{1B}[?1000h\u{1B}[?1006h" : ""))
    }

    public func leave() {
        guard active else { return }
        write(Terminal.resetSequence)
        tcsetattr(input, TCSAFLUSH, &original)
        active = false
        Terminal.saved = nil
    }

    /// Leaves the alternate screen and restores the window title saved on entry (xterm's title
    /// stack; terminals without one ignore it).
    static let resetSequence = "\u{1B}[?1006l\u{1B}[?1000l\u{1B}[0m\u{1B}[?7h\u{1B}[?25h\u{1B}[?1049l\u{1B}[23;0t"

    nonisolated(unsafe) static var saved: termios?
    static func restoreSaved() {
        guard var t = saved else { return }
        _ = resetSequence.withCString { Glibc_or_Darwin_write(STDOUT_FILENO, $0, strlen($0)) }
        tcsetattr(STDIN_FILENO, TCSAFLUSH, &t)
    }

    public func write(_ s: String) {
        var data = Array(s.utf8)
        var offset = 0
        while offset < data.count {
            let n = data.withUnsafeMutableBytes { buf in
                Glibc_or_Darwin_write(output, buf.baseAddress! + offset, buf.count - offset)
            }
            if n <= 0 { if errno == EINTR || errno == EAGAIN { continue }; break }
            offset += n
        }
    }

    public var size: (width: Int, height: Int) {
        var w = winsize()
        if ioctl(output, UInt(TIOCGWINSZ), &w) == 0, w.ws_col > 0, w.ws_row > 0 { return (Int(w.ws_col), Int(w.ws_row)) }
        let env = ProcessInfo.processInfo.environment
        return (Int(env["COLUMNS"] ?? "") ?? 100, Int(env["LINES"] ?? "") ?? 30)
    }

    /// Bytes typed so far, waiting up to `timeoutMs` for the first one.
    public func read(timeoutMs: Int32) -> [UInt8] {
        var fds = pollfd(fd: input, events: Int16(POLLIN), revents: 0)
        guard poll(&fds, 1, timeoutMs) > 0, fds.revents & Int16(POLLIN) != 0 else { return [] }
        var buf = [UInt8](repeating: 0, count: 256)
        let n = buf.withUnsafeMutableBytes { Glibc_or_Darwin_read(input, $0.baseAddress!, 256) }
        return n > 0 ? Array(buf.prefix(n)) : []
    }
}

@inline(__always) func Glibc_or_Darwin_write(_ fd: Int32, _ buf: UnsafeRawPointer, _ n: Int) -> Int {
    #if canImport(Glibc)
    return Glibc.write(fd, buf, n)
    #else
    return Darwin.write(fd, buf, n)
    #endif
}

@inline(__always) func Glibc_or_Darwin_read(_ fd: Int32, _ buf: UnsafeMutableRawPointer, _ n: Int) -> Int {
    #if canImport(Glibc)
    return Glibc.read(fd, buf, n)
    #else
    return Darwin.read(fd, buf, n)
    #endif
}
