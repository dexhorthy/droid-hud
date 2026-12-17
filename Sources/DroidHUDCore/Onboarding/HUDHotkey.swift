import Foundation

/// The global shortcut that shows and hides the HUD. Stored as key + modifiers so the app can
/// map it to Carbon key codes; the core only knows names and display strings.
public struct HUDHotkey: Codable, Hashable, Sendable, Identifiable {
    public enum Key: String, Codable, CaseIterable, Sendable {
        case d, h, period, space
        public var symbol: String {
            switch self {
            case .d: return "D"
            case .h: return "H"
            case .period: return "."
            case .space: return "Space"
            }
        }
    }

    public struct Modifiers: OptionSet, Codable, Hashable, Sendable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let control = Modifiers(rawValue: 1 << 0)
        public static let option = Modifiers(rawValue: 1 << 1)
        public static let shift = Modifiers(rawValue: 1 << 2)
        public static let command = Modifiers(rawValue: 1 << 3)

        /// Apple's order: ⌃⌥⇧⌘.
        public var symbols: String {
            var s = ""
            if contains(.control) { s += "⌃" }
            if contains(.option) { s += "⌥" }
            if contains(.shift) { s += "⇧" }
            if contains(.command) { s += "⌘" }
            return s
        }
    }

    public var key: Key
    public var modifiers: Modifiers

    public init(_ key: Key, _ modifiers: Modifiers) {
        self.key = key
        self.modifiers = modifiers
    }

    public var id: String { "\(modifiers.rawValue)-\(key.rawValue)" }
    /// "⌥⌘D", "⌃⌥Space".
    public var display: String { modifiers.symbols + key.symbol }

    public static let `default` = HUDHotkey(.d, [.option, .command])

    /// The choices offered in onboarding and Settings. None collides with the app's other
    /// shortcuts (⌥⌘K palette, ⌥⌘J next droid, ⌥⌘B popover) or common system ones.
    public static let presets: [HUDHotkey] = [
        .default,
        HUDHotkey(.d, [.control, .option]),
        HUDHotkey(.space, [.control, .option]),
        HUDHotkey(.h, [.control, .option, .command]),
        HUDHotkey(.period, [.option, .command]),
    ]

    /// The app's other global shortcuts, as display strings.
    public static let otherAppShortcuts = ["⌥⌘K", "⌥⌘J", "⌥⌘B"]
}
