import Foundation

/// The four type sizes every view uses, so the HUD reads as one product at 296×445. Nothing in the live
/// window is set smaller than `label`; mono is for labels and numbers only, never for droid titles.
public enum TypeStep: String, CaseIterable, Sendable {
    /// 10pt mono, uppercase, tracked: section names, status words, units.
    case label
    /// 13pt text face: rows, droid titles, sentences.
    case body
    /// 15pt text face, medium: the one thing a view is about (a selected droid, a workstream heading).
    case title
    /// 28pt text face, light, tabular digits: counts and ages that carry the view.
    case numeral

    public var size: Double {
        switch self {
        case .label: return 10
        case .body: return 13
        case .title: return 15
        case .numeral: return 28
        }
    }

    public var isMono: Bool { self == .label }
    public var isUppercase: Bool { self == .label }
    /// Letter spacing in points.
    public var tracking: Double { self == .label ? size * 0.14 : 0 }
}

/// What goes in a view's attention slot: the droids waiting on you, longest wait first.
public enum ModeAttention {
    public static func waiting(_ droids: [ModeDroid]) -> [ModeDroid] {
        droids.filter { $0.status == .waiting }.sorted { a, b in
            let ta = a.lastActivity ?? .distantFuture, tb = b.lastActivity ?? .distantFuture
            return ta != tb ? ta < tb : a.id < b.id
        }
    }
}
