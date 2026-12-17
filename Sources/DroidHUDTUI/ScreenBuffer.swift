import Foundation

public struct CellStyle: Hashable, Sendable {
    public var fg: RGB?
    public var bg: RGB?
    public var bold = false
    public var dim = false
    public var italic = false
    public var underline = false
    public var reverse = false

    public init(fg: RGB? = nil, bg: RGB? = nil, bold: Bool = false, dim: Bool = false, italic: Bool = false,
                underline: Bool = false, reverse: Bool = false) {
        self.fg = fg; self.bg = bg; self.bold = bold; self.dim = dim; self.italic = italic
        self.underline = underline; self.reverse = reverse
    }

    public static let plain = CellStyle()

    public func with(fg: RGB? = nil, bg: RGB? = nil, bold: Bool? = nil) -> CellStyle {
        var s = self
        if let fg { s.fg = fg }
        if let bg { s.bg = bg }
        if let bold { s.bold = bold }
        return s
    }

    /// The SGR escape for this style in a color mode, always starting from a reset.
    public func sgr(_ mode: ColorMode) -> String {
        var codes = ["0"]
        if bold { codes.append("1") }
        if dim && mode == .none { codes.append("2") }
        if italic { codes.append("3") }
        if underline { codes.append("4") }
        if reverse { codes.append("7") }
        switch mode {
        case .truecolor:
            if let fg { codes.append("38;2;\(fg.r);\(fg.g);\(fg.b)") }
            if let bg { codes.append("48;2;\(bg.r);\(bg.g);\(bg.b)") }
        case .ansi256:
            if let fg { codes.append("38;5;\(fg.ansi256)") }
            if let bg { codes.append("48;5;\(bg.ansi256)") }
        case .none:
            break
        }
        return "\u{1B}[" + codes.joined(separator: ";") + "m"
    }
}

public struct Cell: Hashable, Sendable {
    public var char: Character
    public var style: CellStyle
    /// The right half of a wide character drawn in the cell to the left.
    public var isContinuation: Bool

    public init(_ char: Character = " ", _ style: CellStyle = .plain, isContinuation: Bool = false) {
        self.char = char; self.style = style; self.isContinuation = isContinuation
    }
}

public struct Rect: Hashable, Sendable, CustomStringConvertible {
    public var x: Int, y: Int, width: Int, height: Int
    public init(x: Int, y: Int, width: Int, height: Int) {
        self.x = x; self.y = y; self.width = max(0, width); self.height = max(0, height)
    }
    public var maxX: Int { x + width }
    public var maxY: Int { y + height }
    public var isEmpty: Bool { width <= 0 || height <= 0 }
    public func contains(x px: Int, y py: Int) -> Bool {
        let inX = px >= x && px < maxX
        return inX && py >= y && py < maxY
    }
    /// The area inside a one-cell border.
    public var inner: Rect { Rect(x: x + 1, y: y + 1, width: width - 2, height: height - 2) }
    public func inset(dx: Int, dy: Int) -> Rect { Rect(x: x + dx, y: y + dy, width: width - 2 * dx, height: height - 2 * dy) }
    public var description: String { "(\(x),\(y) \(width)×\(height))" }
}

/// What a mouse click at some cell means.
public enum HitTarget: Hashable, Sendable {
    case pane(TopPane)
    case row(TopPane, String)
}

public struct HitRegion: Hashable, Sendable {
    public var rect: Rect
    public var target: HitTarget
}

/// An off-screen grid of styled cells. Panes draw into it; the terminal gets only the rows
/// that changed since the last frame.
public struct ScreenBuffer: Hashable, Sendable {
    /// Clickable areas, in drawing order; later (more specific) ones win.
    public var hits: [HitRegion] = []

    public func hit(x: Int, y: Int) -> HitTarget? {
        hits.last { $0.rect.contains(x: x, y: y) }?.target
    }

    public let width: Int
    public let height: Int
    public private(set) var cells: [Cell]
    public var fill: CellStyle

    public init(width: Int, height: Int, fill: CellStyle = .plain) {
        self.width = max(0, width)
        self.height = max(0, height)
        self.fill = fill
        cells = Array(repeating: Cell(" ", fill), count: self.width * self.height)
    }

    public subscript(x: Int, y: Int) -> Cell {
        get { cells[y * width + x] }
        set { cells[y * width + x] = newValue }
    }

    public mutating func fill(_ rect: Rect, style: CellStyle, char: Character = " ") {
        for y in max(0, rect.y)..<min(height, rect.maxY) {
            for x in max(0, rect.x)..<min(width, rect.maxX) { self[x, y] = Cell(char, style) }
        }
    }

    /// Draws `text` from (x, y), clipped to `maxWidth` columns and the buffer. Returns the
    /// column after the last cell drawn.
    @discardableResult
    /// Sets the background of every cell in `rect`, keeping its character and foreground.
    public mutating func shade(_ rect: Rect, bg: RGB) {
        guard rect.y < height, rect.x < width, rect.maxY > 0, rect.maxX > 0 else { return }
        for y in max(0, rect.y)..<min(height, rect.maxY) {
            for x in max(0, rect.x)..<min(width, rect.maxX) {
                cells[y * width + x].style.bg = bg
            }
        }
    }

    public mutating func put(_ text: String, x: Int, y: Int, style: CellStyle, maxWidth: Int? = nil) -> Int {
        guard y >= 0, y < height else { return x }
        let limit = min(width, maxWidth.map { x + max(0, $0) } ?? width)
        var col = x
        for ch in text {
            let w = TextWidth.of(ch)
            if w == 0 { continue }
            if col + w > limit { break }
            if col >= 0 {
                // A wide character partially overwritten leaves a stray half; blank it.
                if self[col, y].isContinuation, col > 0 { self[col - 1, y] = Cell(" ", self[col - 1, y].style) }
                self[col, y] = Cell(ch, style)
                if w == 2 { self[col + 1, y] = Cell(" ", style, isContinuation: true) }
            }
            col += w
        }
        return col
    }

    /// Draws spans of differently styled text one after another.
    @discardableResult
    public mutating func put(_ spans: [Span], x: Int, y: Int, maxWidth: Int? = nil) -> Int {
        var col = x
        let end = maxWidth.map { x + $0 }
        for span in spans {
            let room = end.map { $0 - col }
            if let room, room <= 0 { break }
            col = put(span.text, x: col, y: y, style: span.style, maxWidth: room)
        }
        return col
    }

    /// A rounded box with an optional title and right-hand label in the top border.
    public mutating func box(_ r: Rect, border: CellStyle, title: [Span] = [], right: [Span] = []) {
        guard r.width >= 2, r.height >= 2 else { return }
        let h = String(repeating: "─", count: r.width - 2)
        put("╭" + h + "╮", x: r.x, y: r.y, style: border)
        for y in (r.y + 1)..<(r.maxY - 1) {
            put("│", x: r.x, y: y, style: border)
            put("│", x: r.maxX - 1, y: y, style: border)
        }
        put("╰" + h + "╯", x: r.x, y: r.maxY - 1, style: border)
        let rightWidth = right.reduce(0) { $0 + TextWidth.of($1.text) }
        if !title.isEmpty {
            let room = r.width - 4 - (rightWidth > 0 ? rightWidth + 3 : 0)
            if room > 2 {
                let end = put([Span(" ", border)] + title + [Span(" ", border)], x: r.x + 1, y: r.y, maxWidth: room + 2)
                _ = end
            }
        }
        if rightWidth > 0 && rightWidth + 4 < r.width {
            put([Span(" ", border)] + right + [Span(" ", border)], x: r.maxX - rightWidth - 3, y: r.y)
        }
    }

    /// The buffer as plain text, one line per row, trailing spaces kept. For tests.
    public var plainLines: [String] {
        (0..<height).map { y in
            var line = ""
            for x in 0..<width where !self[x, y].isContinuation { line.append(self[x, y].char) }
            return line
        }
    }

    public var plainText: String { plainLines.joined(separator: "\n") }

    /// One row as terminal output: styled runs ending with a reset.
    public func ansiRow(_ y: Int, mode: ColorMode) -> String {
        var out = ""
        var current: CellStyle?
        for x in 0..<width {
            let cell = self[x, y]
            if cell.isContinuation { continue }
            if current != cell.style {
                out += cell.style.sgr(mode)
                current = cell.style
            }
            out.append(cell.char)
        }
        return out + "\u{1B}[0m"
    }

    /// The whole frame as lines for printing (no cursor movement). Without color, trailing
    /// spaces are dropped so the text pastes cleanly.
    public func lines(mode: ColorMode) -> [String] {
        if mode == .none {
            return plainLines.map { line in
                var l = Substring(line)
                while l.last == " " { l = l.dropLast() }
                return String(l)
            }
        }
        return (0..<height).map { ansiRow($0, mode: mode) }
    }

    /// The escape sequence that turns `previous` into this frame on screen. Only changed rows
    /// are redrawn; a size change redraws everything.
    public func diff(from previous: ScreenBuffer?, mode: ColorMode) -> String {
        let full = previous == nil || previous!.width != width || previous!.height != height
        var out = full ? "\u{1B}[0m\u{1B}[2J" : ""
        for y in 0..<height {
            if !full {
                let start = y * width
                if previous!.cells[start..<(start + width)] == cells[start..<(start + width)] { continue }
            }
            out += "\u{1B}[\(y + 1);1H" + ansiRow(y, mode: mode)
        }
        return out
    }
}

/// A run of text in one style.
public struct Span: Hashable, Sendable {
    public var text: String
    public var style: CellStyle
    public init(_ text: String, _ style: CellStyle) { self.text = text; self.style = style }
}

extension Array where Element == Span {
    public var width: Int { reduce(0) { $0 + TextWidth.of($1.text) } }
}
