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
    /// Always false. Kept so stored themes and older callers still decode and compile.
    public var scanlines: Bool
    /// Always false. Kept so stored themes and older callers still decode and compile.
    public var glow: Bool
    public var cornerRadius: Double
    public var prefersDark: Bool
    /// Hairline color for cards and panels. Nil draws no border.
    public var border: String? = nil
    /// Text and monospaced font families. Nil uses SF Pro and SF Mono.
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

    // Factory's look (values from factory.ai's CSS): flat near-black or off-white surfaces, 1pt warm-grey
    // hairlines, a 6pt radius, Geist type, ink as the accent and muted state colours. Orange is kept for
    // the one thing that needs attention: a droid waiting on you.
    public static let factory = HUDTheme(id: "factory", name: "Factory Dark", background: "#020202", panel: "#101010",
                                         text: "#EEEEEE", secondaryText: "#A49D9A", accent: "#EEEEEE", running: "#6FAB78",
                                         queued: "#A49D9A", needsInput: "#EF6F2E", idle: "#5C5855", danger: "#D9363E",
                                         monospaced: false, scanlines: false, glow: false, cornerRadius: 6, prefersDark: true,
                                         border: "#2E2C2B", fontFamily: "Geist", monoFontFamily: "Geist Mono",
                                         uppercaseLabels: true, flat: true)
    public static let factoryLight = HUDTheme(id: "factory-light", name: "Factory Light", background: "#F9F9F9", panel: "#FFFFFF",
                                              text: "#1F1D1C", secondaryText: "#5C5855", accent: "#1F1D1C", running: "#4E8A58",
                                              queued: "#8A8380", needsInput: "#EE6018", idle: "#B4AFAC", danger: "#D9363E",
                                              monospaced: false, scanlines: false, glow: false, cornerRadius: 6, prefersDark: false,
                                              border: "#D6D3D2", fontFamily: "Geist", monoFontFamily: "Geist Mono",
                                              uppercaseLabels: true, flat: true)
    public static let highContrast = HUDTheme(id: "contrast", name: "High Contrast", background: "#000000", panel: "#000000",
                                              text: "#FFFFFF", secondaryText: "#E6E6E6", accent: "#3DE0FF", running: "#00FF7F",
                                              queued: "#7DBEFF", needsInput: "#FFFF00", idle: "#C8C8C8", danger: "#FF7A7A",
                                              monospaced: false, scanlines: false, glow: false, cornerRadius: 6, prefersDark: true,
                                              border: "#FFFFFF", flat: true)
    public static let highContrastLight = HUDTheme(id: "contrast-light", name: "High Contrast Light", background: "#FFFFFF", panel: "#FFFFFF",
                                                   text: "#000000", secondaryText: "#1F1F1F", accent: "#0033B3", running: "#005C2E",
                                                   queued: "#0040C0", needsInput: "#7A3500", idle: "#3D3D3D", danger: "#B00020",
                                                   monospaced: false, scanlines: false, glow: false, cornerRadius: 6, prefersDark: false,
                                                   border: "#000000", flat: true)

    // More palettes in the same design language: flat surfaces, 1pt hairlines, small radii, ink as the
    // accent, and orange kept for a droid waiting on you. Each varies the surface, ink, state colours or type.
    public static let warmPaper = HUDTheme(id: "warm-paper", name: "Warm Paper", background: "#F4EFE6", panel: "#FBF8F2",
                                           text: "#2A2420", secondaryText: "#6B6058", accent: "#2A2420", running: "#3D7547",
                                           queued: "#5E5A85", needsInput: "#C24A12", idle: "#857B70", danger: "#B3261E",
                                           monospaced: false, scanlines: false, glow: false, cornerRadius: 4, prefersDark: false,
                                           border: "#DDD3C4", fontFamily: "Iowan Old Style", monoFontFamily: "Geist Mono",
                                           uppercaseLabels: true, flat: true)
    public static let nord = HUDTheme(id: "nord", name: "Nord", background: "#2E3440", panel: "#3B4252",
                                      text: "#ECEFF4", secondaryText: "#C0C8D6", accent: "#ECEFF4", running: "#A3BE8C",
                                      queued: "#88A8C8", needsInput: "#E0906E", idle: "#8A93A6", danger: "#E07A84",
                                      monospaced: false, scanlines: false, glow: false, cornerRadius: 6, prefersDark: true,
                                      border: "#4C566A", uppercaseLabels: true, flat: true)
    public static let amberMono = HUDTheme(id: "amber-mono", name: "Amber Terminal", background: "#120C02", panel: "#1B1305",
                                           text: "#FFC24D", secondaryText: "#C9933A", accent: "#FFC24D", running: "#E8E07A",
                                           queued: "#B89A6A", needsInput: "#FF4F1A", idle: "#8A6A30", danger: "#FF4D8A",
                                           monospaced: true, scanlines: false, glow: false, cornerRadius: 2, prefersDark: true,
                                           border: "#5A4318", fontFamily: "Geist Mono", monoFontFamily: "Geist Mono",
                                           uppercaseLabels: true, flat: true)
    public static let greenMono = HUDTheme(id: "green-mono", name: "Green Phosphor", background: "#020A03", panel: "#06140A",
                                           text: "#8CFFA0", secondaryText: "#52C96A", accent: "#8CFFA0", running: "#C8FF8A",
                                           queued: "#6FB8A8", needsInput: "#FF8A3D", idle: "#3F8A50", danger: "#FF6464",
                                           monospaced: true, scanlines: false, glow: false, cornerRadius: 2, prefersDark: true,
                                           border: "#235A30", fontFamily: "Geist Mono", monoFontFamily: "Geist Mono",
                                           uppercaseLabels: true, flat: true)
    public static let solarizedDark = HUDTheme(id: "solarized-dark", name: "Solarized Dark", background: "#002B36", panel: "#073642",
                                               text: "#EEE8D5", secondaryText: "#93A1A1", accent: "#EEE8D5", running: "#9DB022",
                                               queued: "#3B9BE0", needsInput: "#E8622A", idle: "#6E8890", danger: "#EE4A45",
                                               monospaced: false, scanlines: false, glow: false, cornerRadius: 4, prefersDark: true,
                                               border: "#174652", uppercaseLabels: true, flat: true)
    public static let solarizedLight = HUDTheme(id: "solarized-light", name: "Solarized Light", background: "#FDF6E3", panel: "#FFFBEF",
                                                text: "#073642", secondaryText: "#4E646B", accent: "#073642", running: "#556A00",
                                                queued: "#1C69A0", needsInput: "#B03F0E", idle: "#788787", danger: "#B8261F",
                                                monospaced: false, scanlines: false, glow: false, cornerRadius: 4, prefersDark: false,
                                                border: "#E4DCC4", uppercaseLabels: true, flat: true)
    public static let rose = HUDTheme(id: "rose", name: "Rosé", background: "#1E1420", panel: "#281A2A",
                                      text: "#F7D9E7", secondaryText: "#CDA2BA", accent: "#F7D9E7", running: "#9CCFD8",
                                      queued: "#B9A7E7", needsInput: "#FF8A4C", idle: "#8F6A85", danger: "#FF5C8A",
                                      monospaced: false, scanlines: false, glow: false, cornerRadius: 6, prefersDark: true,
                                      border: "#4A2E44", fontFamily: "Geist", monoFontFamily: "Geist Mono",
                                      uppercaseLabels: true, flat: true)
    public static let graphite = HUDTheme(id: "graphite", name: "Graphite", background: "#151A21", panel: "#1D242E",
                                          text: "#DCE4EE", secondaryText: "#9AA9BA", accent: "#DCE4EE", running: "#7FC69A",
                                          queued: "#7FA6D8", needsInput: "#F07A35", idle: "#6F7F92", danger: "#EE6A62",
                                          monospaced: false, scanlines: false, glow: false, cornerRadius: 4, prefersDark: true,
                                          border: "#2E3B4B", monoFontFamily: "Geist Mono", uppercaseLabels: true, flat: true)

    /// The palettes beyond Factory and the accessible themes, in picker order.
    public static let palettes: [HUDTheme] = [.graphite, .nord, .solarizedDark, .solarizedLight, .rose, .warmPaper,
                                              .amberMono, .greenMono]

    public static let all: [HUDTheme] = [.factory, .factoryLight, .highContrast, .highContrastLight] + palettes
    public static let defaultTheme = HUDTheme.factory

    /// Ids of themes that were removed, mapped to the closest theme that remains, so saved settings
    /// and `--theme` arguments from older builds keep working.
    public static let retiredThemeIds: [String: String] = [
        "midnight": "factory", "glass": "factory", "phosphor": "factory", "crt": "factory", "tron": "factory",
        "amber": "factory", "synthwave": "factory", "paper": "factory-light", "daylight": "factory-light",
    ]

    public static func named(_ id: String) -> HUDTheme {
        let id = id.lowercased()
        let resolved = retiredThemeIds[id] ?? id
        return all.first { $0.id == resolved } ?? defaultTheme
    }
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
