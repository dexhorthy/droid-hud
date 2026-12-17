import DroidHUDCore
import SwiftUI

/// Subway. Meaning lives in `SubwayLayout`; here:
/// - Position: across, how far a droid has got (WORKING, then REVIEW, then DONE); down, lines by urgency, with
///   each line's service alerts (waiting on you, failed) named under its track, and quiet lines folded at the end.
/// - Size: one type scale. 13pt line names, 12pt droid titles, 9-10pt mono for station names and counts.
///   Every train is the same small car.
/// - Colour: green working, orange waiting on you (the only orange), red failed, grey REVIEW, faint DONE.
/// - Motion: none on a timer; trains slide when a droid changes stage. Hovering a train shows its title.
enum SubwayMode {
    static let descriptor = ModeDescriptor(
        id: "subway", name: "Subway",
        blurb: "One line per workstream; droids ride from WORKING to REVIEW to DONE.",
        symbol: "tram", category: .game,
        sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(SubwayView(ctx: $0)) })
}

typealias SWLayout = SubwayLayout

struct SubwayView: View {
    let ctx: ModeContext
    @State private var hovered: String?

    private var pal: DS.Palette { ctx.palette }
    /// Car size, car spacing, track row height and line-name size; large windows get bigger trains.
    struct Metrics { let car: CGSize, pitch: CGFloat, trackRow: CGFloat, nameSize: CGFloat, lineGap: CGFloat }
    static func metrics(_ ctx: ModeContext) -> Metrics {
        ctx.sizeClass == .large
            ? Metrics(car: CGSize(width: 12, height: 7), pitch: 16, trackRow: 22, nameSize: 15, lineGap: DS.space(5))
            : Metrics(car: CGSize(width: 8, height: 5), pitch: 11, trackRow: 16, nameSize: 13, lineGap: DS.space(3))
    }

    var body: some View {
        Group {
            if ctx.droids.isEmpty {
                Text("No droids on the lines").dsLabel(pal.faint, in: pal).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if ctx.sizeClass == .strip {
                strip
            } else {
                board
            }
        }
        .frame(width: ctx.size.width, height: ctx.size.height)
        .background(pal.bg)
        .animation(ctx.reduceMotion ? nil : DS.Motion.slow, value: signature)
    }

    private var signature: String { ctx.droids.map { "\($0.id)=\($0.status.rawValue)" }.sorted().joined(separator: ",") }

    /// Wide windows put each line's name beside its track rather than above it.
    private var nameColumn: CGFloat { ctx.size.width >= 560 ? min(220, ctx.size.width * 0.28) : 0 }

    // MARK: Board

    private var board: some View {
        let lines = SWLayout.lines(ctx.droids)
        let busy = lines.filter { !$0.isQuiet }
        let quiet = lines.filter(\.isQuiet)
        let pad = ctx.sizeClass == .large ? DS.space(4) : DS.space(3)
        return VStack(alignment: .leading, spacing: 0) {
            if !busy.isEmpty {
                stationNames(indent: nameColumn).padding(.bottom, DS.space(1))
            }
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: Self.metrics(ctx).lineGap) {
                    ForEach(busy, id: \.id) { line in
                        SubwayLineView(line: line, ctx: ctx, nameColumn: nameColumn, hovered: $hovered)
                    }
                    if !quiet.isEmpty {
                        VStack(alignment: .leading, spacing: 0) {
                            ForEach(quiet, id: \.id) { quietRow($0) }
                        }
                        .padding(.top, busy.isEmpty ? 0 : DS.space(1))
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(pad)
    }

    /// Station names, once, over the tracks.
    private func stationNames(indent: CGFloat) -> some View {
        HStack(spacing: 0) {
            if indent > 0 { Spacer().frame(width: indent) }
            GeometryReader { geo in
                let st = SWLayout.stations(width: Double(geo.size.width))
                ZStack(alignment: .topLeading) {
                    ForEach(SWLayout.Stage.allCases, id: \.self) { s in
                        let x = CGFloat(st[s]!)
                        let label = Text(s.label).font(pal.mono(9)).tracking(0.9).foregroundStyle(pal.faint).fixedSize()
                        switch s {
                        case .working: label.frame(width: geo.size.width, alignment: .leading)
                        case .done: label.frame(width: geo.size.width, alignment: .trailing)
                        case .review: label.frame(width: geo.size.width, alignment: .leading).offset(x: x - 2)
                        }
                    }
                }
            }
            .frame(height: 12)
        }
    }

    private func quietRow(_ line: SWLayout.Line) -> some View {
        HStack(spacing: DS.space(2)) {
            Text(line.name).font(pal.sans(Self.metrics(ctx).nameSize - 1)).foregroundStyle(pal.text2).lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 0)
            Text([SWLayout.Stage.review, .done].compactMap { s in
                let n = line.count(s)
                return n > 0 ? "\(n) \(s.label)" : nil
            }.joined(separator: " ")).font(pal.mono(10)).foregroundStyle(pal.faint).fixedSize()
        }
        .frame(height: Self.metrics(ctx).nameSize + 7)
        .help(line.droids.map { ctx.title($0) }.joined(separator: "\n"))
    }

    // MARK: Strip: every train on one track, and the first alert

    private var strip: some View {
        let alert = SWLayout.Line(workstream: nil, droids: ctx.droids).alerts.first
        return HStack(spacing: DS.space(4)) {
            if let alert {
                SubwayAlertRow(droid: alert, ctx: ctx, line: alert.workstream).frame(maxWidth: 280, alignment: .leading)
            }
            VStack(spacing: 2) {
                stationNames(indent: 0)
                SubwayTrack(droids: SWLayout.lines(ctx.droids).flatMap(\.droids), ctx: ctx, hovered: $hovered)
                    .frame(height: Self.metrics(ctx).trackRow)
            }
        }
        .padding(.horizontal, DS.space(3))
    }
}

/// One busy line: its name, its track and its service alerts.
struct SubwayLineView: View {
    let line: SWLayout.Line
    let ctx: ModeContext
    let nameColumn: CGFloat
    @Binding var hovered: String?

    private var pal: DS.Palette { ctx.palette }
    private static let maxAlerts = 2

    var body: some View {
        let alerts = line.alerts
        VStack(alignment: .leading, spacing: 2) {
            if nameColumn > 0 {
                HStack(spacing: 0) {
                    name.frame(width: nameColumn, alignment: .leading)
                    track
                }
            } else {
                name
                track
            }
            ForEach(alerts.prefix(Self.maxAlerts), id: \.id) { d in
                SubwayAlertRow(droid: d, ctx: ctx, line: nil).padding(.leading, nameColumn)
            }
            if alerts.count > Self.maxAlerts {
                Text("+\(alerts.count - Self.maxAlerts) more").font(pal.mono(10)).foregroundStyle(pal.faint)
                    .padding(.leading, nameColumn)
                    .help(alerts.dropFirst(Self.maxAlerts).map { ctx.title($0) }.joined(separator: "\n"))
            }
        }
    }

    private var name: some View {
        Text(line.name).font(pal.sans(SubwayView.metrics(ctx).nameSize, weight: .medium)).foregroundStyle(line.workstream == nil ? pal.text2 : pal.text)
            .lineLimit(1).truncationMode(.middle)
            .frame(height: SubwayView.metrics(ctx).nameSize + 5)
            .padding(.trailing, nameColumn > 0 ? DS.space(3) : 0)
    }

    private var track: some View {
        SubwayTrack(droids: line.droids, ctx: ctx, hovered: $hovered).frame(height: SubwayView.metrics(ctx).trackRow)
    }
}

/// A waiting or failed droid, named.
struct SubwayAlertRow: View {
    let droid: ModeDroid
    let ctx: ModeContext
    /// Shown after the title when set.
    let line: String?

    var body: some View {
        let pal = ctx.palette
        let waiting = droid.status == .waiting
        let c = waiting ? pal.accent : pal.status(.error)
        Button { ctx.open(droid.id) } label: {
            HStack(spacing: DS.space(2)) {
                RoundedRectangle(cornerRadius: 1).fill(c).frame(width: 8, height: 5)
                Text(waiting ? "HOLD" : "FAULT").font(pal.mono(10)).foregroundStyle(c).fixedSize()
                DroidTitle(droid, ctx: ctx, size: 12, weight: .regular)
                if let line {
                    Text("· " + line).font(pal.sans(12)).foregroundStyle(pal.faint).lineLimit(1).layoutPriority(-1)
                }
                Spacer(minLength: 0)
            }
            .frame(height: 18)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("\(droid.title) · \(waiting ? "needs you" : "failed")")
    }
}

/// A line's track: station ticks, a car per droid and "+N" where they don't fit. Hovering a car shows its title.
struct SubwayTrack: View {
    let droids: [ModeDroid]
    let ctx: ModeContext
    @Binding var hovered: String?

    var body: some View {
        let pal = ctx.palette
        let m = SubwayView.metrics(ctx)
        GeometryReader { geo in
            let w = geo.size.width, mid = geo.size.height / 2
            let t = SWLayout.track(droids, width: Double(w), pitch: Double(m.pitch))
            let byId = Dictionary(droids.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            ZStack(alignment: .topLeading) {
                Rectangle().fill(pal.line).frame(width: w, height: 2).position(x: w / 2, y: mid)
                ForEach(SWLayout.Stage.allCases, id: \.self) { s in
                    let x = CGFloat(t.stations[s]!)
                    Rectangle().fill(pal.text2).frame(width: 2, height: m.trackRow * 0.62)
                        .position(x: min(max(x, 1), w - 1), y: mid)
                }
                ForEach(t.trains, id: \.id) { tr in
                    if let d = byId[tr.id] {
                        RoundedRectangle(cornerRadius: 1).fill(colour(d, pal))
                            .frame(width: m.car.width, height: m.car.height)
                            .overlay {
                                if hovered == d.id {
                                    RoundedRectangle(cornerRadius: 2).strokeBorder(pal.text, lineWidth: DS.Stroke.line).padding(-2.5)
                                }
                            }
                            .frame(width: m.pitch, height: geo.size.height)
                            .contentShape(Rectangle())
                            .onHover { hovered = $0 ? d.id : (hovered == d.id ? nil : hovered) }
                            .onTapGesture { ctx.open(d.id) }
                            .position(x: CGFloat(tr.x), y: mid)
                    }
                }
                ForEach(Array(t.overflow.enumerated()), id: \.offset) { _, o in
                    Text("+\(o.count)").font(pal.mono(9)).monospacedDigit().foregroundStyle(pal.text2)
                        .padding(.horizontal, 2).background(pal.bg).fixedSize()
                        .position(x: CGFloat(o.x), y: mid)
                        .help(overflowTitles(o, t, byId))
                }
                if let h = hovered, let tr = t.trains.first(where: { $0.id == h }), let d = byId[h] {
                    pill(d, x: CGFloat(tr.x), width: w, pal: pal)
                }
            }
        }
    }

    private func colour(_ d: ModeDroid, _ pal: DS.Palette) -> Color {
        switch d.status {
        case .working: return pal.status(.working)
        case .waiting: return pal.accent
        case .error: return pal.status(.error)
        case .idle: return pal.text2
        case .done: return pal.faint
        }
    }

    /// The hovered droid's title in a pill over the track, kept inside the line.
    private func pill(_ d: ModeDroid, x: CGFloat, width: CGFloat, pal: DS.Palette) -> some View {
        let leftHalf = x < width / 2
        return Text(ctx.title(d)).font(pal.sans(12)).foregroundStyle(pal.text).lineLimit(1).truncationMode(.tail)
            .padding(.horizontal, 6).padding(.vertical, 1)
            .background(RoundedRectangle(cornerRadius: DS.Radius.sm).fill(pal.surface))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.sm).strokeBorder(pal.line, lineWidth: DS.Stroke.line))
            .frame(maxWidth: width * 0.9)
            .fixedSize(horizontal: false, vertical: true)
            .frame(width: width, alignment: leftHalf ? .leading : .trailing)
            .offset(x: leftHalf ? max(0, x - 6) : min(0, x + 6 - width), y: -2)
            .allowsHitTesting(false)
    }

    private func overflowTitles(_ o: SWLayout.Overflow, _ t: SWLayout.Track, _ byId: [String: ModeDroid]) -> String {
        let shown = Set(t.trains.map(\.id))
        return droids.filter { !shown.contains($0.id) && SWLayout.Place($0.status) == o.place }
            .map { ctx.title($0) }.joined(separator: "\n")
    }
}

private func subwayPreview(_ size: HUDSizeClass, count: Int = 12) -> some View {
    let ctx = ModeContext.demo(size, droids: ModeDroid.demo(count: count))
    return SubwayView(ctx: ctx).frame(width: ctx.size.width, height: ctx.size.height)
}

#Preview("Strip") { subwayPreview(.strip) }
#Preview("Column") { subwayPreview(.column) }
#Preview("Compact") { subwayPreview(.compact) }
#Preview("Regular") { subwayPreview(.regular) }
#Preview("Large · 60") { subwayPreview(.large, count: 60) }
#Preview("One") { subwayPreview(.regular, count: 1) }
