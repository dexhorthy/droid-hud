import Foundation

public enum Key: Hashable, Sendable {
    case char(Character)
    case ctrl(Character)
    case enter, escape, tab, backTab, backspace, delete
    case up, down, left, right, home, end, pageUp, pageDown
    case mouse(Mouse)
    case unknown
}

/// A mouse report (SGR 1006 encoding), with 0-based cell coordinates.
public struct Mouse: Hashable, Sendable {
    public enum Action: Hashable, Sendable { case press, release, wheelUp, wheelDown, other }
    public var action: Action
    public var button: Int
    public var x: Int
    public var y: Int
    public init(_ action: Action, button: Int = 0, x: Int, y: Int) { self.action = action; self.button = button; self.x = x; self.y = y }
}

/// Turns raw terminal bytes into keys. Holds on to a partial escape sequence or UTF-8
/// character until the rest arrives; `flush` turns a lone ESC into the Escape key.
public struct KeyParser: Sendable {
    private var pending: [UInt8] = []

    public init() {}

    public var hasPending: Bool { !pending.isEmpty }

    public mutating func feed(_ bytes: [UInt8]) -> [Key] {
        pending += bytes
        var keys: [Key] = []
        while !pending.isEmpty {
            guard let (key, used) = Self.parse(pending) else { break }
            keys.append(key)
            pending.removeFirst(used)
        }
        return keys
    }

    /// Called when no more bytes arrived shortly after a lone ESC.
    public mutating func flush() -> [Key] {
        defer { pending = [] }
        if pending == [0x1B] { return [.escape] }
        return pending.isEmpty ? [] : [.unknown]
    }

    /// One key from the front of `b` and the bytes it used, or nil if `b` is an incomplete sequence.
    static func parse(_ b: [UInt8]) -> (Key, Int)? {
        let c = b[0]
        switch c {
        case 0x1B:
            guard b.count > 1 else { return nil }
            if b[1] == 0x5B || b[1] == 0x4F { return parseCSI(b) }
            if b[1] == 0x1B { return (.escape, 1) }
            // Alt+key: treat as the key itself.
            return parse(Array(b.dropFirst())).map { ($0.0, $0.1 + 1) }
        case 0x0D, 0x0A: return (.enter, 1)
        case 0x09: return (.tab, 1)
        case 0x7F, 0x08: return (.backspace, 1)
        case 0x01...0x1A: return (.ctrl(Character(UnicodeScalar(c + 0x60))), 1)
        case 0x00..<0x20: return (.unknown, 1)
        default:
            let len = c < 0x80 ? 1 : (c >= 0xF0 ? 4 : (c >= 0xE0 ? 3 : (c >= 0xC0 ? 2 : 1)))
            guard b.count >= len else { return nil }
            if let s = String(bytes: b[0..<len], encoding: .utf8), let ch = s.first { return (.char(ch), len) }
            return (.unknown, len)
        }
    }

    static func parseCSI(_ b: [UInt8]) -> (Key, Int)? {
        // ESC [ params final  or  ESC O final
        var i = 2
        while i < b.count {
            let x = b[i]
            if x >= 0x40 && x <= 0x7E {
                let params = String(decoding: b[2..<i], as: UTF8.self)
                if params.hasPrefix("<"), x == 0x4D || x == 0x6D { return (Self.mouse(params.dropFirst(), release: x == 0x6D), i + 1) }
                let key: Key
                switch x {
                case 0x41: key = .up
                case 0x42: key = .down
                case 0x43: key = .right
                case 0x44: key = .left
                case 0x48: key = .home
                case 0x46: key = .end
                case 0x5A: key = .backTab
                case 0x7E:
                    switch params.split(separator: ";").first ?? "" {
                    case "1", "7": key = .home
                    case "4", "8": key = .end
                    case "3": key = .delete
                    case "5": key = .pageUp
                    case "6": key = .pageDown
                    default: key = .unknown
                    }
                default: key = .unknown
                }
                return (key, i + 1)
            }
            i += 1
            if i > 32 { return (.unknown, i) }
        }
        return nil
    }

    /// `ESC [ < b ; x ; y M` (press) or `m` (release); x and y are 1-based on the wire.
    static func mouse(_ params: Substring, release: Bool) -> Key {
        let n = params.split(separator: ";").compactMap { Int($0) }
        guard n.count == 3 else { return .unknown }
        let b = n[0], x = n[1] - 1, y = n[2] - 1
        let action: Mouse.Action
        if b & 64 != 0 { action = b & 1 == 0 ? .wheelUp : .wheelDown }
        else if b & 32 != 0 { action = .other }
        else { action = release ? .release : .press }
        return .mouse(Mouse(action, button: b & 3, x: x, y: y))
    }
}
