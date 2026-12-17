import Foundation

/// Pure maths behind the Candles HUD view: workstreams trade as tickers, their token spend is
/// charted as 5-minute candles, waiting droids rest on an order book and finished droids print
/// on the tape. Everything here is deterministic: the same droids and clock give the same market.
public enum CandlesLayout {

    /// Candle width in seconds.
    public static let bucket: TimeInterval = 300
    /// Group name and symbol for droids without a workstream (they trade "over the counter").
    public static let unassignedName = "UNASSIGNED"
    public static let unassignedSymbol = "OTC"

    // MARK: Model

    /// One 5-minute candle. Prices are tokens spent per bucket: `close` is this bucket's spend,
    /// `open` the previous bucket's, so a falling spend rate draws a down candle.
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
        public let tokens: Int
        public let waiting: Int
        public let errors: Int

        /// Tokens spent in the latest bucket.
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
        public let tokens: Int?
        public var id: String { droid.id }
    }

    public struct Market: Equatable, Sendable {
        public let tickers: [Ticker]
        /// Longest waiting first.
        public let bids: [Bid]
        /// Newest first.
        public let fills: [Fill]
        public let totalTokens: Int
        public var waiting: Int { bids.count }
        public var isClosed: Bool { tickers.isEmpty }
    }

    // MARK: Market

    /// The whole market for a fleet: tickers (largest spend first, unassigned last) with up to
    /// `count` candles each ending at `now`, the order book and the tape. Leading buckets where no
    /// ticker traded are dropped, keeping at least `minCandles`, so a young fleet fills its charts.
    public static func market(_ droids: [ModeDroid], now: Date, candles count: Int,
                              minCandles: Int = 12) -> Market {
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
                          droids: sorted, candles: candles(members, now: now, count: count),
                          tokens: members.reduce(0) { $0 + max($1.tokens ?? 0, 0) },
                          waiting: members.filter { $0.status == .waiting }.count,
                          errors: members.filter { $0.status == .error }.count)
        }
        tickers.sort { a, b in
            if a.isUnassigned != b.isUnassigned { return !a.isUnassigned }
            return a.tokens != b.tokens ? a.tokens > b.tokens : a.name < b.name
        }
        let firstTrade = (0..<max(count, 0)).first { k in tickers.contains { !$0.candles[k].isEmpty } } ?? count
        let drop = max(0, min(firstTrade, count - minCandles))
        if drop > 0 {
            tickers = tickers.map { t in
                Ticker(id: t.id, name: t.name, symbol: t.symbol, isUnassigned: t.isUnassigned, droids: t.droids,
                       candles: Array(t.candles.dropFirst(drop)), tokens: t.tokens, waiting: t.waiting,
                       errors: t.errors)
            }
        }

        let bids = droids.filter { $0.status == .waiting }
            .map { Bid(droid: $0, symbol: symbol(groupKey($0)), waited: waited($0, now: now)) }
            .sorted { $0.waited != $1.waited ? $0.waited > $1.waited : $0.id < $1.id }
        let fills = droids.filter { $0.status == .done }
            .map { Fill(droid: $0, symbol: symbol(groupKey($0)), at: $0.lastActivity ?? $0.startedAt,
                        tokens: $0.tokens) }
            .sorted { a, b in
                let ta = a.at ?? .distantPast, tb = b.at ?? .distantPast
                return ta != tb ? ta > tb : a.id < b.id
            }
        return Market(tickers: tickers, bids: bids, fills: fills,
                      totalTokens: droids.reduce(0) { $0 + max($1.tokens ?? 0, 0) })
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

    /// The stretch of time a droid's tokens are spread over: start to last activity, or to `now`
    /// while it is still active. Nil when it has no token usage.
    public static func life(_ d: ModeDroid, now: Date) -> (start: Date, end: Date)? {
        guard let t = d.tokens, t > 0 else { return nil }
        let active = d.status == .working || d.status == .waiting
        let end = min(active ? now : (d.lastActivity ?? d.startedAt ?? now), now)
        let start = min(d.startedAt ?? end, end)
        return (start, end)
    }

    /// Tokens a droid spent in the bucket (from, to], spreading its usage evenly over its life.
    /// A droid with no measurable life spends everything at its end.
    public static func spend(_ d: ModeDroid, from: Date, to: Date, now: Date) -> Double {
        guard let span = life(d, now: now), let tokens = d.tokens else { return 0 }
        let total = Double(tokens)
        let length = span.end.timeIntervalSince(span.start)
        if length <= 0 { return span.end > from && span.end <= to ? total : 0 }
        let lo = max(from, span.start), hi = min(to, span.end)
        guard hi > lo else { return 0 }
        return total * hi.timeIntervalSince(lo) / length
    }

    /// `count` candles of tokens per bucket, the last one ending at `now`. High and low add a
    /// small wiggle to each bucket from a stable hash of the droids trading in it.
    public static func candles(_ droids: [ModeDroid], now: Date, count: Int,
                               bucket: TimeInterval = bucket) -> [Candle] {
        guard count > 0, bucket > 0 else { return [] }
        let ordered = droids.sorted { $0.id < $1.id }
        func volume(_ k: Int) -> (total: Double, up: Double, down: Double) {
            let from = now.addingTimeInterval(-Double(count - k) * bucket)
            let to = from.addingTimeInterval(bucket)
            var total = 0.0, up = 0.0, down = 0.0
            for d in ordered {
                let c = spend(d, from: from, to: to, now: now)
                guard c > 0 else { continue }
                total += c
                up += c * 0.3 * unit(hash(d.id, k, salt: 1))
                down += c * 0.3 * unit(hash(d.id, k, salt: 2))
            }
            return (total, up, down)
        }
        var open = volume(-1).total
        return (0..<count).map { k in
            let v = volume(k)
            let close = v.total
            let candle = Candle(start: now.addingTimeInterval(-Double(count - k) * bucket),
                                open: open, high: max(open, close) + v.up,
                                low: max(0, min(open, close) - v.down), close: close)
            open = close
            return candle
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
    /// for "+N more".
    public static func fit(count: Int, space: Double, item: Double) -> Fit {
        let n = max(count, 0)
        guard item > 0, space > 0 else { return Fit(visible: 0, overflow: n) }
        let slots = Int((space / item).rounded(.down))
        if n <= slots { return Fit(visible: n, overflow: 0) }
        let visible = max(slots - 1, 0)
        return Fit(visible: visible, overflow: n - visible)
    }

    public struct Grid: Equatable, Sendable {
        public let columns: Int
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
