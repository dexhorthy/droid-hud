import DroidHUDCore
import SwiftUI

private typealias CL = CandlesLayout

/// A trading terminal. Each workstream is a ticker whose token spend (or droid-minutes of
/// activity, when the fleet reports no tokens) is charted as 5-minute candles; droids that need
/// you rest on the order book as orange bids, and finished droids print on the tape as fills.
enum CandlesMode {
    static let descriptor = ModeDescriptor(
        id: "candles", name: "Candles",
        blurb: "A trading terminal: workstreams chart token spend in 5-minute candles, droids that need you bid on the book.",
        symbol: "chart.bar.xaxis", category: .data,
        sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(CandlesView(ctx: $0)) })
}

private extension ModeDroid {
    var candlesHelp: String { "\(title) · \(status.label)" }
}

private extension CandlesLayout.Ticker {
    var help: String {
        let n = droids.count == 1 ? "1 droid" : "\(droids.count) droids"
        let lead = self.lead.map { "\n\($0.title) · \($0.status.label)" } ?? ""
        return "\(symbol) · \(name) · \(n)\(lead)"
    }
    var changeText: String { CL.change(open: previous, close: last) }
    var lastText: String { CL.price(last, measure: measure) }
    func changeColor(_ palette: DS.Palette) -> Color { isRising ? palette.status(.working) : palette.text2 }
}

// MARK: - Root

struct CandlesView: View {
    @Environment(\.modePalette) private var palette
    let ctx: ModeContext

    private var candleCount: Int {
        switch ctx.sizeClass {
        case .strip, .compact: return 16
        case .column, .regular, .large: return 24
        }
    }

    var body: some View {
        let market = CL.market(ctx.droids, now: ctx.now, candles: candleCount)
        GeometryReader { geo in
            let size = geo.size
            Group {
                if market.isClosed {
                    CandlesClosed(strip: ctx.sizeClass == .strip)
                } else if ctx.sizeClass == .strip {
                    CandlesStrip(market: market, ctx: ctx)
                } else if CL.sideBySide(width: Double(size.width), height: Double(size.height)) {
                    side(market, size: size)
                } else {
                    stacked(market, size: size)
                }
            }
            .frame(width: size.width, height: size.height)
        }
        .background(palette.bg)
        .clipped()
    }

    /// Charts on the left, the book and tape in a column on the right.
    private func side(_ m: CL.Market, size: CGSize) -> some View {
        VStack(spacing: 0) {
            CandlesHeader(market: m)
            CandlesRule()
            HStack(spacing: 0) {
                CandlesTickers(tickers: m.tickers, ctx: ctx, pad: DS.space(3))
                CandlesRule(vertical: true)
                CandlesBookTape(market: m, ctx: ctx, rowHeight: 26, showTitles: true)
                    .frame(width: min(300, max(220, size.width * 0.36)))
            }
        }
    }

    /// Charts above the book and tape. The charts are cards when every ticker fits as one,
    /// otherwise rows that take only what they need. When even rows leave too little room for
    /// the book and tape, a two-line footer shows the oldest bid and the latest fill instead.
    private func stacked(_ m: CL.Market, size: CGSize) -> some View {
        let n = CGFloat(m.tickers.count)
        let avail = max(0, size.height - CandlesHeader.height - DS.hairline)
        let rowsMin = min(n, 3) * CandlesTickers.rowHeight + CandlesTickers.basePad * 2
        let useBook = avail - rowsMin - DS.hairline >= CandlesBookTape.minHeight
        let bottomMin = useBook ? CandlesBookTape.minHeight : CandlesCompactFooter.height
        let room = max(0, avail - bottomMin - DS.hairline)
        let cardsH = useBook ? min(min(max(avail * 0.55, 150), 340), room) : room
        let cardsFit = if case .cards = CandlesTickers.plan(count: m.tickers.count,
                                                            size: CGSize(width: size.width, height: cardsH)) {
            true
        } else {
            false
        }
        let rowsNeed = n * CandlesTickers.maxRowHeight + CandlesTickers.basePad * 2
        let tickersH = cardsFit ? cardsH : (useBook ? min(rowsNeed, room) : room)
        return VStack(spacing: 0) {
            CandlesHeader(market: m)
            CandlesRule()
            CandlesTickers(tickers: m.tickers, ctx: ctx).frame(height: tickersH)
            CandlesRule()
            if useBook {
                CandlesBookTape(market: m, ctx: ctx, rowHeight: 24, showTitles: size.width >= 300)
            } else {
                Spacer(minLength: 0)
                CandlesCompactFooter(market: m, ctx: ctx)
            }
        }
    }
}
struct CandlesRule: View {
    @Environment(\.modePalette) private var palette
    var vertical = false
    var body: some View {
        if vertical {
            Rectangle().fill(palette.line).frame(width: DS.hairline)
        } else {
            Rectangle().fill(palette.line).frame(height: DS.hairline)
        }
    }
}

// MARK: - Header

struct CandlesHeader: View {
    @Environment(\.modePalette) private var palette
    static let height: CGFloat = 30
    let market: CandlesLayout.Market

    var body: some View {
        HStack(spacing: DS.space(2)) {
            HStack(spacing: 6) {
                Text("CANDLES").dsLabel(palette.text, size: 10, in: palette)
                Text("5M").dsLabel(palette.faint, size: 9, in: palette)
            }
            .fixedSize()
            Spacer(minLength: DS.space(1))
            ViewThatFits(in: .horizontal) {
                stats(full: true)
                stats(full: false)
                bids
            }
        }
        .lineLimit(1)
        .padding(.horizontal, DS.space(3))
        .frame(height: Self.height)
    }

    private func stats(full: Bool) -> some View {
        let n = market.tickers.count
        let m = market.measure
        let tickers = full ? (n == 1 ? "1 TICKER" : "\(n) TICKERS") : "\(n) TKR"
        let volume = CL.price(market.totalVolume, measure: m) + " " + (full ? m.unit : m.shortUnit)
        return HStack(spacing: 6) {
            Text(tickers).dsLabel(palette.text2, size: 9, in: palette)
            dot
            Text(volume).dsLabel(palette.text2, size: 9, in: palette)
                .help(m == .tokens ? "Tokens spent" : "No token usage reported: candles show droid-minutes of activity")
            dot
            bids
        }
        .monospacedDigit()
        .fixedSize()
    }

    private var dot: some View { Text("·").dsLabel(palette.faint, size: 9, in: palette) }

    private var bids: some View {
        let w = market.waiting
        return Text(w == 1 ? "1 BID" : "\(w) BIDS")
            .dsLabel(w > 0 ? palette.accent : palette.faint, size: 9, in: palette)
            .monospacedDigit()
            .fixedSize()
            .help(w > 0 ? "\(w) waiting on you" : "Nothing is waiting on you")
    }
}

// MARK: - Chart

/// Candles for one ticker. Up candles are hollow muted green (filled when too thin to read
/// hollow), down candles are filled grey, wicks are 1pt. Empty buckets are a faint dash.
struct CandlesChart: View {
    @Environment(\.modePalette) private var palette
    let candles: [CandlesLayout.Candle]
    var grid = true
    /// Narrower than this per candle, the oldest candles are left out.
    var minPitch: CGFloat = 3

    var body: some View {
        Canvas { gc, size in
            guard !candles.isEmpty, size.width > 2, size.height > 2 else { return }
            let candles = Array(candles.suffix(max(1, Int(size.width / minPitch))))
            let range = CL.range(candles)
            let h = Double(size.height)
            if grid {
                for f in [0.25, 0.5, 0.75] {
                    let y = (size.height * f).rounded(.down)
                    gc.fill(Path(CGRect(x: 0, y: y, width: size.width, height: DS.Stroke.hairline)),
                            with: .color(palette.line))
                }
            }
            let pitch = size.width / CGFloat(candles.count)
            let bodyW = max(1, (pitch * 0.6).rounded(.down))
            let green = palette.status(.working)
            for (i, c) in candles.enumerated() {
                let cx = ((CGFloat(i) + 0.5) * pitch).rounded(.down)
                if c.isEmpty {
                    gc.fill(Path(CGRect(x: cx - bodyW / 2, y: size.height - 1, width: bodyW, height: 1)),
                            with: .color(palette.faint))
                    continue
                }
                let yH = CGFloat(CL.y(c.high, range: range, height: h))
                let yL = CGFloat(CL.y(c.low, range: range, height: h))
                let yO = CGFloat(CL.y(c.open, range: range, height: h))
                let yC = CGFloat(CL.y(c.close, range: range, height: h))
                let top = min(yO, yC)
                let bodyH = max(1, abs(yO - yC))
                let color = c.isUp ? green : palette.text2
                let rect = CGRect(x: cx - bodyW / 2, y: top, width: bodyW, height: bodyH)
                if yH < top {
                    gc.fill(Path(CGRect(x: cx - 0.5, y: yH, width: 1, height: top - yH)), with: .color(color))
                }
                if yL > top + bodyH {
                    gc.fill(Path(CGRect(x: cx - 0.5, y: top + bodyH, width: 1, height: yL - top - bodyH)),
                            with: .color(color))
                }
                if c.isUp && bodyW >= 4 && bodyH >= 3 {
                    gc.stroke(Path(rect.insetBy(dx: 0.5, dy: 0.5)), with: .color(color), lineWidth: 1)
                } else {
                    gc.fill(Path(rect), with: .color(color))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// The ticker's closes as a 1pt line.
struct CandlesSparkline: View {
    @Environment(\.modePalette) private var palette
    let ticker: CandlesLayout.Ticker

    var body: some View {
        Canvas { gc, size in
            let ys = CL.sparkline(ticker.candles.map(\.close))
            guard ys.count > 1 else { return }
            let step = (size.width - 1) / CGFloat(ys.count - 1)
            var p = Path()
            for (i, v) in ys.enumerated() {
                let pt = CGPoint(x: 0.5 + CGFloat(i) * step, y: 1 + (size.height - 2) * CGFloat(1 - v))
                if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
            }
            gc.stroke(p, with: .color(ticker.changeColor(palette)),
                      style: StrokeStyle(lineWidth: 1, lineCap: .round, lineJoin: .round))
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Tickers, cards and rows

/// The tickers as chart cards when every one fits at a readable size, otherwise one row each
/// with a mini chart and a one-line "+N MORE" when some don't fit.
struct CandlesTickers: View {
    let tickers: [CandlesLayout.Ticker]
    let ctx: ModeContext
    var pad: CGFloat = CandlesTickers.basePad

    static let rowHeight: CGFloat = 26
    static let maxRowHeight: CGFloat = 36
    static let basePad: CGFloat = DS.space(2)
    static let gap: CGFloat = DS.space(2)
    static let minCard = CGSize(width: 170, height: 116)

    static func plan(count: Int, size: CGSize, pad: CGFloat = basePad) -> CandlesLayout.TickerPlan {
        let w = Double(max(0, size.width - pad * 2)), h = Double(max(0, size.height - pad * 2))
        return CL.tickerPlan(count: count, width: w, height: h,
                             minCard: (Double(minCard.width), Double(minCard.height)), gap: Double(gap),
                             maxColumns: max(1, min(4, Int(w / 190))), rowHeight: Double(rowHeight))
    }

    var body: some View {
        GeometryReader { geo in
            let inner = CGSize(width: max(0, geo.size.width - pad * 2), height: max(0, geo.size.height - pad * 2))
            Group {
                switch Self.plan(count: tickers.count, size: geo.size, pad: pad) {
                case .cards(let g): cards(g, inner: inner).padding(pad)
                case .rows(let fit): rows(fit, inner: inner).padding(.vertical, pad)
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
        }
        .clipped()
    }

    private func cards(_ g: CandlesLayout.Grid, inner: CGSize) -> some View {
        let gap = Self.gap
        let cols = CGFloat(max(g.columns, 1)), rows = CGFloat(max(g.rows, 1))
        let cw = max(0, (inner.width - gap * (cols - 1)) / cols)
        let ch = max(0, (inner.height - gap * (rows - 1)) / rows)
        return VStack(spacing: gap) {
            ForEach(0..<g.rows, id: \.self) { r in
                HStack(spacing: gap) {
                    ForEach(0..<g.columns, id: \.self) { c in
                        let i = r * g.columns + c
                        if i < g.visible {
                            CandlesTickerCard(ticker: tickers[i], ctx: ctx).frame(width: cw, height: ch)
                        } else {
                            Color.clear.frame(width: cw, height: ch)
                        }
                    }
                }
            }
        }
        .frame(width: inner.width, height: inner.height, alignment: .topLeading)
    }

    private func rows(_ fit: CandlesLayout.Fit, inner: CGSize) -> some View {
        let rowH = fit.overflow > 0 ? Self.rowHeight
            : min(Self.maxRowHeight, inner.height / CGFloat(max(tickers.count, 1)))
        return VStack(spacing: 0) {
            ForEach(tickers.prefix(fit.visible)) { t in
                CandlesTickerRow(ticker: t, ctx: ctx).frame(height: rowH)
            }
            if CL.showsMore(fit, space: Double(inner.height), item: Double(Self.rowHeight)) {
                CandlesMore(count: fit.overflow,
                            help: tickers.suffix(fit.overflow).map { "\($0.symbol) · \($0.name)" })
                    .frame(height: Self.rowHeight)
            }
        }
        .frame(width: inner.width + pad * 2, height: inner.height, alignment: .top)
    }
}
struct CandlesTickerCard: View {
    @Environment(\.modePalette) private var palette
    let ticker: CandlesLayout.Ticker
    let ctx: ModeContext
    @State private var hovered = false

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            VStack(alignment: .leading, spacing: 6) {
                quote(showName: w >= 190)
                if h >= 118 { meta }
                CandlesChart(candles: ticker.candles)
                if h >= 150 { axis }
            }
            .padding(DS.space(2))
            .frame(width: w, height: h, alignment: .topLeading)
        }
        .background(hovered ? palette.hover : palette.surface, in: RoundedRectangle(cornerRadius: DS.Radius.lg))
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.lg).strokeBorder(palette.line, lineWidth: DS.hairline))
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
        .onTapGesture { if let id = ticker.lead?.id { ctx.open(id) } }
        .help(ticker.help)
    }

    private func quote(showName: Bool) -> some View {
        HStack(spacing: 6) {
            Text(ticker.symbol).font(palette.mono(12)).foregroundStyle(palette.text).fixedSize()
            if showName {
                Text(ticker.isUnassigned ? "unassigned" : ticker.name)
                    .font(palette.mono(9)).foregroundStyle(palette.faint)
                    .lineLimit(1).truncationMode(.tail)
            }
            Spacer(minLength: 4)
            Text(ticker.lastText).font(palette.mono(12)).monospacedDigit().foregroundStyle(palette.text)
                .fixedSize()
            Text(ticker.changeText).font(palette.mono(9)).monospacedDigit().foregroundStyle(ticker.changeColor(palette))
                .fixedSize()
        }
        .lineLimit(1)
    }

    private var meta: some View {
        let n = ticker.droids.count
        return HStack(spacing: 6) {
            let droids = n == 1 ? "1 DROID" : "\(n) DROIDS"
            ViewThatFits(in: .horizontal) {
                Text("\(droids) · \(CL.price(ticker.volume, measure: ticker.measure)) \(ticker.measure.shortUnit)")
                    .fixedSize()
                Text(droids).fixedSize()
            }
            .dsLabel(palette.faint, size: 8, in: palette)
            .lineLimit(1)
            Spacer(minLength: 4)
            if ticker.errors > 0 {
                HStack(spacing: 3) {
                    Rectangle().fill(palette.status(.error)).frame(width: 5, height: 5)
                    Text("\(ticker.errors) ERR").dsLabel(palette.status(.error), size: 8, in: palette)
                }
                .fixedSize()
            }
            if ticker.waiting > 0 {
                Text(ticker.waiting == 1 ? "1 BID" : "\(ticker.waiting) BIDS").dsLabel(palette.accent, size: 8, in: palette)
                    .fixedSize()
            }
        }
        .monospacedDigit()
    }

    private var axis: some View {
        HStack {
            Text("-" + CL.age(Double(ticker.candles.count) * CL.bucket).uppercased())
            Spacer(minLength: 4)
            Text(ticker.measure.axis)
            Spacer(minLength: 4)
            Text("NOW")
        }
        .font(palette.mono(8)).foregroundStyle(palette.faint)
        .lineLimit(1)
    }
}

struct CandlesTickerRow: View {
    @Environment(\.modePalette) private var palette
    let ticker: CandlesLayout.Ticker
    let ctx: ModeContext
    @State private var hovered = false

    var body: some View {
        HStack(spacing: 6) {
            Text(ticker.symbol).font(palette.mono(11)).foregroundStyle(palette.text)
                .lineLimit(1).frame(width: 34, alignment: .leading)
            CandlesChart(candles: ticker.candles, grid: false, minPitch: 4)
                .padding(.vertical, 4)
            Text(ticker.lastText).font(palette.mono(11)).monospacedDigit().foregroundStyle(palette.text)
                .lineLimit(1).frame(width: 40, alignment: .trailing)
            Text(ticker.changeText).font(palette.mono(9)).monospacedDigit().foregroundStyle(ticker.changeColor(palette))
                .lineLimit(1).frame(width: 42, alignment: .trailing)
        }
        .padding(.horizontal, DS.space(3))
        .frame(maxHeight: .infinity)
        .background(hovered ? palette.hover : Color.clear)
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
        .onTapGesture { if let id = ticker.lead?.id { ctx.open(id) } }
        .help(ticker.help)
    }
}

// MARK: - Order book and tape

/// The order book above the tape. The book takes what its bids need, up to a little over half.
struct CandlesBookTape: View {
    /// Room for both panels' headers and two rows each; with less, "+N MORE" crowds out the rows.
    static let minHeight: CGFloat = (candlesPanelHeader + 24 * 2) * 2 + DS.hairline
    let market: CandlesLayout.Market
    let ctx: ModeContext
    let rowHeight: CGFloat
    let showTitles: Bool

    var body: some View {
        GeometryReader { geo in
            let h = geo.size.height
            let minPanel = candlesPanelHeader + rowHeight + DS.space(1)
            let need = candlesPanelHeader + CGFloat(max(market.bids.count, 1)) * rowHeight + DS.space(1)
            let bookH = max(min(need, h * 0.55), min(minPanel, h / 2))
            VStack(spacing: 0) {
                CandlesPanel(title: "ORDER BOOK", rowHeight: rowHeight, count: market.bids.count,
                             empty: "NO BIDS · NOTHING NEEDS YOU",
                             overflowHelp: { market.bids.suffix($0).map(\.droid.title) }) { i in
                    CandlesBidRow(bid: market.bids[i], ctx: ctx)
                }
                .frame(height: bookH)
                CandlesRule()
                CandlesPanel(title: "TAPE", rowHeight: rowHeight, count: market.fills.count,
                             empty: "NO FILLS YET",
                             overflowHelp: { market.fills.suffix($0).map(\.droid.title) }) { i in
                    CandlesFillRow(fill: market.fills[i], ctx: ctx, showTitle: showTitles)
                }
                .frame(maxHeight: .infinity)
            }
        }
    }
}

private let candlesPanelHeader: CGFloat = 24

struct CandlesPanel<Row: View>: View {
    @Environment(\.modePalette) private var palette
    let title: String
    let rowHeight: CGFloat
    let count: Int
    let empty: String
    let overflowHelp: (Int) -> [String]
    @ViewBuilder let row: (Int) -> Row

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(title).dsLabel(palette.text2, size: 9, in: palette)
                Spacer(minLength: 4)
                if count > 0 {
                    Text("\(count)").font(palette.mono(9)).monospacedDigit().foregroundStyle(palette.faint)
                }
            }
            .lineLimit(1)
            .padding(.horizontal, DS.space(3))
            .frame(height: candlesPanelHeader)
            GeometryReader { geo in
                let fit = CL.fit(count: count, space: Double(geo.size.height), item: Double(rowHeight))
                VStack(spacing: 0) {
                    if count == 0 {
                        Text(empty).dsLabel(palette.faint, size: 9, in: palette)
                            .lineLimit(1).truncationMode(.tail)
                            .padding(.horizontal, DS.space(3))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .frame(height: rowHeight)
                    }
                    ForEach(0..<fit.visible, id: \.self) { i in
                        row(i).frame(height: rowHeight)
                    }
                    if CL.showsMore(fit, space: Double(geo.size.height), item: Double(rowHeight)) {
                        CandlesMore(count: fit.overflow, help: overflowHelp(fit.overflow))
                            .frame(height: rowHeight)
                    }
                }
                .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
            }
            .clipped()
        }
    }
}

struct CandlesMore: View {
    @Environment(\.modePalette) private var palette
    let count: Int
    let help: [String]

    var body: some View {
        Text("+\(count) MORE").dsLabel(palette.faint, size: 9, in: palette).monospacedDigit()
            .lineLimit(1)
            .padding(.horizontal, DS.space(3))
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .help(help.joined(separator: "\n"))
    }
}

/// A waiting droid as a resting bid. The only orange in the view.
struct CandlesBidRow: View {
    @Environment(\.modePalette) private var palette
    let bid: CandlesLayout.Bid
    let ctx: ModeContext
    @State private var hovered = false

    var body: some View {
        HStack(spacing: 6) {
            Text("BID").font(palette.mono(10)).foregroundStyle(palette.accent).fixedSize()
            Text(bid.symbol).font(palette.mono(10)).foregroundStyle(palette.accent)
                .lineLimit(1).frame(width: 30, alignment: .leading)
            Text(bid.droid.title).font(palette.sans(11)).foregroundStyle(palette.text)
                .lineLimit(1).truncationMode(.tail)
            Spacer(minLength: 4)
            Text(CL.age(bid.waited)).font(palette.mono(10)).monospacedDigit().foregroundStyle(palette.accent).fixedSize()
        }
        .padding(.horizontal, DS.space(3))
        .frame(maxHeight: .infinity)
        .background(hovered ? palette.hover : Color.clear)
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
        .onTapGesture { ctx.open(bid.droid.id) }
        .help(bid.droid.candlesHelp)
    }
}

/// A finished droid printed on the tape: "<HH:MM> <SYM> FILLED <tokens or minutes>".
struct CandlesFillRow: View {
    @Environment(\.modePalette) private var palette
    let fill: CandlesLayout.Fill
    let ctx: ModeContext
    let showTitle: Bool
    @State private var hovered = false

    var body: some View {
        HStack(spacing: 6) {
            Text(CL.clock(fill.at)).font(palette.mono(10)).monospacedDigit().foregroundStyle(palette.faint).fixedSize()
            Text(fill.symbol).font(palette.mono(10)).foregroundStyle(palette.text)
                .lineLimit(1).frame(width: 30, alignment: .leading)
            Text("FILLED").font(palette.mono(10)).foregroundStyle(palette.text2).fixedSize()
            Text(CL.fillSize(fill.volume, measure: fill.measure)).font(palette.mono(10)).monospacedDigit().foregroundStyle(palette.text).fixedSize()
            if showTitle {
                Text(fill.droid.title).font(palette.sans(11)).foregroundStyle(palette.faint)
                    .lineLimit(1).truncationMode(.tail)
                    .padding(.leading, 2)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, DS.space(3))
        .frame(maxHeight: .infinity)
        .background(hovered ? palette.hover : Color.clear)
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
        .onTapGesture { ctx.open(fill.droid.id) }
        .help(fill.droid.candlesHelp)
    }
}

/// Compact: the longest-resting bid and the latest fill, one line each.
struct CandlesCompactFooter: View {
    @Environment(\.modePalette) private var palette
    static let height: CGFloat = 52
    let market: CandlesLayout.Market
    let ctx: ModeContext

    var body: some View {
        VStack(spacing: 0) {
            if market.bids.isEmpty && market.fills.isEmpty {
                Text("NO BIDS · NO FILLS").dsLabel(palette.faint, size: 9, in: palette).lineLimit(1)
                    .frame(maxWidth: .infinity).frame(height: 26)
            } else {
                if let bid = market.bids.first {
                    CandlesBidRow(bid: bid, ctx: ctx).frame(height: 24)
                }
                if let fill = market.fills.first {
                    CandlesFillRow(fill: fill, ctx: ctx, showTitle: false).frame(height: 24)
                }
            }
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Strip

/// One line: the tickers with their last price and a sparkline, the bids, the latest fill.
struct CandlesStrip: View {
    @Environment(\.modePalette) private var palette
    let market: CandlesLayout.Market
    let ctx: ModeContext
    private let slot: CGFloat = 128

    var body: some View {
        HStack(spacing: 0) {
            Text("CANDLES").dsLabel(palette.text, size: 10, in: palette).lineLimit(1).fixedSize()
                .padding(.horizontal, DS.space(3))
            CandlesRule(vertical: true).padding(.vertical, DS.space(3))
            GeometryReader { geo in
                let fit = CL.fit(count: market.tickers.count, space: Double(geo.size.width - DS.space(2)),
                                 item: Double(slot))
                HStack(spacing: 0) {
                    ForEach(market.tickers.prefix(fit.visible)) { t in
                        CandlesStripTicker(ticker: t, ctx: ctx).frame(width: slot)
                    }
                    if CL.showsMore(fit, space: Double(geo.size.width - DS.space(2)), item: Double(slot)) {
                        Text("+\(fit.overflow) MORE").dsLabel(palette.faint, size: 9, in: palette).lineLimit(1).fixedSize()
                            .padding(.horizontal, DS.space(2))
                            .help(market.tickers.suffix(fit.overflow).map { "\($0.symbol) · \($0.name)" }
                                .joined(separator: "\n"))
                    }
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, DS.space(1))
                .frame(width: geo.size.width, height: geo.size.height)
            }
            .clipped()
            CandlesRule(vertical: true).padding(.vertical, DS.space(3))
            bids
            CandlesRule(vertical: true).padding(.vertical, DS.space(3))
            fill
        }
    }

    private var bids: some View {
        let w = market.waiting
        let first = market.bids.first
        return HStack(spacing: 6) {
            if w > 0 { Circle().fill(palette.accent).frame(width: 6, height: 6) }
            Text(w == 1 ? "1 BID" : "\(w) BIDS").dsLabel(w > 0 ? palette.accent : palette.faint, size: 10, in: palette)
                .monospacedDigit()
        }
        .lineLimit(1).fixedSize()
        .padding(.horizontal, DS.space(3))
        .frame(maxHeight: .infinity)
        .contentShape(Rectangle())
        .onTapGesture { if let first { ctx.open(first.droid.id) } }
        .help(market.bids.isEmpty ? "Nothing is waiting on you"
              : market.bids.map { "\($0.symbol) · \($0.droid.candlesHelp)" }.joined(separator: "\n"))
    }

    @ViewBuilder private var fill: some View {
        if let f = market.fills.first {
            HStack(spacing: 6) {
                Text(CL.clock(f.at)).foregroundStyle(palette.faint)
                Text(f.symbol).foregroundStyle(palette.text)
                Text("FILLED").foregroundStyle(palette.text2)
                Text(CL.fillSize(f.volume, measure: f.measure)).foregroundStyle(palette.text)
            }
            .font(palette.mono(10)).monospacedDigit()
            .lineLimit(1).fixedSize()
            .padding(.horizontal, DS.space(3))
            .frame(maxHeight: .infinity)
            .contentShape(Rectangle())
            .onTapGesture { ctx.open(f.droid.id) }
            .help(f.droid.candlesHelp)
        } else {
            Text("NO FILLS").dsLabel(palette.faint, size: 9, in: palette).lineLimit(1).fixedSize()
                .padding(.horizontal, DS.space(3))
        }
    }
}

struct CandlesStripTicker: View {
    @Environment(\.modePalette) private var palette
    let ticker: CandlesLayout.Ticker
    let ctx: ModeContext
    @State private var hovered = false

    var body: some View {
        HStack(spacing: 6) {
            Text(ticker.symbol).font(palette.mono(11)).foregroundStyle(palette.text)
                .lineLimit(1).frame(width: 30, alignment: .leading)
            Text(ticker.lastText).font(palette.mono(11)).monospacedDigit().foregroundStyle(palette.text2)
                .lineLimit(1).frame(width: 38, alignment: .trailing)
            CandlesSparkline(ticker: ticker).frame(width: 32, height: 14)
        }
        .padding(.horizontal, DS.space(1))
        .frame(maxHeight: .infinity)
        .background(hovered ? palette.hover : Color.clear, in: RoundedRectangle(cornerRadius: DS.Radius.sm))
        .padding(.vertical, DS.space(2))
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
        .onTapGesture { if let id = ticker.lead?.id { ctx.open(id) } }
        .help(ticker.help)
    }
}

// MARK: - Empty

/// No droids: the market is closed. One calm line of flat candles and a label.
struct CandlesClosed: View {
    @Environment(\.modePalette) private var palette
    let strip: Bool

    var body: some View {
        if strip {
            HStack(spacing: DS.space(3)) {
                dashes(count: 5)
                Text("MARKET CLOSED · NO DROIDS TRADING").dsLabel(palette.faint, size: 10, in: palette).lineLimit(1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(spacing: DS.space(3)) {
                dashes(count: 9)
                Text("MARKET CLOSED").dsLabel(palette.text2, size: 11, in: palette).lineLimit(1)
                Text("NO DROIDS TRADING").dsLabel(palette.faint, size: 9, in: palette).lineLimit(1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func dashes(count: Int) -> some View {
        HStack(spacing: 5) {
            ForEach(0..<count, id: \.self) { _ in
                Rectangle().fill(palette.faint).frame(width: 5, height: 1)
            }
        }
        .accessibilityHidden(true)
    }
}

// MARK: - Previews

private func candlesPreview(_ size: HUDSizeClass, count: Int = 12, tokens: Bool = true,
                            frame: CGSize? = nil) -> some View {
    let droids = ModeDroid.demo(count: count).map { d in
        tokens ? d : ModeDroid(id: d.id, title: d.title, status: d.status, workstream: d.workstream,
                               machine: d.machine, startedAt: d.startedAt, lastActivity: d.lastActivity,
                               progress: d.progress, tokens: nil)
    }
    let demo = ModeContext.demo(size, droids: droids)
    let ctx = ModeContext(droids: droids, sizeClass: size, size: frame ?? demo.size, now: demo.now,
                          reduceMotion: false, open: { _ in }, focus: { _ in })
    return CandlesView(ctx: ctx).frame(width: ctx.size.width, height: ctx.size.height)
}

#Preview("Strip") { candlesPreview(.strip) }
#Preview("Column") { candlesPreview(.column) }
#Preview("Compact") { candlesPreview(.compact) }
#Preview("Regular") { candlesPreview(.regular) }
#Preview("Large") { candlesPreview(.large) }
#Preview("Large · 60") { candlesPreview(.large, count: 60) }
#Preview("Regular · closed") { candlesPreview(.regular, count: 0) }
#Preview("No tokens") { candlesPreview(.regular, count: 24, tokens: false) }
#Preview("Regular · under HUD chrome") { candlesPreview(.regular, frame: CGSize(width: 420, height: 370)) }
#Preview("Large · under HUD chrome") { candlesPreview(.large, frame: CGSize(width: 800, height: 450)) }
