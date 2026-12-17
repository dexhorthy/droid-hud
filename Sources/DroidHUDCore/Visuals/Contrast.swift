import Foundation

/// WCAG 2.x contrast math on the theme's hex colors.
public enum Contrast {
    /// Relative luminance of an sRGB color, 0 (black) to 1 (white). Alpha is ignored.
    public static func luminance(_ hex: String) -> Double {
        guard let c = RGBA(hex: hex) else { return 0 }
        func lin(_ v: Double) -> Double { v <= 0.03928 ? v / 12.92 : pow((v + 0.055) / 1.055, 2.4) }
        return 0.2126 * lin(c.r) + 0.7152 * lin(c.g) + 0.0722 * lin(c.b)
    }

    /// Contrast ratio between two colors, 1 to 21.
    public static func ratio(_ a: String, _ b: String) -> Double {
        let la = luminance(a), lb = luminance(b)
        return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
    }

    /// Linear blend from `a` (t = 0) to `b` (t = 1), as "#RRGGBB".
    public static func mix(_ a: String, _ b: String, _ t: Double) -> String {
        guard let x = RGBA(hex: a), let y = RGBA(hex: b) else { return a }
        let k = min(1, max(0, t))
        func ch(_ p: Double, _ q: Double) -> Int { Int((p + (q - p) * k) * 255 + 0.5) }
        return String(format: "#%02X%02X%02X", ch(x.r, y.r), ch(x.g, y.g), ch(x.b, y.b))
    }

    /// The smallest blend of `fg` toward black or white (whichever contrasts with `bg`) that reaches `minimum`.
    public static func ensure(_ fg: String, on bg: String, minimum: Double) -> String {
        if ratio(fg, bg) >= minimum { return fg }
        let target = luminance(bg) > 0.18 ? "#000000" : "#FFFFFF"
        var step = 0.05
        while step <= 1.0001 {
            let c = mix(fg, target, step)
            if ratio(c, bg) >= minimum { return c }
            step += 0.05
        }
        return target
    }
}

public enum ContrastLevel: Sendable {
    /// WCAG AA: 4.5:1 for text, 3:1 for state colors and accents.
    case standard
    /// What "Increase contrast" guarantees: 7:1 for text, 4.5:1 for every state color.
    case increased

    var text: Double { self == .standard ? 4.5 : 7 }
    var state: Double { self == .standard ? 3 : 4.5 }
    /// Idle is deliberately quiet in normal themes; it also carries a text label.
    var idle: Double { self == .standard ? 2 : 4.5 }
}

public struct ContrastIssue: Hashable, Sendable, CustomStringConvertible {
    public var theme: String
    public var role: String
    public var ratio: Double
    public var required: Double
    public var description: String { "\(theme).\(role): \(String(format: "%.2f", ratio)) < \(required)" }
}

extension HUDTheme {
    /// Palette roles checked against the panel and the background.
    private var roles: [(String, WritableKeyPath<HUDTheme, String>, KeyPath<ContrastLevel, Double>)] {
        [("text", \.text, \.text), ("secondaryText", \.secondaryText, \.text), ("accent", \.accent, \.state),
         ("running", \.running, \.state), ("queued", \.queued, \.state), ("needsInput", \.needsInput, \.state),
         ("danger", \.danger, \.state), ("idle", \.idle, \.idle)]
    }

    public func contrastIssues(_ level: ContrastLevel = .standard) -> [ContrastIssue] {
        var out: [ContrastIssue] = []
        for (name, color, req) in roles {
            for (surface, bg) in [("panel", panel), ("background", background)] {
                let r = Contrast.ratio(self[keyPath: color], bg)
                if r + 0.005 < level[keyPath: req] {
                    out.append(ContrastIssue(theme: id, role: "\(name)/\(surface)", ratio: r, required: level[keyPath: req]))
                }
            }
        }
        return out
    }

    /// The same theme with every role pushed far enough from the panel and background to meet `.increased`.
    /// Used when macOS "Increase contrast" is on or the user asks for it.
    public func increasedContrast() -> HUDTheme {
        var t = self
        let level = ContrastLevel.increased
        for (_, color, req) in roles {
            var c = t[keyPath: color]
            // Two passes so a fix against the panel doesn't break the background, and vice versa.
            for _ in 0..<2 {
                c = Contrast.ensure(c, on: t.panel, minimum: level[keyPath: req])
                c = Contrast.ensure(c, on: t.background, minimum: level[keyPath: req])
            }
            t[keyPath: color] = c
        }
        t.glow = false
        t.scanlines = false
        return t
    }
}
