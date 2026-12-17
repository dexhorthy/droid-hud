import Foundation

/// Pure maths behind the Candles HUD view: workstreams trade as tickers, their token spend (or,
/// without token data, droid-minutes of activity) is charted as 5-minute candles, waiting droids rest on an order book and finished droids print
/// on the tape. Everything here is deterministic: the same droids and clock give the same market.
public enum CandlesLayout {

    /// Candle width in seconds.
    public static let bucket: TimeInterval = 300
    /// Group name and symbol for droids without a workstream (they trade "over the counter").
    public static let unassignedName = "UNASSIGNED"
    public static let unassignedSymbol = "OTC"

    // MARK: Model

    /// What a candle measures. Tokens when the fleet reports any usage; otherwise activity, so a
    /// fleet without token data still trades.
    public enum Measure: String, Equatable, Sendable {
        /// Tokens spent in the bucket.
        case tokens
        /// Droid-minutes active in the bucket: each droid counts from its start to its last
        /// activity, or to now while it is working or waiting.
        case minutes

        /// Unit after a total: "TOK" or "DROID-MIN".
        public var unit: String { self == .tokens ? "TOK" : "DROID-MIN" }
        /// Short unit for tight spots: "TOK" or "MIN".
        public var shortUnit: String { self == .tokens ? "TOK" : "MIN" }
        /// The chart's axis label.
        public var axis: String { "\(shortUnit) / 5M" }

        /// Tokens if any droid reports usage, otherwise minutes.
        public static func of(_ droids: [ModeDroid]) -> Measure {
            droids.contains { ($0.tokens ?? 0) > 0 } ? .tokens : .minutes
        }
    }

    /// One 5-minute candle. Prices are the measure per bucket (tokens or droid-minutes): `close`
    /// is this bucket's value, `open` the previous bucket's, so a falling rate draws a down candle.
    public struct Candle: Equatable, Sendable {
        public let start: Date
        public let open: Double
        public let high: Double
        public let low: Double
        public let close: Double

        public init(start: Date, open: Double, high: Double, low: Double, close: Double) {
            self.start = start; self.open = open; self.high = high; self.low = low; self.close = close
        }

        public var isUp: Bool { close >= open }
        /// Nothing traded in this bucket or the one before it.
        public var isEmpty: Bool { high <= 0 }
    }

    /// A workstream listed as a ticker.
    public struct Ticker: Equatable, Sendable, Identifiable {
        /// The workstream name, or `unassignedName`.
        public let id: String
        public let name: String
        public let symbol: String
        public let isUnassigned: Bool
        /// Most urgent first, then most recently active.
        public let droids: [ModeDroid]
        public let candles: [Candle]
        /// Total tokens or droid-minutes, in `measure`.
        public let volume: Double
        public let measure: Measure
        public let waiting: Int
        public let errors: Int

        /// The latest bucket's value.
        public var last: Double { candles.last?.close ?? 0 }
        /// The latest candle's open (the bucket before).
        public var previous: Double { candles.last?.open ?? 0 }
        public var isUp: Bool { last >= previous }
        /// Strictly rising, for colour: a flat ticker is not green.
        public var isRising: Bool { last > previous }
        /// The droid a click on the ticker opens.
        public var lead: ModeDroid? { droids.first }
    }

    /// A waiting droid resting on the order book.
    public struct Bid: Equatable, Sendable, Identifiable {
        public let droid: ModeDroid
        public let symbol: String
        /// Seconds since the droid last did anything.
        public let waited: TimeInterval
        public var id: String { droid.id }
    }

    /// A finished droid printed on the tape.
    public struct Fill: Equatable, Sendable, Identifiable {
        public let droid: ModeDroid
        public let symbol: String
        public let at: Date?
        /// Tokens, or minutes active, in `measure`; nil when unknown.
        public let volume: Double?
        public let measure: Measure
        public var id: String { droid.id }
    }

    public struct Market: Equatable, Sendable {
        public let tickers: [Ticker]
        /// Longest waiting first.
        public let bids: [Bid]
        /// Newest first.
        public let fills: [Fill]
        public let measure: Measure
        /// Total tokens or droid-minutes across the fleet.
        public let totalVolume: Double
        public var waiting: Int { bids.count }
        public var isClosed: Bool { tickers.isEmpty }
    }

    // MARK: Market

    /// The whole market for a fleet: tickers (largest volume first, unassigned last) with up to
    /// `count` candles each ending at `now`, the order book and the tape. Leading buckets where no
    /// ticker traded are dropped, keeping at least `minCandles`, so a young fleet fills its charts.
    /// The measure is tokens when any droid reports usage, otherwise droid-minutes.
    public static func market(_ droids: [ModeDroid], now: Date, candles count: Int,
                              minCandles: Int = 12) -> Market {
        let measure = Measure.of(droids)
        var groups: [String: [ModeDroid]] = [:]
        for d in droids { groups[groupKey(d), default: []].append(d) }
        let named = groups.keys.filter { $0 != unassignedName }
        let syms = symbols(for: named)
        func symbol(_ key: String) -> String { key == unassignedName ? unassignedSymbol : (syms[key] ?? "XXX") }

        var tickers: [Ticker] = groups.map { key, members in
            let sorted = members.sorted { a, b in
                if a.status.urgency != b.status.urgency { return a.status.urgency < b.status.urgency }
                let ta = a.lastActivity ?? .distantPast, tb = b.lastActivity ?? .distantPast
                return ta != tb ? ta > tb : a.id < b.id
            }
            return Ticker(id: key, name: key, symbol: symbol(key), isUnassigned: key == unassignedName,
                          droids: sorted, candles: candles(members, now: now, count: count, measure: measure),
                          volume: members.reduce(0) { $0 + volume($1, now: now, measure: measure) },
                          measure: measure,
                          waiting: members.filter { $0.status == .waiting }.count,
                          errors: members.filter { $0.status == .error }.count)
        }
        tickers.sort { a, b in
            if a.isUnassigned != b.isUnassigned { return !a.isUnassigned }
            return a.volume != b.volume ? a.volume > b.volume : a.name < b.name
        }
        let firstTrade = (0..<max(count, 0)).first { k in tickers.contains { !$0.candles[k].isEmpty } } ?? count
        let drop = max(0, min(firstTrade, count - minCandles))
        if drop > 0 {
            tickers = tickers.map { t in
                Ticker(id: t.id, name: t.name, symbol: t.symbol, isUnassigned: t.isUnassigned, droids: t.droids,
                       candles: Array(t.candles.dropFirst(drop)), volume: t.volume, measure: t.measure,
                       waiting: t.waiting, errors: t.errors)
            }
        }

        let bids = droids.filter { $0.status == .waiting }
            .map { Bid(droid: $0, symbol: symbol(groupKey($0)), waited: waited($0, now: now)) }
            .sorted { $0.waited != $1.waited ? $0.waited > $1.waited : $0.id < $1.id }
        let fills = droids.filter { $0.status == .done }
            .map { d in
                Fill(droid: d, symbol: symbol(groupKey(d)), at: d.lastActivity ?? d.startedAt,
                     volume: measure == .tokens ? d.tokens.map(Double.init)
                         : (life(d, now: now, measure: .minutes) == nil ? nil : volume(d, now: now, measure: .minutes)),
                     measure: measure)
            }
            .sorted { a, b in
                let ta = a.at ?? .distantPast, tb = b.at ?? .distantPast
                return ta != tb ? ta > tb : a.id < b.id
            }
        return Market(tickers: tickers, bids: bids, fills: fills, measure: measure,
                      totalVolume: droids.reduce(0) { $0 + volume($1, now: now, measure: measure) })
    }

    /// The workstream a droid trades under; blank names count as unassigned.
    public static func groupKey(_ d: ModeDroid) -> String {
        let name = d.workstream?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty ? unassignedName : name
    }

    /// Seconds a waiting droid has been resting on the book.
    public static func waited(_ d: ModeDroid, now: Date) -> TimeInterval {
        max(0, now.timeIntervalSince(d.lastActivity ?? d.startedAt ?? now))
    }

    // MARK: Candles

    /// The stretch of time a droid's volume is spread over: start to last activity, or to `now`
    /// while it is working or waiting. Nil for tokens when it has no usage, and for minutes when
    /// it has no dates.
    public static func life(_ d: ModeDroid, now: Date, measure: Measure = .tokens) -> (start: Date, end: Date)? {
        switch measure {
        case .tokens: guard let t = d.tokens, t > 0 else { return nil }
        case .minutes: guard d.startedAt != nil || d.lastActivity != nil else { return nil }
        }
        let active = d.status == .working || d.status == .waiting
        let end = min(active ? now : (d.lastActivity ?? d.startedAt ?? now), now)
        let start = min(d.startedAt ?? end, end)
        return (start, end)
    }

    /// A droid's whole volume: its tokens, or the minutes of its life.
    public static func volume(_ d: ModeDroid, now: Date, measure: Measure = .tokens) -> Double {
        switch measure {
        case .tokens: return Double(max(d.tokens ?? 0, 0))
        case .minutes:
            guard let span = life(d, now: now, measure: .minutes) else { return 0 }
            return span.end.timeIntervalSince(span.start) / 60
        }
    }

    /// A droid's volume in the bucket (from, to]. Tokens are spread evenly over its life, and a
    /// droid with no measurable life spends everything at its end. Minutes are the overlap of its
    /// life with the bucket.
    public static func spend(_ d: ModeDroid, from: Date, to: Date, now: Date, measure: Measure = .tokens) -> Double {
        guard let span = life(d, now: now, measure: measure) else { return 0 }
        let length = span.end.timeIntervalSince(span.start)
        let lo = max(from, span.start), hi = min(to, span.end)
        switch measure {
        case .minutes:
            return hi > lo ? hi.timeIntervalSince(lo) / 60 : 0
        case .tokens:
            let total = Double(d.tokens ?? 0)
            if length <= 0 { return span.end > from && span.end <= to ? total : 0 }
            guard hi > lo else { return 0 }
            return total * hi.timeIntervalSince(lo) / length
        }
    }

    /// High and low wicks reach at most this share of the bucket's value...
    public static let wickShare = 0.15
    /// ...and at most this share of the chart's range, so steady trading keeps short wicks.
    public static let wickRangeShare = 0.25

    /// `count` candles of volume per bucket, the last one ending at `now`. High and low add a
    /// small wiggle to each bucket from a stable hash of the droids trading in it, capped by
    /// `wickShare` and `wickRangeShare`.
    public static func candles(_ droids: [ModeDroid], now: Date, count: Int,
                               bucket: TimeInterval = bucket, measure: Measure = .tokens) -> [Candle] {
        guard count > 0, bucket > 0 else { return [] }
        let ordered = droids.sorted { $0.id < $1.id }
        func volume(_ k: Int) -> (total: Double, up: Double, down: Double) {
            let from = now.addingTimeInterval(-Double(count - k) * bucket)
            let to = from.addingTimeInterval(bucket)
            var total = 0.0, up = 0.0, down = 0.0
            for d in ordered {
                let c = spend(d, from: from, to: to, now: now, measure: measure)
                guard c > 0 else { continue }
                total += c
                up += c * wickShare * unit(hash(d.id, k, salt: 1))
                down += c * wickShare * unit(hash(d.id, k, salt: 2))
            }
            return (total, up, down)
        }
        let v = (-1..<count).map(volume)
        let bodies = (0..<count).map { k in (open: v[k].total, close: v[k + 1].total) }
        let traded = bodies.filter { max($0.open, $0.close) > 0 }
        let top = traded.map { max($0.open, $0.close) }.max() ?? 0
        let bottom = traded.map { min($0.open, $0.close) }.min() ?? 0
        let cap = (top - bottom) * wickRangeShare
        return (0..<count).map { k in
            let b = bodies[k]
            return Candle(start: now.addingTimeInterval(-Double(count - k) * bucket),
                          open: b.open, high: max(b.open, b.close) + min(v[k + 1].up, cap),
                          low: max(0, min(b.open, b.close) - min(v[k + 1].down, cap)), close: b.close)
        }
    }

    /// FNV-1a over the id, bucket and salt; stable across runs and platforms (unlike `hashValue`).
    public static func hash(_ id: String, _ bucket: Int, salt: UInt8) -> UInt64 {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        func mix(_ b: UInt8) { h ^= UInt64(b); h = h &* 0x0000_0100_0000_01b3 }
        for b in id.utf8 { mix(b) }
        var k = UInt64(bitPattern: Int64(bucket))
        for _ in 0..<8 { mix(UInt8(k & 0xff)); k >>= 8 }
        mix(salt)
        return h
    }

    /// A hash mapped to 0..<1.
    public static func unit(_ h: UInt64) -> Double { Double(h % 10_000) / 10_000 }

    /// The price range a chart shows: lowest low to highest high, padded, never below zero.
    public static func range(_ candles: [Candle]) -> (lo: Double, hi: Double) {
        guard let lo0 = candles.map(\.low).min(), let hi0 = candles.map(\.high).max() else { return (0, 1) }
        var lo = lo0, hi = hi0
        if hi - lo < 1 { hi = lo + 1 }
        let pad = (hi - lo) * 0.08
        lo = max(0, lo - pad)
        hi += pad
        return (lo, hi)
    }

    /// Vertical position of `value` in a chart `height` tall (0 at the top).
    public static func y(_ value: Double, range: (lo: Double, hi: Double), height: Double) -> Double {
        let span = range.hi - range.lo
        guard span > 0 else { return height / 2 }
        let t = min(max((value - range.lo) / span, 0), 1)
        return height - t * height
    }

    /// Values scaled to 0...1 for a sparkline; a flat series sits at 0.5.
    public static func sparkline(_ values: [Double]) -> [Double] {
        guard let lo = values.min(), let hi = values.max() else { return [] }
        guard hi > lo else { return values.map { _ in 0.5 } }
        return values.map { ($0 - lo) / (hi - lo) }
    }

    // MARK: Symbols

    /// A 3–4 letter symbol for a workstream name ("droid-hud" → "DHUD", "billing" → "BLNG").
    public static func baseSymbol(_ name: String) -> String {
        let words = name.components(separatedBy: CharacterSet.letters.inverted)
            .map { $0.uppercased().filter { $0.isASCII && $0.isLetter } }
            .filter { !$0.isEmpty }
        guard let first = words.first else { return "WSX" }
        var s: String
        switch words.count {
        case 1: s = compress(first, to: 4)
        case 2: s = String(first.prefix(1)) + compress(words[1], to: 3)
        default: s = String(words.prefix(4).compactMap(\.first))
        }
        while s.count < 3 { s += "X" }
        return s
    }

    /// First letter, then consonants (no doubles), then vowels, up to `n` letters.
    static func compress(_ word: String, to n: Int) -> String {
        guard let head = word.first else { return "" }
        if word.count <= n { return word }
        let vowels: Set<Character> = ["A", "E", "I", "O", "U"]
        var out = [head]
        for c in word.dropFirst() where out.count < n && !vowels.contains(c) && c != out.last { out.append(c) }
        if out.count < n {
            for c in word.dropFirst() where out.count < n && vowels.contains(c) { out.append(c) }
        }
        return String(out)
    }

    /// Unique letter-only symbols for workstream names, assigned in name order so a ticker keeps
    /// its symbol as spend changes. `unassignedSymbol` is reserved.
    public static func symbols(for names: [String]) -> [String: String] {
        let letters = (65...90).map { String(UnicodeScalar(UInt8($0))) }
        var taken: Set<String> = [unassignedSymbol]
        var out: [String: String] = [:]
        for name in Set(names).sorted() {
            let base = baseSymbol(name)
            var sym = base
            if taken.contains(sym) {
                let stem3 = String(base.prefix(3)), stem2 = String(base.prefix(2))
                var candidates = letters.map { stem3 + $0 }
                for a in letters { for b in letters { candidates.append(stem2 + a + b) } }
                sym = candidates.first { !taken.contains($0) } ?? base
            }
            taken.insert(sym)
            out[name] = sym
        }
        return out
    }

    // MARK: Formatting

    /// Tokens as a price: "0", "820", "12.4K", "412K", "1.20M", "120M".
    public static func price(_ v: Double) -> String {
        let t = max(0, v.isFinite ? v : 0)
        if t < 1_000 { return String(Int(t.rounded())) }
        if t < 99_950 { return String(format: "%.1fK", t / 1_000) }
        if t < 999_500 { return String(format: "%.0fK", t / 1_000) }
        if t < 99_995_000 { return String(format: "%.2fM", t / 1_000_000) }
        return String(format: "%.0fM", t / 1_000_000)
    }

    public static func price(_ tokens: Int?) -> String {
        guard let tokens else { return "--" }
        return price(Double(tokens))
    }

    /// A value in `measure` as a price. Minutes under 10 keep a decimal ("4.6"); larger values
    /// read like tokens ("312", "2.9K").
    public static func price(_ v: Double, measure: Measure) -> String {
        guard measure == .minutes else { return price(v) }
        let t = max(0, v.isFinite ? v : 0)
        if t == 0 { return "0" }
        if t < 9.95 { return String(format: "%.1f", t) }
        return price(t)
    }

    /// A fill's size on the tape: tokens as a price, minutes as a duration ("42m", "3h").
    public static func fillSize(_ v: Double?, measure: Measure) -> String {
        guard let v else { return "--" }
        return measure == .tokens ? price(v) : age(v * 60)
    }
    /// Change from `open` to `close` as a percentage: "+12.5%", "-40.0%", "NEW" from nothing.
    public static func change(open: Double, close: Double) -> String {
        if open <= 0 { return close > 0 ? "NEW" : "0.0%" }
        let pct = (close - open) / open * 100
        let s = String(format: "%.1f%%", abs(pct))
        return (pct >= 0 ? "+" : "-") + s
    }

    /// Compact duration: "now", "45s", "12m", "3h", "2d".
    public static func age(_ seconds: TimeInterval) -> String {
        let s = max(0, seconds.isFinite ? seconds : 0)
        if s < 5 { return "now" }
        if s < 60 { return "\(Int(s))s" }
        if s < 3_600 { return "\(Int(s / 60))m" }
        if s < 86_400 { return "\(Int(s / 3_600))h" }
        return "\(Int(s / 86_400))d"
    }

    /// Wall-clock time as "HH:MM", or "--:--" when unknown.
    public static func clock(_ date: Date?, timeZone: TimeZone = .current) -> String {
        guard let date else { return "--:--" }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        let c = cal.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", c.hour ?? 0, c.minute ?? 0)
    }

    // MARK: Fitting

    public struct Fit: Equatable, Sendable {
        public let visible: Int
        public let overflow: Int
        public init(visible: Int, overflow: Int) { self.visible = visible; self.overflow = overflow }
    }

    /// How many `item`-sized rows (or slots) fit in `space`; when some don't, one slot is kept
    /// for "+N more". A single slot shows a row rather than only a count.
    public static func fit(count: Int, space: Double, item: Double) -> Fit {
        let n = max(count, 0)
        guard item > 0, space > 0 else { return Fit(visible: 0, overflow: n) }
        let slots = Int((space / item).rounded(.down))
        if n <= slots { return Fit(visible: n, overflow: 0) }
        let visible = slots == 1 ? 1 : max(slots - 1, 0)
        return Fit(visible: visible, overflow: n - visible)
    }

    /// Whether a "+N more" row fits after the visible rows.
    public static func showsMore(_ fit: Fit, space: Double, item: Double) -> Bool {
        fit.overflow > 0 && Double(fit.visible + 1) * item <= space + 1e-9
    }

    /// How the tickers are drawn: chart cards in a grid, or one row each with a mini chart.
    public enum TickerPlan: Equatable, Sendable {
        case cards(Grid)
        case rows(Fit)
    }

    /// Cards when every ticker fits as a card at least `minCard` in size (cells are `gap` apart),
    /// otherwise rows `rowHeight` tall, with one row kept for "+N more" if some don't fit.
    /// A card is never spent on "+N more".
    public static func tickerPlan(count: Int, width: Double, height: Double, minCard: (width: Double, height: Double),
                                  gap: Double, maxColumns: Int, rowHeight: Double) -> TickerPlan {
        let g = grid(count: count, width: width + gap, height: height + gap, minCellWidth: minCard.width + gap,
                     minCellHeight: minCard.height + gap, maxColumns: maxColumns)
        if count > 0 && g.overflow == 0 { return .cards(g) }
        return .rows(fit(count: count, space: height, item: rowHeight))
    }

    /// Whether the book and tape sit beside the charts rather than below them: a wide space that
    /// is tall enough for cards.
    public static func sideBySide(width: Double, height: Double) -> Bool {
        width >= 640 && height >= 260 && width / max(height, 1) >= 1.25
    }

    public struct Grid: Equatable, Sendable {        public let columns: Int
        public let rows: Int
        public let visible: Int
        public let overflow: Int
        public init(columns: Int, rows: Int, visible: Int, overflow: Int) {
            self.columns = columns; self.rows = rows; self.visible = visible; self.overflow = overflow
        }
    }

    /// A chart grid for `count` tickers. Among the column counts that fit everything, picks the
    /// one whose cells are closest to `aspect` (width / height). If nothing fits, fills as many
    /// cells as possible and keeps the last for "+N more".
    public static func grid(count: Int, width: Double, height: Double, minCellWidth: Double,
                            minCellHeight: Double, maxColumns: Int, aspect: Double = 1.6) -> Grid {
        let n = max(count, 0)
        guard n > 0, width > 0, height > 0, minCellWidth > 0, minCellHeight > 0 else {
            return Grid(columns: 1, rows: 0, visible: 0, overflow: n)
        }
        let maxCols = max(1, min(maxColumns, Int(width / minCellWidth), n))
        let maxRows = Int(height / minCellHeight)
        guard maxRows > 0 else { return Grid(columns: 1, rows: 0, visible: 0, overflow: n) }
        var best: (cols: Int, rows: Int, score: Double)?
        for c in 1...maxCols {
            let r = (n + c - 1) / c
            guard r <= maxRows else { continue }
            let cellAspect = (width / Double(c)) / (height / Double(r))
            let score = abs(log(cellAspect / aspect))
            if best == nil || score < best!.score - 1e-9 { best = (c, r, score) }
        }
        if let best { return Grid(columns: best.cols, rows: best.rows, visible: n, overflow: 0) }
        let visible = maxCols * maxRows - 1
        return Grid(columns: maxCols, rows: maxRows, visible: visible, overflow: n - visible)
    }
}
