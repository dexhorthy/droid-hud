import DroidHUDCore
import SwiftUI

private typealias HS = HighScoresLayout

/// An arcade high-score table. Droids are ranked by tokens, progress or time on the clock,
/// each signed with three-letter initials. With nobody playing, the cabinet asks for a coin.
enum HighScoresMode {
    static let descriptor = ModeDescriptor(
        id: "high-scores", name: "High Scores",
        blurb: "An arcade high-score table: droids ranked by tokens, progress or time, signed with initials.",
        symbol: "trophy", category: .game,
        sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(HighScoresView(ctx: $0)) })
}

extension HighScoresLayout.Status {
    var mode: ModeStatus { ModeStatus(rawValue: rawValue) ?? .idle }
}

extension HighScoresLayout.Row {
    var help: String { "\(entry.title) · \(entry.status.mode.label)" }
}

// MARK: - Root

struct HighScoresView: View {
    @Environment(\.modePalette) private var palette
    let ctx: ModeContext
    @State private var picked: HighScoresLayout.Metric?

    private var entries: [HighScoresLayout.Entry] {
        ctx.droids.map { d in
            HighScoresLayout.Entry(id: d.id, title: d.title, status: HS.Status(rawValue: d.status.rawValue) ?? .idle,
                                   startedAt: d.startedAt, lastActivity: d.lastActivity,
                                   progress: d.progress, tokens: d.tokens)
        }
    }

    var body: some View {
        let list = entries
        let metric = picked ?? HS.defaultMetric(list)
        let rows = HS.rank(list, metric: metric, now: ctx.now)
        let credit = HS.credit(list)
        Group {
            if ctx.sizeClass == .strip {
                HighScoresStrip(rows: rows, metric: metric, credit: credit, ctx: ctx) { picked = metric.next }
            } else {
                board(rows: rows, metric: metric, credit: credit)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.bg)
    }

    private func board(rows: [HighScoresLayout.Row], metric: HighScoresLayout.Metric,
                       credit: HighScoresLayout.Credit) -> some View {
        let size = ctx.sizeClass
        let large = size == .large
        let pitch: CGFloat = large ? 3 : 2.5
        return VStack(spacing: 0) {
            if size == .compact {
                HStack(spacing: DS.space(2)) {
                    Text("HIGH SCORES").dsLabel(palette.text, size: 10, in: palette).lineLimit(1)
                    Spacer(minLength: DS.space(1))
                    HighScoresMetricButton(metric: metric) { picked = metric.next }
                }
                .padding(.horizontal, DS.space(3))
                .frame(height: 34)
            } else {
                VStack(spacing: DS.space(2) + 2) {
                    HighScoresPixelText(text: "HIGH SCORES", pitch: pitch, color: palette.text)
                    HighScoresMetricTabs(metric: metric) { picked = $0 }
                }
                .frame(maxWidth: .infinity)
                .frame(height: large ? 92 : 80)
            }
            hairline
            GeometryReader { geo in
                HighScoresTable(rows: rows, metric: metric, ctx: ctx, size: geo.size)
            }
            hairline
            HighScoresCreditLine(credit: credit, rows: rows, ctx: ctx, size: 10)
                .frame(height: 30)
        }
    }

    private var hairline: some View { Rectangle().fill(palette.line).frame(height: DS.hairline) }
}

// MARK: - Header

/// Text in the cabinet's 5x7 pixel face, drawn flat.
struct HighScoresPixelText: View {
    let text: String
    let pitch: CGFloat
    let color: Color

    var body: some View {
        let cells = HS.pixelCells(text)
        Canvas { gc, _ in
            let s = max(1, pitch * 0.8)
            var path = Path()
            for c in HS.pixelOn(text) {
                path.addRect(CGRect(x: CGFloat(c.x) * pitch, y: CGFloat(c.y) * pitch, width: s, height: s))
            }
            gc.fill(path, with: .color(color))
        }
        .frame(width: CGFloat(cells.columns) * pitch, height: CGFloat(cells.rows) * pitch)
        .accessibilityLabel(text)
    }
}

struct HighScoresMetricTabs: View {
    @Environment(\.modePalette) private var palette
    let metric: HighScoresLayout.Metric
    let select: (HighScoresLayout.Metric) -> Void

    var body: some View {
        HStack(spacing: DS.space(4)) {
            ForEach(HighScoresLayout.Metric.allCases, id: \.self) { m in
                let on = m == metric
                Text(m.label).dsLabel(on ? palette.text : palette.faint, size: 9, in: palette)
                    .lineLimit(1)
                    .padding(.bottom, 3)
                    .overlay(alignment: .bottom) {
                        if on { Rectangle().fill(palette.text).frame(height: DS.hairline) }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { select(m) }
                    .help("Rank by \(m.label.lowercased())")
            }
        }
    }
}

struct HighScoresMetricButton: View {
    @Environment(\.modePalette) private var palette
    let metric: HighScoresLayout.Metric
    let next: () -> Void

    var body: some View {
        Text("BY \(metric.label)").dsLabel(palette.text2, size: 9, in: palette)
            .lineLimit(1).fixedSize()
            .contentShape(Rectangle())
            .onTapGesture(perform: next)
            .help("Rank by \(metric.next.label.lowercased()) instead")
    }
}

// MARK: - Table

struct HighScoresTable: View {
    @Environment(\.modePalette) private var palette
    let rows: [HighScoresLayout.Row]
    let metric: HighScoresLayout.Metric
    let ctx: ModeContext
    let size: CGSize

    private var rowHeight: CGFloat { ctx.sizeClass == .large || ctx.sizeClass == .regular ? 24 : 21 }
    private let headingHeight: CGFloat = 24
    private var padding: CGFloat { ctx.sizeClass == .compact || ctx.sizeClass == .column ? DS.space(2) : DS.space(3) }

    var body: some View {
        let large = ctx.sizeClass == .large
        let innerW = Double(size.width - padding * 2)
        let innerH = Double(size.height - headingHeight - DS.space(2))
        let count = rows.isEmpty ? 5 : rows.count
        let fit = HS.table(count: count, width: innerW, height: innerH, rowHeight: Double(rowHeight),
                           minColumnWidth: large ? 340 : .infinity, maxColumns: large ? 2 : 1)
        let colW = (size.width - padding * 2 - DS.space(4) * CGFloat(fit.columns - 1)) / CGFloat(max(fit.columns, 1))
        HStack(alignment: .top, spacing: DS.space(4)) {
            ForEach(0..<fit.columns, id: \.self) { c in
                column(c, fit: fit, width: colW)
                    .frame(width: max(0, colW))
            }
        }
        .padding(.horizontal, padding)
        .frame(width: size.width, height: size.height, alignment: .top)
    }

    private func column(_ c: Int, fit: HighScoresLayout.Table, width: CGFloat) -> some View {
        let lo = min(c * fit.rowsPerColumn, fit.visible)
        let hi = min(lo + fit.rowsPerColumn, fit.visible)
        let last = c == fit.columns - 1
        let showTitle = width >= 330
        let showRank = width >= 180
        return VStack(spacing: 0) {
            HighScoresHeading(showTitle: showTitle, showRank: showRank)
                .frame(height: headingHeight)
            if rows.isEmpty {
                ForEach(lo..<hi, id: \.self) { i in
                    HighScoresBlankRow(rank: i + 1, metric: metric, showRank: showRank)
                        .frame(height: rowHeight)
                }
            } else {
                ForEach(lo..<hi, id: \.self) { i in
                    HighScoresRowView(row: rows[i], metric: metric, ctx: ctx, showTitle: showTitle,
                                      showRank: showRank)
                        .frame(height: rowHeight)
                }
            }
            if last && fit.overflow > 0 && !rows.isEmpty {
                Text("+\(fit.overflow) MORE").dsLabel(palette.faint, size: 9, in: palette).monospacedDigit()
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.leading, showRank ? 44 : 14)
                    .frame(height: rowHeight)
                    .help(rows.suffix(fit.overflow).map { "\($0.initials) \($0.entry.title)" }
                        .joined(separator: "\n"))
            }
        }
    }
}

enum HighScoresColumns {
    static let rank: CGFloat = 36
    static let gap: CGFloat = 8
}

struct HighScoresHeading: View {
    @Environment(\.modePalette) private var palette
    let showTitle: Bool
    let showRank: Bool

    var body: some View {
        HStack(spacing: HighScoresColumns.gap) {
            if showRank {
                Text("RANK").dsLabel(palette.faint, size: 8, in: palette).frame(width: HighScoresColumns.rank, alignment: .leading)
            }
            Text("NAME").dsLabel(palette.faint, size: 8, in: palette).padding(.leading, 14)
            Spacer(minLength: 0)
            Text("SCORE").dsLabel(palette.faint, size: 8, in: palette)
        }
        .lineLimit(1)
        .padding(.horizontal, DS.space(1))
        .overlay(alignment: .bottom) { Rectangle().fill(palette.line).frame(height: DS.hairline) }
    }
}

struct HighScoresRowView: View {
    @Environment(\.modePalette) private var palette
    let row: HighScoresLayout.Row
    let metric: HighScoresLayout.Metric
    let ctx: ModeContext
    let showTitle: Bool
    let showRank: Bool
    @State private var hovered = false

    var body: some View {
        let top = row.rank == 1 && row.score != nil
        HStack(spacing: HighScoresColumns.gap) {
            if showRank {
                Text(HS.ordinal(row.rank)).font(palette.mono(11)).monospacedDigit()
                    .foregroundStyle(top ? palette.text : palette.text2)
                    .lineLimit(1)
                    .frame(width: HighScoresColumns.rank, alignment: .leading)
            }
            Circle().fill(palette.status(row.entry.status.mode)).frame(width: 6, height: 6)
            Text(row.initials).font(palette.mono(13)).tracking(2).foregroundStyle(palette.text)
                .lineLimit(1).fixedSize()
            if showTitle {
                Text(row.entry.title).font(palette.sans(12)).foregroundStyle(palette.text2)
                    .lineLimit(1).truncationMode(.tail)
            }
            Spacer(minLength: DS.space(1))
            Text(HS.scoreText(row.score, metric: metric)).font(palette.mono(12)).monospacedDigit()
                .foregroundStyle(row.score == nil ? palette.faint : (top ? palette.text : palette.text2))
                .lineLimit(1).fixedSize()
        }
        .padding(.horizontal, DS.space(1))
        .frame(maxHeight: .infinity)
        .background(hovered ? palette.hover : Color.clear, in: RoundedRectangle(cornerRadius: DS.Radius.sm))
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
        .onTapGesture { ctx.open(row.entry.id) }
        .help(row.help)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isButton)
    }
}

/// An unclaimed slot on an empty table.
struct HighScoresBlankRow: View {
    @Environment(\.modePalette) private var palette
    let rank: Int
    let metric: HighScoresLayout.Metric
    let showRank: Bool

    var body: some View {
        HStack(spacing: HighScoresColumns.gap) {
            if showRank {
                Text(HS.ordinal(rank)).font(palette.mono(11)).monospacedDigit().foregroundStyle(palette.faint)
                    .frame(width: HighScoresColumns.rank, alignment: .leading)
            }
            Circle().strokeBorder(palette.faint, lineWidth: DS.hairline).frame(width: 6, height: 6)
            Text("---").font(palette.mono(13)).tracking(2).foregroundStyle(palette.faint)
            Spacer(minLength: DS.space(1))
            Text(HS.scoreText(nil, metric: metric)).font(palette.mono(12)).foregroundStyle(palette.faint)
        }
        .lineLimit(1)
        .padding(.horizontal, DS.space(1))
        .accessibilityHidden(true)
    }
}

// MARK: - Credit line

/// INSERT COIN when nobody is playing; orange credits when droids are waiting on you.
struct HighScoresCreditLine: View {
    @Environment(\.modePalette) private var palette
    let credit: HighScoresLayout.Credit
    let rows: [HighScoresLayout.Row]
    let ctx: ModeContext
    let size: CGFloat

    var body: some View {
        let waiting = rows.first { $0.entry.status == .waiting }
        HStack(spacing: DS.space(2)) {
            switch credit {
            case .needsYou:
                Circle().fill(palette.accent).frame(width: 6, height: 6)
                Text(credit.text).dsLabel(palette.accent, size: size, in: palette)
            case .playing:
                Text(credit.text).dsLabel(palette.text2, size: size, in: palette)
            case .insertCoin:
                Text(credit.text).dsLabel(palette.text, size: size, in: palette)
            }
        }
        .lineLimit(1).truncationMode(.tail)
        .monospacedDigit()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture { if let waiting { ctx.open(waiting.entry.id) } }
        .help(waiting.map { "Open \($0.entry.title)" } ?? "")
    }
}

// MARK: - Strip

/// The top ten on one line: it scrolls slowly when it doesn't fit, and stops under the pointer.
struct HighScoresStrip: View {
    @Environment(\.modePalette) private var palette
    let rows: [HighScoresLayout.Row]
    let metric: HighScoresLayout.Metric
    let credit: HighScoresLayout.Credit
    let ctx: ModeContext
    let cycleMetric: () -> Void

    var body: some View {
        let tall = ctx.size.height >= 90
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 4) {
                Text("HIGH SCORES").dsLabel(palette.text, size: tall ? 11 : 10, in: palette).lineLimit(1)
                HighScoresMetricButton(metric: metric, next: cycleMetric)
            }
            .padding(.horizontal, DS.space(3))
            .frame(width: 140, alignment: .leading)
            vline
            HighScoresMarquee(rows: Array(rows.prefix(10)), metric: metric, fontSize: tall ? 13 : 12,
                              reduceMotion: ctx.reduceMotion, open: ctx.open)
                .padding(.horizontal, DS.space(2))
            vline
            HighScoresCreditLine(credit: credit, rows: rows, ctx: ctx, size: 9)
                .padding(.horizontal, DS.space(2))
                .frame(width: 176)
        }
    }

    private var vline: some View {
        Rectangle().fill(palette.line).frame(width: DS.hairline).padding(.vertical, DS.space(2))
    }
}

struct HighScoresMarquee: View {
    @Environment(\.modePalette) private var palette
    let rows: [HighScoresLayout.Row]
    let metric: HighScoresLayout.Metric
    let fontSize: CGFloat
    let reduceMotion: Bool
    let open: (String) -> Void

    @State private var start = Date()
    @State private var pausedAt: Date?
    @State private var pausedTotal: TimeInterval = 0
    @State private var hoverID: String?

    private static let speed = 24.0
    private var advance: Double { Double(fontSize) * 0.6 }
    private var gap: Double { Double(fontSize) * 3 }
    private let dotRoom = 12.0

    private func parts(_ r: HighScoresLayout.Row) -> (rank: String, name: String, score: String) {
        (HS.ordinal(r.rank), r.initials, HS.scoreText(r.score, metric: metric))
    }

    private func itemWidth(_ r: HighScoresLayout.Row) -> Double {
        let p = parts(r)
        return Double(p.rank.count + p.name.count + p.score.count) * advance + dotRoom + 2 * advance + 8
    }

    var body: some View {
        GeometryReader { geo in
            let lap = HS.marquee(widths: rows.map(itemWidth), gap: gap)
            let viewport = Double(geo.size.width) - 24
            let scrolls = lap.cycle - gap > viewport
            let moving = scrolls && !reduceMotion
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !moving || pausedAt != nil)) { tl in
                Canvas { gc, size in
                    draw(&gc, size: size, lap: lap, offset: offset(at: tl.date, moving: moving, cycle: lap.cycle),
                         scrolls: scrolls)
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let p):
                    if pausedAt == nil { pausedAt = Date() }
                    hoverID = hit(x: Double(p.x), lap: lap, moving: moving, scrolls: scrolls)
                case .ended:
                    if let p = pausedAt { pausedTotal += Date().timeIntervalSince(p) }
                    pausedAt = nil
                    hoverID = nil
                }
            }
            .onTapGesture(count: 1, coordinateSpace: .local) { p in
                if let id = hit(x: Double(p.x), lap: lap, moving: moving, scrolls: scrolls) { open(id) }
            }
            .help(rows.first { $0.entry.id == hoverID }?.help ?? "")
        }
        .clipped()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(rows.isEmpty ? "No scores yet"
            : rows.map { "\(HS.ordinal($0.rank)) \($0.entry.title)" }.joined(separator: ", "))
    }

    private func offset(at date: Date, moving: Bool, cycle: Double) -> Double {
        guard moving else { return 0 }
        let end = pausedAt ?? date
        return HS.marqueeOffset(elapsed: end.timeIntervalSince(start) - pausedTotal, speed: Self.speed, cycle: cycle)
    }

    /// Item placements on screen: two laps while scrolling, else the items that fit from the left.
    private func placements(lap: (starts: [Double], cycle: Double), offset: Double, scrolls: Bool,
                            width: Double) -> [(index: Int, x: Double)] {
        var out: [(index: Int, x: Double)] = []
        let laps = scrolls && !reduceMotion ? [0.0, lap.cycle] : [0.0]
        for base in laps {
            for (i, s) in lap.starts.enumerated() {
                let x = 12 + base + s - offset
                let w = itemWidth(rows[i])
                if x + w < 0 || x > width { continue }
                if !(scrolls && !reduceMotion) && x + w > width - 40 { continue }
                out.append((i, x))
            }
        }
        return out
    }

    private func hit(x: Double, lap: (starts: [Double], cycle: Double), moving: Bool, scrolls: Bool) -> String? {
        let off = offset(at: pausedAt ?? Date(), moving: moving, cycle: lap.cycle)
        let ps = placements(lap: lap, offset: off, scrolls: scrolls, width: 100_000)
        let found = ps.first { x >= $0.x - gap / 2 && x < $0.x + itemWidth(rows[$0.index]) + gap / 2 }
        return found.map { rows[$0.index].entry.id }
    }

    private func draw(_ gc: inout GraphicsContext, size: CGSize, lap: (starts: [Double], cycle: Double),
                      offset: Double, scrolls: Bool) {
        let midY = size.height / 2
        guard !rows.isEmpty else {
            gc.draw(Text("NO SCORES YET").font(palette.mono(10)).tracking(1.4).foregroundColor(palette.faint),
                    at: CGPoint(x: 12, y: midY), anchor: .leading)
            return
        }
        let font = palette.mono(fontSize)
        let ps = placements(lap: lap, offset: offset, scrolls: scrolls, width: Double(size.width))
        for p in ps {
            let r = rows[p.index]
            let t = parts(r)
            var x = CGFloat(p.x)
            if r.entry.id == hoverID {
                let box = CGRect(x: x - 6, y: midY - fontSize * 0.5 - 6, width: CGFloat(itemWidth(r)) + 4,
                                 height: fontSize + 12)
                gc.stroke(Path(roundedRect: box, cornerRadius: DS.radius), with: .color(palette.line), lineWidth: 1)
            }
            let top = r.rank == 1 && r.score != nil
            gc.draw(Text(t.rank).font(font).foregroundColor(top ? palette.text : palette.faint),
                    at: CGPoint(x: x, y: midY), anchor: .leading)
            x += CGFloat(Double(t.rank.count) * advance + 8)
            gc.fill(Path(ellipseIn: CGRect(x: x, y: midY - 3, width: 6, height: 6)),
                    with: .color(palette.status(r.entry.status.mode)))
            x += CGFloat(dotRoom)
            gc.draw(Text(t.name).font(font).foregroundColor(palette.text), at: CGPoint(x: x, y: midY), anchor: .leading)
            x += CGFloat(Double(t.name.count + 2) * advance)
            gc.draw(Text(t.score).font(font).foregroundColor(top ? palette.text : palette.text2),
                    at: CGPoint(x: x, y: midY), anchor: .leading)
        }
        if !(scrolls && !reduceMotion) {
            let hidden = rows.count - ps.count
            if hidden > 0 {
                gc.draw(Text("+\(hidden)").font(palette.mono(10)).foregroundColor(palette.faint),
                        at: CGPoint(x: size.width - 8, y: midY), anchor: .trailing)
            }
        }
    }
}

// MARK: - Previews

private func highScoresPreview(_ size: HUDSizeClass, count: Int = 12) -> some View {
    let ctx = ModeContext.demo(size, droids: ModeDroid.demo(count: count))
    return HighScoresView(ctx: ctx).frame(width: ctx.size.width, height: ctx.size.height)
}

#Preview("Strip") { highScoresPreview(.strip) }
#Preview("Column") { highScoresPreview(.column) }
#Preview("Compact") { highScoresPreview(.compact) }
#Preview("Regular") { highScoresPreview(.regular) }
#Preview("Large") { highScoresPreview(.large) }
#Preview("Large · 60") { highScoresPreview(.large, count: 60) }
#Preview("Regular · empty") { highScoresPreview(.regular, count: 0) }
