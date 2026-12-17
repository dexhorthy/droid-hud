import Foundation

/// Color palettes and styling knobs. Colors are hex strings so the core stays UI-framework free.
public struct HUDTheme: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var background: String
    public var panel: String
    public var text: String
    public var secondaryText: String
    public var accent: String
    public var running: String
    public var queued: String
    public var needsInput: String
    public var idle: String
    public var danger: String
    public var monospaced: Bool
    public var scanlines: Bool
    public var glow: Bool
    public var cornerRadius: Double
    public var prefersDark: Bool

    public func color(for state: DroidState) -> String {
        switch state {
        case .needsInput: return needsInput
        case .running: return running
        case .queued: return queued
        case .idle, .archived: return idle
        }
    }

    public static let midnight = HUDTheme(id: "midnight", name: "Midnight Glass", background: "#0B0D14", panel: "#151927",
                                          text: "#F2F4FF", secondaryText: "#8A90A8", accent: "#7C5CFF", running: "#3DDC97",
                                          queued: "#5AA9FF", needsInput: "#FFB020", idle: "#6B7088", danger: "#FF5C7A",
                                          monospaced: false, scanlines: false, glow: false, cornerRadius: 14, prefersDark: true)
    public static let phosphor = HUDTheme(id: "phosphor", name: "Phosphor (Retro HUD)", background: "#020A04", panel: "#041A0B",
                                          text: "#7CFF9B", secondaryText: "#2FA552", accent: "#39FF6A", running: "#39FF6A",
                                          queued: "#B6FF3B", needsInput: "#FFD23F", idle: "#1F6B33", danger: "#FF4040",
                                          monospaced: true, scanlines: true, glow: true, cornerRadius: 4, prefersDark: true)
    public static let amber = HUDTheme(id: "amber", name: "Amber Terminal", background: "#0F0800", panel: "#1C1000",
                                       text: "#FFB347", secondaryText: "#B3742A", accent: "#FF9F1C", running: "#FFC857",
                                       queued: "#FF9F1C", needsInput: "#FF5E5B", idle: "#6E4A1F", danger: "#FF3B30",
                                       monospaced: true, scanlines: true, glow: true, cornerRadius: 4, prefersDark: true)
    public static let synthwave = HUDTheme(id: "synthwave", name: "Synthwave", background: "#12002B", panel: "#200A40",
                                           text: "#FDE7FF", secondaryText: "#B48AD9", accent: "#FF2E97", running: "#00F0FF",
                                           queued: "#9D4EDD", needsInput: "#FFE66D", idle: "#5C4B7A", danger: "#FF2E63",
                                           monospaced: false, scanlines: false, glow: true, cornerRadius: 12, prefersDark: true)
    public static let paper = HUDTheme(id: "paper", name: "Paper", background: "#F7F5F0", panel: "#FFFFFF",
                                       text: "#1C1C1E", secondaryText: "#6E6E73", accent: "#5B4BDB", running: "#1E9E5A",
                                       queued: "#2F7FD8", needsInput: "#D97706", idle: "#A1A1A6", danger: "#D92D4B",
                                       monospaced: false, scanlines: false, glow: false, cornerRadius: 12, prefersDark: false)
    public static let factory = HUDTheme(id: "factory", name: "Factory Orange", background: "#0E0E0E", panel: "#1A1A1A",
                                         text: "#F5F5F5", secondaryText: "#9A9A9A", accent: "#EE6018", running: "#EE6018",
                                         queued: "#F2A65A", needsInput: "#FFD166", idle: "#5E5E5E", danger: "#FF4D4D",
                                         monospaced: false, scanlines: false, glow: false, cornerRadius: 10, prefersDark: true)

    public static let all: [HUDTheme] = [.midnight, .phosphor, .amber, .synthwave, .factory, .paper]

    public static func named(_ id: String) -> HUDTheme { all.first { $0.id == id } ?? .midnight }
}

/// Parses "#RRGGBB" / "#RRGGBBAA" into 0...1 components.
public struct RGBA: Hashable, Sendable {
    public var r: Double, g: Double, b: Double, a: Double

    public init?(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespaces)
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6 || s.count == 8, let v = UInt64(s, radix: 16) else { return nil }
        if s.count == 6 {
            r = Double((v >> 16) & 0xFF) / 255; g = Double((v >> 8) & 0xFF) / 255; b = Double(v & 0xFF) / 255; a = 1
        } else {
            r = Double((v >> 24) & 0xFF) / 255; g = Double((v >> 16) & 0xFF) / 255; b = Double((v >> 8) & 0xFF) / 255; a = Double(v & 0xFF) / 255
        }
    }
}
