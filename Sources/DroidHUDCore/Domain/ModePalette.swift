import Foundation

/// The colours and type a view mode draws with, derived from a `HUDTheme`. Hex strings keep it
/// UI-framework free; the app wraps it as `DS.Palette`. Factory Dark and Factory Light map to the
/// exact design-language tokens, so a mode looks the same whether it reads this or the `DS` constants.
public struct ModePalette: Hashable, Sendable {
    public var bg, surface, sunken, hover, line, lineStrong: String
    /// Primary, secondary and tertiary ink; `faint` is for idle and empty states.
    public var text, text2, text3, faint: String
    /// Orange in every theme: a droid is waiting on you, and nothing else.
    public var accent, accentStrong, onAccent: String
    public var working, waiting, queued, idle, error, done: String
    /// Font families; nil uses SF Pro and SF Mono.
    public var sansFamily: String?
    public var monoFamily: String?
    public var isDark: Bool

    public static let factoryDark = ModePalette(
        bg: "#020202", surface: "#101010", sunken: "#0A0A0A", hover: "#161413", line: "#2E2C2B", lineStrong: "#3D3A39",
        text: "#EEEEEE", text2: "#A49D9A", text3: "#8A8380", faint: "#5C5855",
        accent: "#EF6F2E", accentStrong: "#EE6018", onAccent: "#020202",
        working: "#6FAB78", waiting: "#EF6F2E", queued: "#A49D9A", idle: "#5C5855", error: "#D9363E", done: "#8A8380",
        sansFamily: "Geist", monoFamily: "Geist Mono", isDark: true)

    public static let factoryLight = ModePalette(
        bg: "#F9F9F9", surface: "#FFFFFF", sunken: "#EBEBEB", hover: "#F4F1EF", line: "#D6D3D2", lineStrong: "#B8B3B0",
        text: "#1F1D1C", text2: "#5C5855", text3: "#8A8380", faint: "#B8B3B0",
        accent: "#EE6018", accentStrong: "#D15010", onAccent: "#FFFFFF",
        working: "#4E8A58", waiting: "#EE6018", queued: "#8A8380", idle: "#B8B3B0", error: "#D9363E", done: "#8A8380",
        sansFamily: "Geist", monoFamily: "Geist Mono", isDark: false)

    public init(bg: String, surface: String, sunken: String, hover: String, line: String, lineStrong: String,
                text: String, text2: String, text3: String, faint: String,
                accent: String, accentStrong: String, onAccent: String,
                working: String, waiting: String, queued: String, idle: String, error: String, done: String,
                sansFamily: String?, monoFamily: String?, isDark: Bool) {
        self.bg = bg; self.surface = surface; self.sunken = sunken; self.hover = hover
        self.line = line; self.lineStrong = lineStrong
        self.text = text; self.text2 = text2; self.text3 = text3; self.faint = faint
        self.accent = accent; self.accentStrong = accentStrong; self.onAccent = onAccent
        self.working = working; self.waiting = waiting; self.queued = queued; self.idle = idle
        self.error = error; self.done = done
        self.sansFamily = sansFamily; self.monoFamily = monoFamily; self.isDark = isDark
    }

    public init(theme: HUDTheme) {
        switch theme.id {
        case HUDTheme.factory.id: self = .factoryDark; return
        case HUDTheme.factoryLight.id: self = .factoryLight; return
        default: break
        }
        let bg = theme.background, panel = theme.panel, ink = theme.text
        let text2 = theme.secondaryText
        let line = theme.border ?? Self.mix(bg, text2, 0.3)
        let text3 = Self.mix(text2, bg, 0.18)
        self.init(bg: bg, surface: panel, sunken: Self.mix(bg, ink, theme.prefersDark ? 0.02 : 0.05),
                  hover: Self.mix(panel, ink, 0.05), line: line, lineStrong: Self.mix(line, ink, 0.18),
                  text: ink, text2: text2, text3: text3, faint: theme.idle,
                  accent: theme.needsInput, accentStrong: theme.needsInput,
                  onAccent: (RGBA(hex: theme.needsInput)?.prefersDarkText ?? true) ? "#000000" : "#FFFFFF",
                  working: theme.running, waiting: theme.needsInput, queued: theme.queued, idle: theme.idle,
                  error: theme.danger, done: text3,
                  sansFamily: theme.fontFamily, monoFamily: theme.monoFontFamily, isDark: theme.prefersDark)
    }

    public func status(_ s: ModeStatus) -> String {
        switch s {
        case .working: return working
        case .waiting: return waiting
        case .idle: return idle
        case .error: return error
        case .done: return done
        }
    }

    /// Linear sRGB blend of two hex colours, as "#RRGGBB".
    static func mix(_ a: String, _ b: String, _ t: Double) -> String {
        guard let x = RGBA(hex: a), let y = RGBA(hex: b) else { return a }
        func c(_ u: Double, _ v: Double) -> Int { Int(((u + (v - u) * t) * 255).rounded()) }
        return String(format: "#%02X%02X%02X", c(x.r, y.r), c(x.g, y.g), c(x.b, y.b))
    }
}

extension HUDTheme {
    /// The theme a launch asks for with `--theme <id>` or `DROIDHUD_THEME`, the flag winning. Nil when
    /// neither is set or the id is unknown, so a typo keeps the saved theme instead of silently resetting it.
    public static func launchOverride(arguments: [String], environment: [String: String]) -> HUDTheme? {
        var id: String?
        if let i = arguments.firstIndex(of: "--theme"), i + 1 < arguments.count { id = arguments[i + 1] }
        if id == nil, let env = environment["DROIDHUD_THEME"], !env.isEmpty { id = env }
        guard let raw = id?.lowercased() else { return nil }
        let resolved = retiredThemeIds[raw] ?? raw
        return all.first { $0.id == resolved }
    }
}
