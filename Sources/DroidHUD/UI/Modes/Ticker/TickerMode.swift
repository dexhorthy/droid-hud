import DroidHUDCore
import SwiftUI

/// A stock-ticker tape. Every droid is a listing: a symbol made from its title, a trend arrow
/// from its status, its token usage as the price and its progress as the change. Changes flash once.
enum TickerMode {
    static let descriptor = ModeDescriptor(
        id: "ticker", name: "Ticker",
        blurb: "Droids trade on a ticker tape, priced in tokens. Hover to halt it.",
        symbol: "chart.line.uptrend.xyaxis", category: .data,
        sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(TickerView(ctx: $0)) })
}

// MARK: - Quotes

/// One listing on the exchange.
struct TickerQuote: Identifiable, Equatable {
    let droid: ModeDroid
    let symbol: String
    let trend: TickerLayout.Trend
    let price: String
    /// Tokens gained since the previous reading, as "▲12.0K"; empty when unknown.
    let delta: String
    let change: String
    var id: String { droid.id }

    /// Listings sorted by what needs you first; ties keep the incoming order.
    static func make(_ droids: [ModeDroid], deltas: [String: Int] = [:]) -> [TickerQuote] {
        let symbols = TickerLayout.symbols(for: droids.map { (id: $0.id, title: $0.title) })
        var quotes: [(index: Int, quote: TickerQuote)] = []
        for (i, d) in droids.enumerated() {
            let trend = TickerLayout.Trend(status: d.status.rawValue)
            let q = TickerQuote(droid: d, symbol: symbols[d.id] ?? "DRD", trend: trend,
                                price: TickerLayout.price(d.tokens),
                                delta: TickerLayout.deltaText(deltas[d.id]),
                                change: TickerLayout.change(progress: d.progress, trend: trend))
            quotes.append((i, q))
        }
        quotes.sort { a, b in
            let ra = a.quote.trend.rank, rb = b.quote.trend.rank
            return ra != rb ? ra < rb : a.index < b.index
        }
        return quotes.map(\.quote)
    }

    func changeColor(_ palette: DS.Palette) -> Color {
        switch trend {
        case .up, .halt, .down: return palette.status(droid.status)
        case .flat, .settled: return palette.text2
        }
    }
}

// MARK: - Glyphs

/// Trend marks drawn as small geometric shapes so they read without colour.
enum TickerGlyph {
    static func draw(_ trend: TickerLayout.Trend, in gc: inout GraphicsContext, rect r: CGRect, color: Color) {
        let c = CGPoint(x: r.midX, y: r.midY)
        let s = min(r.width, r.height)
        switch trend {
        case .up:
            var p = Path()
            p.move(to: CGPoint(x: c.x, y: c.y - s * 0.42))
            p.addLine(to: CGPoint(x: c.x + s * 0.5, y: c.y + s * 0.38))
            p.addLine(to: CGPoint(x: c.x - s * 0.5, y: c.y + s * 0.38))
            p.closeSubpath()
            gc.fill(p, with: .color(color))
        case .down:
            var p = Path()
            p.move(to: CGPoint(x: c.x, y: c.y + s * 0.42))
            p.addLine(to: CGPoint(x: c.x + s * 0.5, y: c.y - s * 0.38))
            p.addLine(to: CGPoint(x: c.x - s * 0.5, y: c.y - s * 0.38))
            p.closeSubpath()
            gc.fill(p, with: .color(color))
        case .halt:
            let dot = s * 0.5
            gc.fill(Path(ellipseIn: CGRect(x: c.x - dot / 2, y: c.y - dot / 2, width: dot, height: dot)),
                    with: .color(color))
            let ring = s * 0.95
            gc.stroke(Path(ellipseIn: CGRect(x: c.x - ring / 2, y: c.y - ring / 2, width: ring, height: ring)),
                      with: .color(color), lineWidth: 1)
        case .flat:
            gc.fill(Path(CGRect(x: c.x - s * 0.45, y: c.y - 0.5, width: s * 0.9, height: 1)), with: .color(color))
        case .settled:
            var p = Path()
            p.move(to: CGPoint(x: c.x - s * 0.42, y: c.y))
            p.addLine(to: CGPoint(x: c.x - s * 0.12, y: c.y + s * 0.3))
            p.addLine(to: CGPoint(x: c.x + s * 0.45, y: c.y - s * 0.34))
            gc.stroke(p, with: .color(color), style: StrokeStyle(lineWidth: 1, lineCap: .butt, lineJoin: .miter))
        }
    }
}

struct TickerGlyphView: View {
    let trend: TickerLayout.Trend
    let color: Color
    var size: CGFloat = 8

    var body: some View {
        Canvas { gc, sz in
            TickerGlyph.draw(trend, in: &gc, rect: CGRect(origin: .zero, size: sz), color: color)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: - Root view

struct TickerView: View {
    @Environment(\.modePalette) private var palette
    let ctx: ModeContext

    @State private var clock = TickerLayout.Clock(speed: 28, start: Date())
    @State private var hoverID: String?
    @State private var flashes: [String: Date] = [:]
    /// Last non-zero token change per droid, held until the next change.
    @State private var deltas: [String: Int] = [:]

    var body: some View {
        let quotes = TickerQuote.make(ctx.droids, deltas: deltas)
        Group {
            if ctx.sizeClass == .strip {
                strip(quotes)
            } else {
                board(quotes)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.bg)
        .onChange(of: ctx.droids) { old, new in registerChanges(old: old, new: new) }
    }

    // MARK: Strip

    private func strip(_ quotes: [TickerQuote]) -> some View {
        let h = ctx.size.height
        let showPanel = ctx.size.width >= 520
        let panelWidth = min(max(ctx.size.width * 0.2, 168), 240)
        return HStack(spacing: 0) {
            if showPanel {
                TickerIndexPanel(quotes: quotes, hovered: quotes.first { $0.id == hoverID },
                                 now: ctx.now, tall: h >= 84)
                    .frame(width: panelWidth)
                Rectangle().fill(palette.line).frame(width: DS.hairline)
            }
            tape(quotes, fontSize: h >= 84 ? 13 : 12, showTitles: h >= 84)
        }
    }

    // MARK: Board (column, compact, regular, large)

    private func board(_ quotes: [TickerQuote]) -> some View {
        let w = ctx.size.width
        let twoLine = ctx.sizeClass == .column || (w < 300 && ctx.sizeClass != .compact)
        let showTitle = !twoLine && w >= 300
        let showAge = w >= 380
        let showLegend = ctx.sizeClass == .regular || ctx.sizeClass == .large
        let priced = quotes.contains { !$0.price.isEmpty }
        return VStack(spacing: 0) {
            TickerBoardHeader(quotes: quotes, showTitle: ctx.sizeClass != .column && w >= 240)
            Rectangle().fill(palette.line).frame(height: DS.hairline)
            if !quotes.isEmpty {
                tape(quotes, fontSize: 11, showTitles: false)
                    .frame(height: 30)
                    .background(palette.surface)
                Rectangle().fill(palette.line).frame(height: DS.hairline)
            }
            if quotes.isEmpty {
                TickerEmpty()
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(spacing: 0) {
                        ForEach(quotes) { q in
                            TickerRow(quote: q, now: ctx.now, twoLine: twoLine, showTitle: showTitle,
                                      showAge: showAge, showPrice: priced, showDelta: w >= 380, hovered: hoverID == q.id, flashStart: flashes[q.id])
                                .contentShape(Rectangle())
                                .onHover { inside in
                                    if inside { hoverID = q.id } else if hoverID == q.id { hoverID = nil }
                                }
                                .onTapGesture { ctx.open(q.id) }
                                .help("\(q.droid.title) · \(q.droid.status.rawValue)")
                        }
                    }
                }
            }
            if showLegend {
                Rectangle().fill(palette.line).frame(height: DS.hairline)
                TickerLegend()
            }
        }
    }

    // MARK: Tape

    private func tape(_ quotes: [TickerQuote], fontSize: CGFloat, showTitles: Bool) -> some View {
        TickerTapeView(quotes: quotes, fontSize: fontSize, showTitles: showTitles,
                       reduceMotion: ctx.reduceMotion, clock: $clock, hoverID: $hoverID,
                       flashes: flashes, open: ctx.open)
    }

    // MARK: Changes

    private func registerChanges(old: [ModeDroid], new: [ModeDroid]) {
        let q = { (d: ModeDroid) in TickerLayout.Quote(id: d.id, status: d.status.rawValue, tokens: d.tokens) }
        let before = Dictionary(old.map { ($0.id, $0.tokens) }, uniquingKeysWith: { a, _ in a })
        for d in new {
            if let change = TickerLayout.delta(old: before[d.id] ?? nil, new: d.tokens) { deltas[d.id] = change }
        }
        let changed = TickerLayout.changedIDs(old: old.map(q), new: new.map(q))
        guard !changed.isEmpty else { return }
        let now = Date()
        for id in changed { flashes[id] = now }
        DispatchQueue.main.asyncAfter(deadline: .now() + TickerLayout.flashDuration + 0.05) {
            let t = Date()
            flashes = flashes.filter { t.timeIntervalSince($0.value) < TickerLayout.flashDuration }
        }
    }
}

// MARK: - Tape view

/// The scrolling tape, drawn in one Canvas. It stands still when every listing fits, and
/// halts while the pointer is over it so a listing can be read and clicked.
struct TickerTapeView: View {
    @Environment(\.modePalette) private var palette
    let quotes: [TickerQuote]
    let fontSize: CGFloat
    let showTitles: Bool
    let reduceMotion: Bool
    @Binding var clock: TickerLayout.Clock
    @Binding var hoverID: String?
    let flashes: [String: Date]
    let open: (String) -> Void

    private var advance: Double { Double(fontSize) * 0.64 }
    private var gap: Double { Double(fontSize) * 2.6 }
    private var titleSize: CGFloat { fontSize - 3 }

    private var tapeModel: TickerLayout.Tape {
        TickerLayout.Tape(widths: quotes.map {
            TickerLayout.itemWidth(symbol: $0.symbol, price: $0.price, delta: $0.delta, change: $0.change,
                                   advance: advance)
        }, gap: gap)
    }

    var body: some View {
        GeometryReader { geo in
            let model = tapeModel
            let width = Double(geo.size.width)
            let moving = model.scrolls(in: width) && !reduceMotion
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !moving && flashes.isEmpty)) { tl in
                Canvas { gc, size in
                    draw(in: &gc, size: size, model: model, date: tl.date)
                }
            }
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let p):
                    clock.pause(at: Date())
                    hoverID = hit(x: Double(p.x), model: model, width: width)
                case .ended:
                    clock.resume(at: Date())
                    hoverID = nil
                }
            }
            .onTapGesture(count: 1, coordinateSpace: .local) { p in
                if let id = hit(x: Double(p.x), model: model, width: width) { open(id) }
            }
            .help(hoverHelp)
        }
        .clipped()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilitySummary)
    }

    private var hoverHelp: String {
        guard let q = quotes.first(where: { $0.id == hoverID }) else { return "" }
        return "\(q.droid.title) · \(q.droid.status.rawValue)"
    }

    private var accessibilitySummary: String {
        quotes.isEmpty ? "No droids listed"
            : quotes.map { "\($0.symbol) \($0.droid.title), \($0.droid.status.rawValue), \($0.price) tokens" }
                .joined(separator: "; ")
    }

    /// Placements on screen, plus how many listings are hidden when Reduce Motion stops the tape.
    private func layout(model: TickerLayout.Tape, width: Double, date: Date)
        -> (placements: [TickerLayout.Placement], hidden: Int) {
        guard model.scrolls(in: width) else { return (model.placements(offset: 0, viewport: width), 0) }
        if reduceMotion {
            let room = width - Double(fontSize) * 6
            let fitting = model.placements(offset: 0, viewport: .infinity)
                .filter { $0.x + $0.width <= room }
            return (fitting, quotes.count - fitting.count)
        }
        return (model.placements(offset: clock.offset(at: date) - gap / 2, viewport: width), 0)
    }

    private func hit(x: Double, model: TickerLayout.Tape, width: Double) -> String? {
        let (placements, _) = layout(model: model, width: width, date: Date())
        guard let p = placements.first(where: { x >= $0.x - gap / 2 && x < $0.x + $0.width + gap / 2 }),
              quotes.indices.contains(p.index) else { return nil }
        return quotes[p.index].id
    }

    private func draw(in gc: inout GraphicsContext, size: CGSize, model: TickerLayout.Tape, date: Date) {
        guard !quotes.isEmpty else {
            gc.draw(Text("NO LISTINGS · MARKET CLOSED").font(palette.mono(10)).tracking(1.4)
                        .foregroundColor(palette.faint),
                    at: CGPoint(x: size.width / 2, y: size.height / 2), anchor: .center)
            return
        }
        let (placements, hidden) = layout(model: model, width: Double(size.width), date: date)
        let lineY = showTitles ? size.height / 2 - fontSize * 0.55 : size.height / 2
        let font = palette.mono(fontSize)
        for p in placements {
            let q = quotes[p.index]
            let x = CGFloat(p.x)
            let w = CGFloat(p.width)
            let box = CGRect(x: x - 6, y: lineY - fontSize * 0.5 - 5,
                             width: w + 12, height: fontSize + 10 + (showTitles ? titleSize + 6 : 0))

            if let start = flashes[q.id] {
                let level = TickerLayout.flashLevel(elapsed: date.timeIntervalSince(start))
                if level > 0 {
                    gc.fill(Path(roundedRect: box, cornerRadius: DS.radius),
                            with: .color(palette.status(q.droid.status).opacity(0.14 * level)))
                }
            }
            if q.id == hoverID {
                gc.stroke(Path(roundedRect: box, cornerRadius: DS.radius), with: .color(palette.text), lineWidth: 1)
            }

            let glyph: CGFloat = 7
            TickerGlyph.draw(q.trend, in: &gc,
                             rect: CGRect(x: x, y: lineY - glyph / 2, width: glyph, height: glyph),
                             color: palette.status(q.droid.status))
            var cx = x + glyph + 6
            // Advance by the measured width: Geist Mono is a little wider than `advance` estimates.
            func put(_ text: Text, gap: CGFloat) {
                cx += gap
                let resolved = gc.resolve(text)
                gc.draw(resolved, at: CGPoint(x: cx, y: lineY), anchor: .leading)
                cx += resolved.measure(in: size).width
            }
            put(Text(q.symbol).font(font).foregroundColor(palette.text), gap: 0)
            if !q.price.isEmpty {
                put(Text(q.price).font(font).monospacedDigit().foregroundColor(palette.text2), gap: 9)
            }
            if !q.delta.isEmpty {
                put(Text(q.delta).font(font).monospacedDigit().foregroundColor(palette.faint), gap: 4)
            }
            cx += 9
            gc.draw(Text(q.change).font(font).foregroundColor(q.changeColor(palette)),
                    at: CGPoint(x: cx, y: lineY), anchor: .leading)

            if showTitles {
                let cols = Int((p.width) / (Double(titleSize) * 0.6))
                gc.draw(Text(TickerLayout.truncate(q.droid.title, maxChars: max(cols, 1)))
                            .font(palette.mono(titleSize)).foregroundColor(palette.faint),
                        at: CGPoint(x: x, y: lineY + fontSize * 0.5 + 4 + titleSize / 2), anchor: .leading)
            }

            // Hairline tick between listings, as on an exchange tape.
            let sepX = x + w + CGFloat(gap) / 2
            gc.fill(Path(CGRect(x: sepX, y: size.height / 2 - fontSize * 0.5, width: DS.hairline, height: fontSize)),
                    with: .color(palette.line))
        }
        if hidden > 0 {
            gc.draw(Text("+\(hidden) MORE").font(palette.mono(10)).tracking(1.4).foregroundColor(palette.faint),
                    at: CGPoint(x: size.width - 8, y: lineY), anchor: .trailing)
        }
    }
}

// MARK: - Panels

/// The strip's fixed left panel: the exchange index, or the hovered listing's full quote.
struct TickerIndexPanel: View {
    @Environment(\.modePalette) private var palette
    let quotes: [TickerQuote]
    let hovered: TickerQuote?
    let now: Date
    let tall: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: tall ? 4 : 2) {
            if let q = hovered {
                HStack(spacing: 6) {
                    TickerGlyphView(trend: q.trend, color: palette.status(q.droid.status), size: 7)
                    Text("\(q.symbol) · \(q.trend.tag)").font(palette.mono(10)).tracking(1.4)
                        .foregroundStyle(palette.text2).lineLimit(1)
                }
                Text(q.droid.title).font(palette.sans(12, weight: .medium)).foregroundStyle(palette.text)
                    .lineLimit(1).truncationMode(.tail)
                Text(detail(q)).font(palette.mono(9)).foregroundStyle(palette.faint).lineLimit(1)
            } else {
                Text("DROID EXCHANGE").font(palette.mono(10)).tracking(1.4).foregroundStyle(palette.text2).lineLimit(1)
                Text(totalTokens > 0 ? TickerLayout.price(totalTokens) : "\(quotes.count) listed")
                    .font(palette.sans(tall ? 18 : 15, weight: .regular))
                    .monospacedDigit().foregroundStyle(palette.text)
                    .contentTransition(.numericText())
                    .animation(.easeOut(duration: 0.2), value: totalTokens)
                    .help(totalTokens > 0 ? "Total tokens across listings" : "No token usage reported")
                    .lineLimit(1)
                TickerBreadth(quotes: quotes)
            }
        }
        .padding(.horizontal, DS.space(3))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(palette.surface)
    }

    private var totalTokens: Int { quotes.reduce(0) { $0 + ($1.droid.tokens ?? 0) } }

    private func detail(_ q: TickerQuote) -> String {
        var parts = ["\(q.price) TOK", TickerLayout.age(since: q.droid.startedAt, now: now)]
        if let p = q.droid.progress { parts.append("\(Int((min(max(p, 0), 1) * 100).rounded()))%") }
        if let m = q.droid.machine { parts.append(m) }
        return parts.joined(separator: " · ")
    }
}

/// Market breadth: how many listings are rising, halted, falling and flat.
struct TickerBreadth: View {
    @Environment(\.modePalette) private var palette
    let quotes: [TickerQuote]

    var body: some View {
        HStack(spacing: 8) {
            ForEach(shown, id: \.self) { t in
                HStack(spacing: 3) {
                    TickerGlyphView(trend: t, color: color(t), size: 6)
                    Text("\(count(t))").font(palette.mono(9)).monospacedDigit()
                        .foregroundStyle(t == .halt ? palette.accent : palette.text2)
                }
            }
        }
        .lineLimit(1)
    }

    private var shown: [TickerLayout.Trend] {
        TickerLayout.Trend.allCases.filter { $0 != .halt || count(.halt) > 0 }
    }

    private func count(_ t: TickerLayout.Trend) -> Int { quotes.filter { $0.trend == t }.count }

    private func color(_ t: TickerLayout.Trend) -> Color {
        quotes.first { $0.trend == t }.map { palette.status($0.droid.status) } ?? palette.faint
    }
}

struct TickerBoardHeader: View {
    @Environment(\.modePalette) private var palette
    let quotes: [TickerQuote]
    var showTitle = true

    var body: some View {
        HStack(spacing: 8) {
            if showTitle {
                Text("DROID EXCHANGE").font(palette.mono(10)).tracking(1.4).foregroundStyle(palette.text2)
                    .lineLimit(1).truncationMode(.tail)
            }
            Spacer(minLength: 0)
            TickerBreadth(quotes: quotes)
        }
        .padding(.horizontal, DS.space(3))
        .frame(height: 28)
    }
}

struct TickerRow: View {
    @Environment(\.modePalette) private var palette
    let quote: TickerQuote
    let now: Date
    let twoLine: Bool
    let showTitle: Bool
    let showAge: Bool
    var showPrice = true
    var showDelta = true
    let hovered: Bool
    let flashStart: Date?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 8) {
                TickerGlyphView(trend: quote.trend, color: palette.status(quote.droid.status), size: 7)
                Text(quote.symbol).font(palette.mono(11)).foregroundStyle(palette.text)
                    .frame(width: 34, alignment: .leading)
                if showTitle {
                    Text(quote.droid.title).font(palette.sans(12, weight: .regular)).foregroundStyle(palette.text2)
                        .lineLimit(1).truncationMode(.tail)
                }
                Spacer(minLength: 4)
                if showAge {
                    Text(TickerLayout.age(since: quote.droid.startedAt, now: now))
                        .font(palette.mono(10)).monospacedDigit().foregroundStyle(palette.faint)
                        .frame(width: 30, alignment: .trailing)
                }
                if showPrice {
                    if showDelta && !quote.delta.isEmpty {
                        Text(quote.delta).font(palette.mono(9)).monospacedDigit().foregroundStyle(palette.faint)
                            .lineLimit(1)
                    }
                    Text(quote.price).font(palette.mono(11)).monospacedDigit().foregroundStyle(palette.text)
                        .contentTransition(.numericText())
                        .animation(.easeOut(duration: 0.2), value: quote.price)
                        .frame(minWidth: 40, alignment: .trailing)
                }
                Text(quote.change).font(palette.mono(10)).monospacedDigit().foregroundStyle(quote.changeColor(palette))
                    .frame(minWidth: 38, alignment: .trailing)
            }
            if twoLine {
                Text(quote.droid.title).font(palette.sans(11, weight: .regular)).foregroundStyle(palette.text2)
                    .lineLimit(1).truncationMode(.tail)
                    .padding(.leading, 15)
            }
        }
        .padding(.horizontal, DS.space(2))
        .frame(height: twoLine ? 42 : 28)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(background)
        .overlay(alignment: .leading) {
            if hovered { Rectangle().fill(palette.text).frame(width: 1.5) }
        }
        .overlay(alignment: .bottom) { Rectangle().fill(palette.line).frame(height: DS.hairline) }
    }

    @ViewBuilder private var background: some View {
        if let start = flashStart {
            TimelineView(.animation(minimumInterval: 1.0 / 30)) { tl in
                let level = TickerLayout.flashLevel(elapsed: tl.date.timeIntervalSince(start))
                Rectangle().fill(level > 0
                                 ? palette.status(quote.droid.status).opacity(0.14 * level)
                                 : (hovered ? palette.hover : Color.clear))
            }
        } else {
            Rectangle().fill(hovered ? palette.hover : Color.clear)
        }
    }
}

struct TickerLegend: View {
    @Environment(\.modePalette) private var palette
    var body: some View {
        HStack(spacing: 12) {
            ForEach(TickerLayout.Trend.allCases, id: \.self) { t in
                HStack(spacing: 4) {
                    TickerGlyphView(trend: t, color: palette.status(status(t)), size: 6)
                    Text(t.tag).font(palette.mono(9)).tracking(0.7).foregroundStyle(palette.faint)
                }
            }
            Spacer(minLength: 0)
            Text("PRICE = TOKENS").font(palette.mono(9)).tracking(0.7).foregroundStyle(palette.faint)
                .lineLimit(1)
        }
        .padding(.horizontal, DS.space(3))
        .frame(height: 26)
    }

    private func status(_ t: TickerLayout.Trend) -> ModeStatus {
        switch t {
        case .up: return .working
        case .halt: return .waiting
        case .down: return .error
        case .flat: return .idle
        case .settled: return .done
        }
    }
}

struct TickerEmpty: View {
    @Environment(\.modePalette) private var palette
    var body: some View {
        Text("NO LISTINGS · MARKET CLOSED").font(palette.mono(10)).tracking(1.4).foregroundStyle(palette.faint)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Previews

private func tickerPreview(_ size: HUDSizeClass) -> some View {
    let ctx = ModeContext.demo(size)
    return TickerView(ctx: ctx).frame(width: ctx.size.width, height: ctx.size.height)
}

#Preview("Strip") { tickerPreview(.strip) }
#Preview("Column") { tickerPreview(.column) }
#Preview("Compact") { tickerPreview(.compact) }
#Preview("Regular") { tickerPreview(.regular) }
#Preview("Large") { tickerPreview(.large) }
