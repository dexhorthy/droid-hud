import DroidHUDCore
import SwiftUI

/// A speedrun splits timer. Every droid is a segment timed against the fleet's personal best (its median
/// segment time). Gold marks finished segments well under it; a segment that needs you stops the run clock.
enum SplitsMode {
    static let descriptor = ModeDescriptor(
        id: "splits", name: "Splits",
        blurb: "A speedrun splits timer: every droid is a segment against your personal best.",
        symbol: "stopwatch", category: .game,
        sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(SplitsView(ctx: $0)) })
}

private typealias SL = SplitsLayout

// MARK: - Model

/// Everything the view draws for one moment of the run.
struct SplitsRun {
    let segments: [SplitsLayout.Segment]
    let current: Int?
    let timer: SplitsLayout.Timer?
    let pb: Double?
    let tally: SplitsLayout.Tally
    let droids: [String: ModeDroid]

    init(_ droids: [ModeDroid], now: Date) {
        let entries = droids.map {
            SplitsLayout.Entry(id: $0.id, title: $0.title, status: SplitsLayout.Status(rawValue: $0.status.rawValue) ?? .idle,
                               startedAt: $0.startedAt, lastActivity: $0.lastActivity)
        }
        segments = SL.segments(entries, now: now)
        current = SL.currentIndex(segments)
        timer = SL.timer(entries, now: now)
        pb = SL.personalBest(entries, now: now)
        tally = SL.tally(segments)
        self.droids = Dictionary(droids.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
    }

    var lastSplit: SplitsLayout.Segment? { segments.last { $0.phase == .split } }
}

enum SplitsStyle {
    static func deltaColor(_ s: SplitsLayout.Segment, _ palette: DS.Palette) -> Color {
        switch s.phase {
        case .paused: return palette.accent
        case .reset: return palette.status(.error)
        case .upcoming: return palette.faint
        case .split, .running:
            guard let d = s.delta else { return palette.faint }
            return d < 0 ? palette.status(.working) : palette.text2
        }
    }

    static func deltaText(_ s: SplitsLayout.Segment) -> String {
        switch s.phase {
        case .paused: return "PAUSED"
        case .reset: return "RESET"
        case .upcoming: return ""
        case .split, .running: return SL.deltaText(s.delta)
        }
    }

    static func timeColor(_ s: SplitsLayout.Segment, current: Bool, _ palette: DS.Palette) -> Color {
        switch s.phase {
        case .paused: return palette.accent
        case .upcoming: return palette.faint
        case .split: return s.isGold ? palette.text : palette.text2
        case .running, .reset: return current ? palette.text : palette.text2
        }
    }

    static func clockColor(_ t: SplitsLayout.Timer?, _ palette: DS.Palette) -> Color {
        guard let t else { return palette.faint }
        if t.paused { return palette.accent }
        return t.finished ? palette.text2 : palette.text
    }

    static func clockCaption(_ t: SplitsLayout.Timer?, waiting: Int) -> String {
        guard let t else { return "NO RUN" }
        if t.paused { return waiting == 1 ? "PAUSED · 1 NEEDS YOU" : "PAUSED · \(waiting) NEED YOU" }
        return t.finished ? "RUN COMPLETE" : "RUNNING"
    }
}

// MARK: - Glyphs

/// The mark before a segment: a diamond for gold, a dot for live, a ring for needs you, a cross for reset.
struct SplitsMarker: View {
    @Environment(\.modePalette) private var palette
    let segment: SplitsLayout.Segment
    var size: CGFloat = 7

    var body: some View {
        Canvas { gc, sz in
            let r = CGRect(origin: .zero, size: sz).insetBy(dx: 0.5, dy: 0.5)
            let c = CGPoint(x: r.midX, y: r.midY)
            switch segment.phase {
            case .split where segment.isGold:
                var p = Path()
                p.move(to: CGPoint(x: c.x, y: r.minY)); p.addLine(to: CGPoint(x: r.maxX, y: c.y))
                p.addLine(to: CGPoint(x: c.x, y: r.maxY)); p.addLine(to: CGPoint(x: r.minX, y: c.y)); p.closeSubpath()
                gc.fill(p, with: .color(palette.text))
            case .split:
                gc.fill(Path(CGRect(x: r.minX + 1, y: c.y - 0.5, width: r.width - 2, height: 1)), with: .color(palette.faint))
            case .running:
                gc.fill(Path(ellipseIn: r.insetBy(dx: 1, dy: 1)), with: .color(palette.status(.working)))
            case .paused:
                gc.stroke(Path(ellipseIn: r), with: .color(palette.accent), lineWidth: 1)
                gc.fill(Path(ellipseIn: r.insetBy(dx: r.width * 0.3, dy: r.height * 0.3)), with: .color(palette.accent))
            case .reset:
                var p = Path()
                p.move(to: CGPoint(x: r.minX + 1, y: r.minY + 1)); p.addLine(to: CGPoint(x: r.maxX - 1, y: r.maxY - 1))
                p.move(to: CGPoint(x: r.maxX - 1, y: r.minY + 1)); p.addLine(to: CGPoint(x: r.minX + 1, y: r.maxY - 1))
                gc.stroke(p, with: .color(palette.status(.error)), lineWidth: 1)
            case .upcoming:
                gc.stroke(Path(ellipseIn: r.insetBy(dx: 1, dy: 1)), with: .color(palette.faint), lineWidth: 1)
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: - Root view

struct SplitsView: View {
    @Environment(\.modePalette) private var palette
    let ctx: ModeContext

    /// Wall-clock moment `ctx.now` was last refreshed, so the clocks tick between data updates.
    @State private var wallAnchor = Date()
    @Environment(\.hudStore) private var store

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { tl in
            let run = SplitsRun(ctx.droids, now: liveNow(tl.date))
            Group {
                if ctx.droids.isEmpty {
                    // Inside the HUD, an empty fleet before the first successful fetch is still loading.
                    SplitsEmpty(sizeClass: ctx.sizeClass, loading: store != nil && store?.lastUpdated == nil)
                } else {
                    switch ctx.sizeClass {
                    case .strip: SplitsStrip(run: run, ctx: ctx, clock: bigClock(run, size: clockSize))
                    case .large: large(run)
                    default: stacked(run)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.bg)
        .onChange(of: ctx.now) { _, _ in wallAnchor = Date() }
    }

    private func liveNow(_ wall: Date) -> Date {
        ctx.reduceMotion ? ctx.now : ctx.now.addingTimeInterval(max(0, wall.timeIntervalSince(wallAnchor)))
    }

    private var clockSize: CGFloat {
        switch ctx.sizeClass {
        case .strip: return ctx.size.height >= 84 ? 34 : 26
        case .compact: return 30
        case .column: return 32
        case .regular: return 44
        case .large: return 56
        }
    }

    private func bigClock(_ run: SplitsRun, size: CGFloat) -> SplitsBigClock {
        SplitsBigClock(timer: run.timer, now: ctx.now, wallAnchor: wallAnchor, size: size,
                       reduceMotion: ctx.reduceMotion)
    }

    // MARK: Column, compact, regular

    private func stacked(_ run: SplitsRun) -> some View {
        let compact = ctx.sizeClass == .compact
        let column = ctx.sizeClass == .column
        let rowH: CGFloat = column ? 32 : (compact ? 20 : 22)
        let footer: CGFloat = compact ? 58 : (column ? 92 : 104)
        let header: CGFloat = compact ? 26 : 34
        let avail = max(0, ctx.size.height - header - footer)
        return VStack(spacing: 0) {
            SplitsHeader(run: run, compact: compact || column)
                .frame(height: header)
            Rectangle().fill(palette.line).frame(height: DS.hairline)
            SplitsList(run: run, rowHeight: rowH, height: avail - DS.hairline * 2,
                       twoLine: column, showDelta: !compact, open: ctx.open)
                .frame(maxHeight: .infinity, alignment: .top)
            Rectangle().fill(palette.line).frame(height: DS.hairline)
            SplitsFooter(run: run, clock: bigClock(run, size: clockSize), compact: compact, narrow: column)
                .frame(height: footer)
        }
    }

    // MARK: Large

    private func large(_ run: SplitsRun) -> some View {
        let rowH: CGFloat = 24
        let listW = min(max(ctx.size.width * 0.56, 360), 560)
        let header: CGFloat = 38
        return HStack(spacing: 0) {
            VStack(spacing: 0) {
                SplitsHeader(run: run, compact: false).frame(height: header)
                Rectangle().fill(palette.line).frame(height: DS.hairline)
                SplitsList(run: run, rowHeight: rowH, height: ctx.size.height - header - DS.hairline,
                           twoLine: false, showDelta: true, open: ctx.open)
                    .frame(maxHeight: .infinity, alignment: .top)
            }
            .frame(width: listW)
            Rectangle().fill(palette.line).frame(width: DS.hairline)
            SplitsSidePanel(run: run, clock: bigClock(run, size: clockSize), open: ctx.open)
        }
    }
}

// MARK: - Big clock

struct SplitsBigClock: View {
    @Environment(\.modePalette) private var palette
    let timer: SplitsLayout.Timer?
    let now: Date
    let wallAnchor: Date
    let size: CGFloat
    let reduceMotion: Bool

    var body: some View {
        let ticking = !(timer?.paused ?? true) && !(timer?.finished ?? true) && !reduceMotion
        TimelineView(.animation(minimumInterval: 0.1, paused: !ticking)) { tl in
            let extra = ticking ? max(0, tl.date.timeIntervalSince(wallAnchor)) : 0
            let secs = (timer?.seconds ?? 0) + extra
            Text(SL.clock(secs, tenths: true))
                .font(palette.mono(size, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(SplitsStyle.clockColor(timer, palette))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
        }
    }
}

// MARK: - Header

struct SplitsHeader: View {
    @Environment(\.modePalette) private var palette
    let run: SplitsRun
    let compact: Bool

    var body: some View {
        HStack(spacing: DS.space(2)) {
            Image(systemName: "stopwatch").font(.system(size: 10)).foregroundStyle(palette.text2)
            Text("SPLITS").dsLabel(palette.text2, size: 10, in: palette).lineLimit(1).layoutPriority(1)
            if run.tally.waiting > 0 {
                Text(compact ? "\(run.tally.waiting) WAIT" : "\(run.tally.waiting) NEED YOU")
                    .dsLabel(palette.accent, size: 9, in: palette).lineLimit(1).fixedSize()
            }
            Spacer(minLength: 4)
            if !compact {
                Text("PB").dsLabel(palette.faint, size: 9, in: palette)
                Text(SL.segmentTime(run.pb)).font(palette.mono(11)).monospacedDigit().foregroundStyle(palette.text).lineLimit(1)
            }
            Text("\(run.tally.splits)/\(run.tally.total)")
                .font(palette.mono(11)).monospacedDigit().foregroundStyle(palette.text2).lineLimit(1).fixedSize()
        }
        .padding(.horizontal, DS.space(3))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.surface)
    }
}

// MARK: - Segment list

struct SplitsList: View {
    @Environment(\.modePalette) private var palette
    let run: SplitsRun
    let rowHeight: CGFloat
    let height: CGFloat
    let twoLine: Bool
    let showDelta: Bool
    let open: (String) -> Void

    var body: some View {
        let count = run.segments.count
        let fit = max(0, Int((height / rowHeight).rounded(.down)))
        let capacity = count > fit ? max(0, fit - 1) : fit
        let range = SL.window(count: count, current: run.current, capacity: capacity, before: max(1, capacity / 3))
        VStack(spacing: 0) {
            ForEach(Array(range), id: \.self) { i in
                SplitsRow(segment: run.segments[i], isCurrent: i == run.current, height: rowHeight,
                          twoLine: twoLine, showDelta: showDelta, open: open)
            }
            if range.count < count {
                let above = range.lowerBound, below = count - range.upperBound
                HStack(spacing: DS.space(2)) {
                    if above > 0 { Text("▲ \(above)").dsLabel(palette.faint, size: 9, in: palette) }
                    if below > 0 { Text("▼ \(below)").dsLabel(palette.faint, size: 9, in: palette) }
                    Spacer(minLength: 0)
                    Text("\(count) SEGMENTS").dsLabel(palette.faint, size: 9, in: palette)
                }
                .lineLimit(1)
                .padding(.horizontal, DS.space(3))
                .frame(height: rowHeight)
            }
        }
    }
}

struct SplitsRow: View {
    @Environment(\.modePalette) private var palette
    let segment: SplitsLayout.Segment
    let isCurrent: Bool
    let height: CGFloat
    let twoLine: Bool
    let showDelta: Bool
    let open: (String) -> Void

    var body: some View {
        let s = segment
        let titleColor: Color = s.phase == .paused ? palette.accent : (s.phase == .upcoming ? palette.faint : (isCurrent ? palette.text : palette.text2))
        Group {
            if twoLine {
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: DS.space(2)) {
                        SplitsMarker(segment: s)
                        Text(s.entry.title).font(palette.sans(11)).foregroundStyle(titleColor).lineLimit(1).truncationMode(.tail)
                    }
                    HStack(spacing: DS.space(2)) {
                        Text(SplitsStyle.deltaText(s)).font(palette.mono(10)).monospacedDigit()
                            .foregroundStyle(SplitsStyle.deltaColor(s, palette)).lineLimit(1)
                        Spacer(minLength: 0)
                        Text(SL.segmentTime(s.time)).font(palette.mono(10)).monospacedDigit()
                            .foregroundStyle(SplitsStyle.timeColor(s, current: isCurrent, palette)).lineLimit(1)
                    }
                    .padding(.leading, 7 + DS.space(2))
                }
            } else {
                HStack(spacing: DS.space(2)) {
                    SplitsMarker(segment: s)
                    Text(s.entry.title).font(palette.sans(12)).foregroundStyle(titleColor).lineLimit(1).truncationMode(.tail)
                    Spacer(minLength: DS.space(1))
                    if showDelta {
                        Text(SplitsStyle.deltaText(s)).font(palette.mono(11)).monospacedDigit()
                            .foregroundStyle(SplitsStyle.deltaColor(s, palette)).lineLimit(1).fixedSize()
                            .frame(minWidth: 56, alignment: .trailing)
                    }
                    Text(SL.segmentTime(s.time)).font(palette.mono(11)).monospacedDigit()
                        .foregroundStyle(SplitsStyle.timeColor(s, current: isCurrent, palette)).lineLimit(1).fixedSize()
                        .frame(minWidth: 52, alignment: .trailing)
                }
            }
        }
        .padding(.horizontal, DS.space(3))
        .frame(height: height)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(isCurrent ? palette.hover : Color.clear)
        .overlay(alignment: .leading) {
            if isCurrent { Rectangle().fill(s.phase == .paused ? palette.accent : palette.lineStrong).frame(width: 2) }
        }
        .overlay(alignment: .bottom) { Rectangle().fill(palette.line.opacity(0.5)).frame(height: DS.hairline) }
        .contentShape(Rectangle())
        .onTapGesture { open(s.entry.id) }
        .help("\(s.entry.title) · \(ModeStatus(rawValue: s.entry.status.rawValue)?.label ?? s.entry.status.rawValue)")
    }
}

// MARK: - Footer

struct SplitsFooter: View {
    @Environment(\.modePalette) private var palette
    let run: SplitsRun
    let clock: SplitsBigClock
    let compact: Bool
    let narrow: Bool

    var body: some View {
        VStack(alignment: .trailing, spacing: compact ? 0 : DS.space(1)) {
            if !compact {
                HStack(spacing: DS.space(2)) {
                    stat("PREV", SplitsStyle.deltaColor(run.lastSplit, palette), run.lastSplit.map { SL.deltaText($0.delta) } ?? "—")
                    Spacer(minLength: 0)
                    stat("GOLD", palette.text, "\(run.tally.golds)")
                    if !narrow {
                        Spacer(minLength: 0)
                        stat("SAVE", palette.text2, SL.timeSave(run.segments) > 0 ? SL.deltaText(-SL.timeSave(run.segments)) : "—")
                    }
                }
            }
            Spacer(minLength: 0)
            Text(SplitsStyle.clockCaption(run.timer, waiting: run.tally.waiting))
                .dsLabel(run.timer?.paused == true ? palette.accent : palette.faint, size: 9, in: palette).lineLimit(1)
            clock.frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(.horizontal, DS.space(3))
        .padding(.vertical, DS.space(2))
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(palette.surface)
    }

    private func stat(_ label: String, _ color: Color, _ value: String) -> some View {
        HStack(spacing: DS.space(1)) {
            Text(label).dsLabel(palette.faint, size: 9, in: palette)
            Text(value).font(palette.mono(11)).monospacedDigit().foregroundStyle(color)
        }
        .lineLimit(1)
        .fixedSize()
    }
}

private extension SplitsStyle {
    static func deltaColor(_ s: SplitsLayout.Segment?, _ palette: DS.Palette) -> Color { s.map { deltaColor($0, palette) } ?? palette.faint }
}

// MARK: - Large side panel

struct SplitsSidePanel: View {
    @Environment(\.modePalette) private var palette
    let run: SplitsRun
    let clock: SplitsBigClock
    let open: (String) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: DS.space(3)) {
            Text("RUN GRAPH").dsLabel(palette.faint, size: 9, in: palette)
            SplitsGraph(segments: run.segments)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay { Rectangle().strokeBorder(palette.line, lineWidth: DS.hairline) }
                .overlay {
                    if run.tally.splits == 0 {
                        Text("NO SPLITS YET").dsLabel(palette.faint, size: 9, in: palette).padding(.horizontal, DS.space(1)).background(palette.surface)
                    }
                }
            if let i = run.current {
                currentCard(run.segments[i])
            }
            stats
            Rectangle().fill(palette.line).frame(height: DS.hairline)
            VStack(alignment: .trailing, spacing: DS.space(1)) {
                Text(SplitsStyle.clockCaption(run.timer, waiting: run.tally.waiting))
                    .dsLabel(run.timer?.paused == true ? palette.accent : palette.faint, size: 10, in: palette).lineLimit(1)
                clock
            }
            .frame(maxWidth: .infinity, alignment: .trailing)
        }
        .padding(DS.space(4))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(palette.surface)
    }

    private func currentCard(_ s: SplitsLayout.Segment) -> some View {
        VStack(alignment: .leading, spacing: DS.space(1)) {
            Text(s.phase == .split ? "LAST SPLIT" : "CURRENT SEGMENT")
                .dsLabel(s.phase == .paused ? palette.accent : palette.faint, size: 9, in: palette)
            Text(s.entry.title).font(palette.sans(14, weight: .medium)).foregroundStyle(palette.text).lineLimit(1).truncationMode(.tail)
            HStack(spacing: DS.space(3)) {
                Text(SL.segmentTime(s.time)).font(palette.mono(12)).monospacedDigit().foregroundStyle(SplitsStyle.timeColor(s, current: true, palette))
                Text(SplitsStyle.deltaText(s)).font(palette.mono(12)).monospacedDigit().foregroundStyle(SplitsStyle.deltaColor(s, palette))
                Spacer(minLength: 0)
                if let m = run.droids[s.entry.id]?.machine {
                    Text(m).dsLabel(palette.faint, size: 9, in: palette).lineLimit(1)
                }
            }
            .lineLimit(1)
        }
        .contentShape(Rectangle())
        .onTapGesture { open(s.entry.id) }
        .help(s.entry.title)
    }

    private var stats: some View {
        let save = SL.timeSave(run.segments)
        return HStack(spacing: DS.space(4)) {
            kv("PB", SL.segmentTime(run.pb), palette.text)
            kv("GOLDS", "\(run.tally.golds)", palette.text)
            kv("SAVE", save > 0 ? SL.deltaText(-save) : "—", palette.text2)
            kv("LIVE", "\(run.tally.live)", palette.text2)
            kv("SPLITS", "\(run.tally.splits)/\(run.tally.total)", palette.text2)
        }
    }

    private func kv(_ k: String, _ v: String, _ c: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(k).dsLabel(palette.faint, size: 9, in: palette)
            Text(v).font(palette.mono(12)).monospacedDigit().foregroundStyle(c)
        }
        .lineLimit(1)
        .fixedSize()
    }
}

/// Delta of every finished segment against the personal best, as bars around a zero line:
/// below the line is ahead (green), above is behind; gold segments are outlined.
struct SplitsGraph: View {
    @Environment(\.modePalette) private var palette
    let segments: [SplitsLayout.Segment]

    var body: some View {
        Canvas { gc, size in
            let splits = segments.filter { $0.phase == .split && $0.delta != nil }
            let mid = size.height / 2
            gc.fill(Path(CGRect(x: 0, y: mid - 0.5, width: size.width, height: 1)), with: .color(palette.line))
            guard !splits.isEmpty else { return }
            let maxAbs = max(splits.map { abs($0.delta!) }.max() ?? 1, 1)
            let pad: CGFloat = 8
            let slot = (size.width - pad * 2) / CGFloat(splits.count)
            let barW = max(1, min(14, slot * 0.6))
            for (i, s) in splits.enumerated() {
                let h = CGFloat(abs(s.delta!) / maxAbs) * (mid - pad)
                let x = pad + slot * (CGFloat(i) + 0.5) - barW / 2
                let ahead = s.delta! < 0
                let r = ahead ? CGRect(x: x, y: mid, width: barW, height: max(1, h))
                              : CGRect(x: x, y: mid - max(1, h), width: barW, height: max(1, h))
                if s.isGold {
                    gc.fill(Path(r), with: .color(palette.status(.working)))
                    gc.stroke(Path(r.insetBy(dx: -1.5, dy: -1.5)), with: .color(palette.text), lineWidth: 1)
                } else {
                    gc.fill(Path(r), with: .color(ahead ? palette.status(.working).opacity(0.6) : palette.faint))
                }
            }
        }
        .accessibilityLabel("Run graph")
    }
}

// MARK: - Strip

struct SplitsStrip: View {
    @Environment(\.modePalette) private var palette
    let run: SplitsRun
    let ctx: ModeContext
    let clock: SplitsBigClock

    var body: some View {
        let h = ctx.size.height
        let leadW: CGFloat = 132
        let clockW: CGFloat = h >= 84 ? 200 : 170
        let minSlotW: CGFloat = 156
        let avail = max(0, ctx.size.width - leadW - clockW - DS.hairline * 2)
        let fit = max(0, Int((avail / minSlotW).rounded(.down)))
        let shown = min(fit, run.segments.count)
        // Up to four segments share the width; fewer stay at a readable maximum.
        let slotW = shown > 0 ? min(avail / CGFloat(max(shown, min(fit, 4))), 260) - DS.hairline : minSlotW
        let range = SL.window(count: run.segments.count, current: run.current, capacity: fit, before: max(0, fit / 3))
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: DS.space(1)) {
                    Image(systemName: "stopwatch").font(.system(size: 9)).foregroundStyle(palette.text2)
                    Text("SPLITS").dsLabel(palette.text2, size: 9, in: palette)
                }
                HStack(spacing: DS.space(2)) {
                    Text("\(run.tally.splits)/\(run.tally.total)").font(palette.mono(11)).monospacedDigit().foregroundStyle(palette.text)
                    Text("PB \(SL.segmentTime(run.pb))").dsLabel(palette.faint, size: 9, in: palette)
                }
                .lineLimit(1)
                .fixedSize()
            }
            .padding(.horizontal, DS.space(3))
            .frame(width: leadW, alignment: .leading)
            .frame(maxHeight: .infinity)
            .background(palette.surface)
            Rectangle().fill(palette.line).frame(width: DS.hairline)
            HStack(spacing: 0) {
                ForEach(Array(range), id: \.self) { i in
                    slot(run.segments[i], current: i == run.current).frame(width: slotW)
                    Rectangle().fill(palette.line.opacity(0.5)).frame(width: DS.hairline)
                }
                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            Rectangle().fill(palette.line).frame(width: DS.hairline)
            VStack(alignment: .trailing, spacing: 0) {
                if h >= 60 {
                    Text(SplitsStyle.clockCaption(run.timer, waiting: run.tally.waiting))
                        .dsLabel(run.timer?.paused == true ? palette.accent : palette.faint, size: 8, in: palette).lineLimit(1)
                }
                clock
            }
            .padding(.horizontal, DS.space(3))
            .frame(width: clockW, alignment: .trailing)
            .frame(maxHeight: .infinity)
            .background(palette.surface)
        }
    }

    private func slot(_ s: SplitsLayout.Segment, current: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: DS.space(1)) {
                SplitsMarker(segment: s, size: 6)
                Text(s.entry.title).font(palette.sans(11))
                    .foregroundStyle(s.phase == .paused ? palette.accent : (current ? palette.text : palette.text2))
                    .lineLimit(1).truncationMode(.tail)
            }
            HStack(spacing: DS.space(2)) {
                Text(SplitsStyle.deltaText(s)).font(palette.mono(10)).monospacedDigit().foregroundStyle(SplitsStyle.deltaColor(s, palette))
                Spacer(minLength: 0)
                Text(SL.segmentTime(s.time)).font(palette.mono(10)).monospacedDigit()
                    .foregroundStyle(SplitsStyle.timeColor(s, current: current, palette))
            }
            .lineLimit(1)
        }
        .padding(.horizontal, DS.space(2))
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(current ? palette.hover : Color.clear)
        .overlay(alignment: .top) {
            if current { Rectangle().fill(s.phase == .paused ? palette.accent : palette.lineStrong).frame(height: 2) }
        }
        .contentShape(Rectangle())
        .onTapGesture { ctx.open(s.entry.id) }
        .help("\(s.entry.title) · \(ModeStatus(rawValue: s.entry.status.rawValue)?.label ?? "")")
    }
}

// MARK: - Empty

struct SplitsEmpty: View {
    @Environment(\.modePalette) private var palette
    let sizeClass: HUDSizeClass
    var loading = false

    var body: some View {
        if loading {
            Text("LOADING…").dsLabel(palette.faint, size: 10, in: palette).lineLimit(1)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            idle
        }
    }

    private var idle: some View {
        let strip = sizeClass == .strip
        let layout = strip ? AnyLayout(HStackLayout(spacing: DS.space(4))) : AnyLayout(VStackLayout(spacing: DS.space(2)))
        return layout {
            Text(SL.clock(0)).font(palette.mono(strip ? 24 : 40, weight: .medium)).monospacedDigit().foregroundStyle(palette.faint)
            Text("NO RUN IN PROGRESS").dsLabel(palette.faint, size: 10, in: palette).lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - Previews

private func splitsPreview(_ size: HUDSizeClass, count: Int = 12) -> some View {
    let ctx = ModeContext.demo(size, droids: ModeDroid.demo(count: count))
    return SplitsView(ctx: ctx).frame(width: ctx.size.width, height: ctx.size.height)
}

#Preview("Strip") { splitsPreview(.strip) }
#Preview("Column") { splitsPreview(.column, count: 60) }
#Preview("Compact") { splitsPreview(.compact) }
#Preview("Regular") { splitsPreview(.regular) }
#Preview("Large") { splitsPreview(.large, count: 60) }
#Preview("Empty") { splitsPreview(.regular, count: 0) }
#Preview("Loading") { SplitsEmpty(sizeClass: .regular, loading: true).frame(width: 420, height: 520).background(DS.Palette.dark.bg) }
