import DroidHUDCore
import SwiftUI

/// Workstreams trade like stocks, priced by the tokens their droids spend.
///
/// What it encodes, and nothing else:
/// - Position: one row per workstream, under its full name. Rows that need you come first (HALT: a droid
///   is waiting on you), then rows with an error, then trading rows by price. Idle workstreams sit at the
///   bottom as single greyed lines with how long ago they last did anything.
/// - Size: the price is tokens per minute over the last five minutes, measured from the usage the HUD
///   has seen rise between refreshes (`TokenHistory`). The sparkline is that spend minute by minute over
///   the last 30 minutes, as far back as the HUD has been watching. Before a second reading there is no
///   price and no line, rather than a made-up one.
/// - Colour: orange only for HALT. Errors use the error colour. Everything else is ink.
/// - Motion: none on the board; a price changes when new usage arrives. The strip size is a tape that
///   scrolls only when its items don't fit, and stops while hovered.
enum TickerMode {
    static let descriptor = ModeDescriptor(
        id: "ticker", name: "Ticker",
        blurb: "Workstreams priced by the tokens they spend per minute, with a 30-minute chart.",
        symbol: "chart.line.uptrend.xyaxis", category: .data,
        sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(TickerView(ctx: $0)) })
}

// MARK: - Root view

struct TickerView: View {
    @Environment(\.modePalette) private var palette
    let ctx: ModeContext
    var history: TokenHistory = .shared

    @State private var hoverID: String?
    @State private var clock = TickerLayout.Clock(speed: 24, start: Date())

    var body: some View {
        let _ = history.record(ctx.droids, at: ctx.now)
        let rows = TickerLayout.rows(ctx.droids, history: history, now: ctx.now)
        Group {
            if ctx.sizeClass == .strip {
                TickerTapeView(rows: rows, now: ctx.now, reduceMotion: ctx.reduceMotion, clock: $clock,
                               hoverID: $hoverID, help: help, open: open)
            } else {
                board(rows)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.bg)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Self.summary(rows))
    }

    private func board(_ rows: [TickerRow]) -> some View {
        let trading = rows.filter { $0.state != .idle }
        let idle = rows.filter { $0.state == .idle }
        let scale = TickerSpark.scale(trading)
        return GeometryReader { geo in
            let wide = geo.size.width >= TickerTradingRow.wideWidth
            boardBody(rows, trading: trading, idle: idle, scale: scale, wide: wide,
                      sparkHeight: geo.size.height >= 420 && wide ? 34 : wide ? 26 : 14)
        }
    }

    private func boardBody(_ rows: [TickerRow], trading: [TickerRow], idle: [TickerRow], scale: Double,
                           wide: Bool, sparkHeight: CGFloat) -> some View {
        VStack(spacing: 0) {
            TickerHeader(priced: trading.contains { $0.price != nil }, wide: wide)
            Rectangle().fill(palette.line).frame(height: DS.hairline)
            if rows.isEmpty {
                Text("No droids").font(palette.sans(13)).foregroundStyle(palette.faint)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    VStack(spacing: 0) {
                        ForEach(trading) { r in
                            TickerTradingRow(row: r, now: ctx.now, scale: scale, hovered: hoverID == r.id,
                                             wide: wide, sparkHeight: sparkHeight)
                                .modifier(TickerRowInteraction(id: r.id, hoverID: $hoverID, help: help(r), open: { open(r) }))
                        }
                        if !trading.isEmpty && !idle.isEmpty {
                            Rectangle().fill(palette.line).frame(height: DS.hairline).padding(.vertical, 4)
                        }
                        ForEach(idle) { r in
                            TickerIdleRow(row: r, now: ctx.now, hovered: hoverID == r.id)
                                .modifier(TickerRowInteraction(id: r.id, hoverID: $hoverID, help: help(r), open: { open(r) }))
                        }
                    }
                    .padding(.vertical, 4)
                }
            }
        }
    }

    // MARK: Interaction

    /// The droids in a row, so hovering names who is trading.
    private func help(_ r: TickerRow) -> String {
        let byID = Dictionary(ctx.droids.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let lines = r.droidIDs.compactMap { byID[$0] }.map { "\(ctx.title($0)) · \($0.status.label)" }
        return ([r.id] + lines).joined(separator: "\n")
    }

    /// Opens the droid that most needs you, else the most recently active one.
    private func open(_ r: TickerRow) {
        let members = ctx.droids.filter { r.droidIDs.contains($0.id) }
        let lead = members.min { a, b in
            if a.status.urgency != b.status.urgency { return a.status.urgency < b.status.urgency }
            return (a.lastActivity ?? .distantPast) > (b.lastActivity ?? .distantPast)
        }
        if let lead { ctx.open(lead.id) }
    }

    static func summary(_ rows: [TickerRow]) -> String {
        if rows.isEmpty { return "Ticker, no droids" }
        let list = rows.map { r -> String in
            switch r.state {
            case .idle: return "\(r.id), idle"
            default:
                let price = r.price.map { "\(TickerLayout.price($0)) tokens a minute" } ?? "no price yet"
                return "\(r.id), \(r.state == .halt ? "waiting on you" : r.state == .error ? "error" : "trading"), \(price)"
            }
        }
        return "Ticker: " + list.joined(separator: "; ")
    }
}

typealias TickerRow = TickerLayout.Row

struct TickerRowInteraction: ViewModifier {
    let id: String
    @Binding var hoverID: String?
    let help: String
    let open: () -> Void

    func body(content: Content) -> some View {
        content
            .contentShape(Rectangle())
            .onHover { inside in
                if inside { hoverID = id } else if hoverID == id { hoverID = nil }
            }
            .onTapGesture(perform: open)
            .help(help)
    }
}

// MARK: - Rows

struct TickerHeader: View {
    @Environment(\.modePalette) private var palette
    let priced: Bool
    var wide = false

    var body: some View {
        if wide { wideBody } else { narrowBody }
    }

    private var title: some View {
        HStack(spacing: 8) {
            Image(systemName: "chart.line.uptrend.xyaxis").font(.system(size: 10)).foregroundStyle(palette.text2)
            Text("TICKER").dsLabel(palette.text2, in: palette).lineLimit(1).fixedSize()
        }
    }

    private func label(_ s: String) -> some View {
        Text(s).font(palette.mono(10)).tracking(1.0).foregroundStyle(palette.faint).lineLimit(1)
    }

    /// Same columns as `TickerTradingRow`'s wide layout, so the labels sit over the chart's ends and the prices.
    private var wideBody: some View {
        GeometryReader { geo in
            HStack(spacing: 12) {
                title.frame(width: geo.size.width * TickerTradingRow.nameShare, alignment: .leading)
                if priced {
                    HStack { label("30M AGO"); Spacer(minLength: 4); label("NOW") }
                    label("TOKENS/MIN").frame(width: TickerTradingRow.priceWidth, alignment: .trailing)
                } else {
                    Spacer()
                }
            }
            .padding(.horizontal, 12)
            .frame(maxHeight: .infinity)
        }
        .frame(height: 28)
    }

    private var narrowBody: some View {
        HStack(spacing: 8) {
            title
            Spacer(minLength: 4)
            if priced {
                Text("TOKENS / MIN").font(palette.mono(10)).tracking(1.0).foregroundStyle(palette.faint).lineLimit(1)
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 28)
    }
}

struct TickerTradingRow: View {
    @Environment(\.modePalette) private var palette
    let row: TickerRow
    let now: Date
    let scale: Double
    let hovered: Bool
    var wide = false
    var sparkHeight: CGFloat = 14

    /// From this width the name, chart and price share one line, so the chart gets a real height.
    static let wideWidth: CGFloat = 440
    static let nameShare: CGFloat = 0.38
    static let priceWidth: CGFloat = 84
    static let narrowDetailWidth: CGFloat = 124

    var body: some View {
        if wide { wideBody } else { narrowBody }
    }

    private var wideBody: some View {
        GeometryReader { geo in
            let nameWidth = geo.size.width * Self.nameShare
            HStack(alignment: .center, spacing: 12) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(row.id).font(palette.sans(13, weight: .medium)).foregroundStyle(palette.text)
                        .lineLimit(1).truncationMode(.tail)
                    Text(TickerLayout.detail(row, now: now))
                        .font(palette.mono(10)).monospacedDigit().tracking(0.4)
                        .foregroundStyle(detailColor).lineLimit(1)
                }
                .frame(width: nameWidth, alignment: .leading)
                TickerSpark(values: row.spark, scale: scale).frame(height: sparkHeight)
                Text(row.price.map(TickerLayout.price) ?? "—")
                    .font(palette.mono(14)).monospacedDigit()
                    .foregroundStyle(row.price == nil ? palette.faint : palette.text)
                    .contentTransition(.numericText())
                    .lineLimit(1)
                    .frame(width: Self.priceWidth, alignment: .trailing)
            }
            .padding(.horizontal, 12)
            .frame(maxHeight: .infinity)
        }
        .frame(height: sparkHeight + 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(hovered ? palette.hover : Color.clear)
    }

    private var narrowBody: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(row.id).font(palette.sans(13, weight: .medium)).foregroundStyle(palette.text)
                    .lineLimit(1).truncationMode(.tail)
                Spacer(minLength: 6)
                Text(row.price.map(TickerLayout.price) ?? "—")
                    .font(palette.mono(13)).monospacedDigit()
                    .foregroundStyle(row.price == nil ? palette.faint : palette.text)
                    .contentTransition(.numericText())
                    .lineLimit(1).fixedSize()
            }
            HStack(spacing: 8) {
                TickerSpark(values: row.spark, scale: scale)
                    .frame(height: 14)
                // A fixed column, so every row's chart ends at the same "now".
                Text(TickerLayout.detail(row, now: now))
                    .font(palette.mono(10)).monospacedDigit().tracking(0.4)
                    .foregroundStyle(detailColor).lineLimit(1)
                    .frame(width: Self.narrowDetailWidth, alignment: .trailing)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(hovered ? palette.hover : Color.clear)
    }

    private var detailColor: Color {
        switch row.state {
        case .halt: return palette.accent
        case .error: return palette.status(.error)
        default: return palette.faint
        }
    }
}

struct TickerIdleRow: View {
    @Environment(\.modePalette) private var palette
    let row: TickerRow
    let now: Date
    let hovered: Bool

    var body: some View {
        HStack(spacing: 8) {
            Text(row.id).font(palette.sans(12)).foregroundStyle(palette.faint).lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 6)
            Text(TickerLayout.detail(row, now: now)).font(palette.mono(10)).monospacedDigit()
                .foregroundStyle(palette.faint).lineLimit(1).fixedSize()
        }
        .padding(.horizontal, 10)
        .frame(height: 24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(hovered ? palette.hover : Color.clear)
    }
}

/// A row's 30-minute spend. Minutes before the HUD started watching are left blank.
struct TickerSpark: View {
    @Environment(\.modePalette) private var palette
    let values: [Double?]
    let scale: Double

    /// One scale for every row, so a taller line means more spend; small rows get a floor so their shape still shows.
    static func scale(_ rows: [TickerRow]) -> Double {
        rows.flatMap(\.spark).compactMap { $0 }.max() ?? 0
    }

    var body: some View {
        Canvas { gc, size in
            let base = size.height - 0.5
            gc.fill(Path(CGRect(x: 0, y: base, width: size.width, height: DS.hairline)), with: .color(palette.line))
            guard values.count > 1 else { return }
            let rowMax = values.compactMap { $0 }.max() ?? 0
            let top = max(rowMax, scale * 0.25)
            guard top > 0 else { return }
            let step = size.width / CGFloat(values.count - 1)
            var line = Path(), fill = Path()
            var first: CGPoint?, last: CGPoint?
            for (i, v) in values.enumerated() {
                guard let v else { continue }
                let p = CGPoint(x: CGFloat(i) * step, y: base - CGFloat(v / top) * (size.height - 2))
                if first == nil { first = p; line.move(to: p); fill.move(to: CGPoint(x: p.x, y: base)); fill.addLine(to: p) }
                else { line.addLine(to: p); fill.addLine(to: p) }
                last = p
            }
            guard let first, let last, last.x > first.x else { return }
            fill.addLine(to: CGPoint(x: last.x, y: base))
            fill.closeSubpath()
            gc.fill(fill, with: .color(palette.text.opacity(0.08)))
            gc.stroke(line, with: .color(palette.text2), lineWidth: 1)
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Strip tape

/// The strip: workstreams on a tape. It stands still when they fit, scrolls when they don't, and stops while hovered.
struct TickerTapeView: View {
    @Environment(\.modePalette) private var palette
    let rows: [TickerRow]
    let now: Date
    let reduceMotion: Bool
    @Binding var clock: TickerLayout.Clock
    @Binding var hoverID: String?
    let help: (TickerRow) -> String
    let open: (TickerRow) -> Void

    private let gap = 28.0

    private func label(_ r: TickerRow) -> (name: String, value: String, valueColor: Color) {
        switch r.state {
        case .halt: return (r.id, "HALT", palette.accent)
        case .error: return (r.id, TickerLayout.detail(r, now: now), palette.status(.error))
        case .trading: return (r.id, r.price.map { TickerLayout.price($0) + "/min" } ?? "", palette.text2)
        case .idle: return (r.id, "", palette.faint)
        }
    }

    private var tape: TickerLayout.Tape {
        // Widths from character counts; Geist at 12pt averages under 7pt a character.
        TickerLayout.Tape(widths: rows.map { r in
            let l = label(r)
            return Double(l.name.count) * 7 + (l.value.isEmpty ? 0 : 10 + Double(l.value.count) * 7.4)
        }, gap: gap)
    }

    var body: some View {
        GeometryReader { geo in
            let model = tape
            let width = Double(geo.size.width) - 20
            let moving = model.scrolls(in: width) && !reduceMotion
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !moving)) { tl in
                Canvas { gc, size in
                    draw(in: &gc, size: size, model: model, width: width, date: tl.date)
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let p):
                    clock.pause(at: Date())
                    hoverID = hit(Double(p.x) - 10, model: model, width: width).map { rows[$0].id }
                case .ended:
                    clock.resume(at: Date())
                    hoverID = nil
                }
            }
            .onTapGesture(count: 1, coordinateSpace: .local) { p in
                if let i = hit(Double(p.x) - 10, model: model, width: width) { open(rows[i]) }
            }
            .help(rows.first { $0.id == hoverID }.map(help) ?? "")
        }
        .clipped()
    }

    private func offset(_ model: TickerLayout.Tape, width: Double, date: Date) -> Double {
        model.scrolls(in: width) && !reduceMotion ? clock.offset(at: date) : 0
    }

    private func hit(_ x: Double, model: TickerLayout.Tape, width: Double) -> Int? {
        model.hit(x: x, offset: offset(model, width: width, date: Date()), viewport: width)
    }

    private func draw(in gc: inout GraphicsContext, size: CGSize, model: TickerLayout.Tape, width: Double, date: Date) {
        let y = size.height / 2
        guard !rows.isEmpty else {
            gc.draw(Text("No droids").font(palette.sans(13)).foregroundColor(palette.faint),
                    at: CGPoint(x: 10, y: y), anchor: .leading)
            return
        }
        for p in model.placements(offset: offset(model, width: width, date: date), viewport: width) {
            let r = rows[p.index]
            let l = label(r)
            let x = CGFloat(p.x) + 10
            if r.id == hoverID {
                gc.fill(Path(roundedRect: CGRect(x: x - 6, y: y - 12, width: CGFloat(p.width) + 12, height: 24),
                             cornerRadius: DS.radius), with: .color(palette.hover))
            }
            let name = gc.resolve(Text(l.name).font(palette.sans(12, weight: .medium))
                .foregroundColor(r.state == .idle ? palette.faint : palette.text))
            gc.draw(name, at: CGPoint(x: x, y: y), anchor: .leading)
            if !l.value.isEmpty {
                let nx = x + name.measure(in: size).width + 8
                gc.draw(Text(l.value).font(palette.mono(12)).monospacedDigit().foregroundColor(l.valueColor),
                        at: CGPoint(x: nx, y: y), anchor: .leading)
            }
        }
    }
}

// MARK: - Previews

private func tickerPreview(_ size: HUDSizeClass, count: Int = 12) -> some View {
    let ctx = ModeContext.demo(size, droids: ModeDroid.demo(count: count))
    return TickerView(ctx: ctx).frame(width: ctx.size.width, height: ctx.size.height)
}

#Preview("Strip") { tickerPreview(.strip) }
#Preview("Column") { tickerPreview(.column) }
#Preview("Regular") { tickerPreview(.regular) }
#Preview("Large · 60") { tickerPreview(.large, count: 60) }
#Preview("Empty") { tickerPreview(.regular, count: 0) }
