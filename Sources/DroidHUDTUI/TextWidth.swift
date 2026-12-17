import Foundation

/// Terminal column widths for text. Terminals draw East Asian wide characters and most emoji
/// two columns wide and combining marks zero wide; getting this wrong shears every pane border.
public enum TextWidth {
    public static func of(_ ch: Character) -> Int {
        let scalars = ch.unicodeScalars
        guard let first = scalars.first else { return 0 }
        if scalars.contains(where: { $0.value == 0xFE0F }) { return 2 }
        return of(first)
    }

    public static func of(_ s: Unicode.Scalar) -> Int {
        let v = s.value
        if v == 0 { return 0 }
        if v < 0x20 || (v >= 0x7F && v < 0xA0) { return 0 }
        if (0x0300...0x036F).contains(v) || (0x200B...0x200F).contains(v) || (0xFE00...0xFE0F).contains(v)
            || (0x20D0...0x20FF).contains(v) || v == 0x200D { return 0 }
        if (0x1100...0x115F).contains(v) || (0x2E80...0x303E).contains(v) || (0x3041...0x33FF).contains(v)
            || (0x3400...0x4DBF).contains(v) || (0x4E00...0x9FFF).contains(v) || (0xA000...0xA4CF).contains(v)
            || (0xAC00...0xD7A3).contains(v) || (0xF900...0xFAFF).contains(v) || (0xFE30...0xFE4F).contains(v)
            || (0xFF00...0xFF60).contains(v) || (0xFFE0...0xFFE6).contains(v)
            || (0x1F300...0x1F64F).contains(v) || (0x1F680...0x1F6FF).contains(v) || (0x1F900...0x1F9FF).contains(v)
            || (0x1FA70...0x1FAFF).contains(v) || (0x20000...0x3FFFD).contains(v) || emojiWide.contains(v) { return 2 }
        return 1
    }

    public static func of(_ s: String) -> Int { s.reduce(0) { $0 + of($1) } }

    /// Symbols below U+3000 that Unicode marks East Asian Wide (emoji presentation), such as ⚡ and ⌛.
    static let emojiWide: Set<UInt32> = {
        var s = Set<UInt32>([0x231A, 0x231B, 0x23F0, 0x23F3, 0x25FD, 0x25FE, 0x2614, 0x2615, 0x267F, 0x2693, 0x26A1, 0x26AA, 0x26AB,
                             0x26BD, 0x26BE, 0x26C4, 0x26C5, 0x26CE, 0x26D4, 0x26EA, 0x26F2, 0x26F3, 0x26F5, 0x26FA, 0x26FD, 0x2705,
                             0x270A, 0x270B, 0x2728, 0x274C, 0x274E, 0x2753, 0x2754, 0x2755, 0x2757, 0x2795, 0x2796, 0x2797, 0x27B0,
                             0x27BF, 0x2B1B, 0x2B1C, 0x2B50, 0x2B55])
        for v in 0x23E9...0x23EC { s.insert(UInt32(v)) }
        for v in 0x2648...0x2653 { s.insert(UInt32(v)) }
        return s
    }()

    /// Cuts `s` to at most `width` columns, ending with "…" when something was cut.
    public static func truncate(_ s: String, _ width: Int) -> String {
        guard width > 0 else { return "" }
        let flat = s.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\t", with: " ")
        if of(flat) <= width { return flat }
        var out = ""
        var used = 0
        for ch in flat {
            let w = of(ch)
            if used + w > width - 1 { break }
            out.append(ch)
            used += w
        }
        return out + "…"
    }

    /// Truncates or pads with spaces to exactly `width` columns.
    public static func fit(_ s: String, _ width: Int) -> String {
        let t = truncate(s, width)
        return t + String(repeating: " ", count: max(0, width - of(t)))
    }

    /// Right-aligns `s` in `width` columns.
    public static func fitRight(_ s: String, _ width: Int) -> String {
        let t = truncate(s, width)
        return String(repeating: " ", count: max(0, width - of(t))) + t
    }

    /// Greedy word wrap to `width` columns, at most `maxLines` lines (the last one truncated).
    public static func wrap(_ s: String, _ width: Int, maxLines: Int = .max) -> [String] {
        guard width > 0, maxLines > 0 else { return [] }
        var lines: [String] = []
        for paragraph in s.split(separator: "\n", omittingEmptySubsequences: false) {
            var line = ""
            for word in paragraph.split(separator: " ", omittingEmptySubsequences: true) {
                let w = String(word)
                if line.isEmpty { line = w } else if of(line) + 1 + of(w) <= width { line += " " + w } else {
                    lines.append(line); line = w
                }
                while of(line) > width {
                    var head = ""
                    var used = 0
                    for ch in line { let cw = of(ch); if used + cw > width { break }; head.append(ch); used += cw }
                    lines.append(head)
                    line = String(line.dropFirst(head.count))
                }
            }
            lines.append(line)
        }
        while lines.last == "" && lines.count > 1 { lines.removeLast() }
        if lines.count > maxLines {
            lines = Array(lines.prefix(maxLines))
            lines[maxLines - 1] = truncate(lines[maxLines - 1] + " …", width)
        }
        return lines
    }
}
