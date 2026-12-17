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
    /// Hairline color for cards and panels. Nil draws no border.
    public var border: String? = nil
    /// Text and monospaced font families bundled with the app (Geist). Nil uses the system fonts.
    public var fontFamily: String? = nil
    public var monoFontFamily: String? = nil
    /// Section titles, buttons and badges in small uppercase monospaced type.
    public var uppercaseLabels: Bool? = nil
    /// Opaque surfaces, no gradients or translucency.
    public var flat: Bool? = nil

    public var isFlat: Bool { flat ?? false }
    public var usesUppercaseLabels: Bool { uppercaseLabels ?? false }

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
                                       queued: "#2F7FD8", needsInput: "#C46A05", idle: "#A1A1A6", danger: "#D92D4B",
                                       monospaced: false, scanlines: false, glow: false, cornerRadius: 12, prefersDark: false)
    // The Factory themes follow factory.ai: Geist type, warm neutrals, hairline borders, small radii,
    // and orange kept for the one thing that needs attention (a droid waiting on you).
    public static let factory = HUDTheme(id: "factory", name: "Factory Dark", background: "#020202", panel: "#101010",
                                         text: "#F4F1EF", secondaryText: "#8A8380", accent: "#F4F1EF", running: "#3FB97A",
                                         queued: "#A49D9A", needsInput: "#EF6F2E", idle: "#5C5855", danger: "#E5484D",
                                         monospaced: false, scanlines: false, glow: false, cornerRadius: 4, prefersDark: true,
                                         border: "#2E2C2B", fontFamily: "Geist", monoFontFamily: "Geist Mono",
                                         uppercaseLabels: true, flat: true)
    public static let factoryLight = HUDTheme(id: "factory-light", name: "Factory Light", background: "#F9F9F9", panel: "#FFFFFF",
                                              text: "#1D1A18", secondaryText: "#77716F", accent: "#1D1A18", running: "#1F8F57",
                                              queued: "#948E8B", needsInput: "#EE6018", idle: "#B4AFAC", danger: "#D93036",
                                              monospaced: false, scanlines: false, glow: false, cornerRadius: 4, prefersDark: false,
                                              border: "#D6D3D2", fontFamily: "Geist", monoFontFamily: "Geist Mono",
                                              uppercaseLabels: true, flat: true)

    public static let crt = HUDTheme(id: "crt", name: "CRT Holo (Sci-Fi HUD)", background: "#01080C", panel: "#041820",
                                     text: "#BFFBFF", secondaryText: "#5FC3D0", accent: "#00E5FF", running: "#00FFC6",
                                     queued: "#6AB0FF", needsInput: "#FFC400", idle: "#4C8A94", danger: "#FF4F7B",
                                     monospaced: true, scanlines: true, glow: true, cornerRadius: 2, prefersDark: true)
    public static let tron = HUDTheme(id: "tron", name: "Grid (Tron)", background: "#000306", panel: "#03111A",
                                      text: "#DFFCFF", secondaryText: "#7CC3D4", accent: "#2CF6FF", running: "#2CF6FF",
                                      queued: "#4D95FF", needsInput: "#FF9E2C", idle: "#4F7C8A", danger: "#FF4545",
                                      monospaced: false, scanlines: false, glow: true, cornerRadius: 3, prefersDark: true)
    public static let glass = HUDTheme(id: "glass", name: "Minimal Glass", background: "#161821", panel: "#22252F",
                                       text: "#F5F6FA", secondaryText: "#A3A8BA", accent: "#A5B4FC", running: "#86EFAC",
                                       queued: "#93C5FD", needsInput: "#FCD34D", idle: "#868B9E", danger: "#FCA5A5",
                                       monospaced: false, scanlines: false, glow: false, cornerRadius: 18, prefersDark: true)
    public static let highContrast = HUDTheme(id: "contrast", name: "High Contrast", background: "#000000", panel: "#000000",
                                              text: "#FFFFFF", secondaryText: "#E6E6E6", accent: "#3DE0FF", running: "#00FF7F",
                                              queued: "#7DBEFF", needsInput: "#FFFF00", idle: "#C8C8C8", danger: "#FF7A7A",
                                              monospaced: false, scanlines: false, glow: false, cornerRadius: 6, prefersDark: true)
    public static let daylight = HUDTheme(id: "daylight", name: "Daylight", background: "#EEF2F7", panel: "#FFFFFF",
                                          text: "#0F172A", secondaryText: "#475569", accent: "#4F46E5", running: "#047857",
                                          queued: "#1D4ED8", needsInput: "#B45309", idle: "#64748B", danger: "#BE123C",
                                          monospaced: false, scanlines: false, glow: false, cornerRadius: 14, prefersDark: false)
    public static let highContrastLight = HUDTheme(id: "contrast-light", name: "High Contrast Light", background: "#FFFFFF", panel: "#FFFFFF",
                                                   text: "#000000", secondaryText: "#1F1F1F", accent: "#0033B3", running: "#005C2E",
                                                   queued: "#0040C0", needsInput: "#7A3500", idle: "#3D3D3D", danger: "#B00020",
                                                   monospaced: false, scanlines: false, glow: false, cornerRadius: 6, prefersDark: false)

    public static let all: [HUDTheme] = [.factory, .factoryLight, .midnight, .glass, .phosphor, .crt, .tron, .amber,
                                         .synthwave, .paper, .daylight, .highContrast, .highContrastLight]
    public static let defaultTheme = HUDTheme.factory

    public static func named(_ id: String) -> HUDTheme { all.first { $0.id == id } ?? defaultTheme }
}

extension RGBA {
    /// WCAG relative luminance, used to pick black or white text on a filled control.
    public var luminance: Double {
        func lin(_ c: Double) -> Double { c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
    }

    public var prefersDarkText: Bool { luminance > 0.35 }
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
