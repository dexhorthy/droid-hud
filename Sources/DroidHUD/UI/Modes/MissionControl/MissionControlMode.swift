import DroidHUDCore
import SwiftUI

/// Mission Control. Layout and meaning live in `MissionControlLayout`; here:
/// - Position: needs-you droids first (the attention slot, only when something holds), then stations top
///   to bottom by call, then the flight loop, newest first.
/// - Size: one type scale. 13pt station names, 12pt droid titles, 10pt mono for calls and times.
/// - Colour: the call colour on the call word, the droid's dot and a folded station's counts; orange only for HOLD.
/// - Motion: none on a timer; a new loop line fades in when a status change arrives.
enum MissionControlMode {
    static let descriptor = ModeDescriptor(
        id: "mission-control", name: "Mission Control",
        blurb: "Workstreams are stations polled GO / NO-GO; needs you is a HOLD; the loop logs every change.",
        symbol: "antenna.radiowaves.left.and.right", category: .game, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(MissionControlView(ctx: $0)) })
}

typealias MCLayout = MissionControlLayout

struct MissionControlView: View {
    let ctx: ModeContext
    @State private var loop: MCLayout.Loop?
    @State private var hovered: String?

    private var pal: DS.Palette { ctx.palette }
    private static let stationHeader: CGFloat = 26, row: CGFloat = 19, stationGap: CGFloat = 10, loopRow: CGFloat = 18, idleRow: CGFloat = 20, loopHeader: CGFloat = 34

    var body: some View {
        let stations = MCLayout.stations(ctx.droids)
        let titles = MCLayout.titles(stations)
        let events = (loop ?? MCLayout.Loop(seed: ctx.droids)).events
        Group {
            if ctx.droids.isEmpty {
                Text("No droids on the loop").dsLabel(pal.faint, in: pal).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if ctx.sizeClass == .strip {
                strip(stations, titles: titles, events: events)
            } else {
                board(stations, titles: titles, events: events)
            }
        }
        .frame(width: ctx.size.width, height: ctx.size.height)
        .background(pal.bg)
        .onAppear { if loop == nil { loop = MCLayout.Loop(seed: ctx.droids) } }
        .onChange(of: signature) { _, _ in
            var next = loop ?? MCLayout.Loop(seed: ctx.droids)
            next.observe(ctx.droids, now: ctx.now)
            if ctx.reduceMotion { loop = next } else { withAnimation(DS.Motion.base) { loop = next } }
        }
    }

    /// Changes whenever any droid's status changes, joins or leaves.
    private var signature: String { ctx.droids.map { "\($0.id)=\($0.status.rawValue)" }.sorted().joined(separator: ",") }

    // MARK: Board (column, compact, regular, large)

    private func board(_ stations: [MCLayout.Station], titles: [String: String], events: [MCLayout.LoopEvent]) -> some View {
        let pad = ctx.sizeClass == .large ? DS.space(4) : DS.space(3)
        let holds = stations.flatMap(\.droids).filter { $0.status == .waiting }
        let shownHolds = Array(holds.prefix(ctx.sizeClass == .large ? 3 : 2))
        let attention = shownHolds.isEmpty ? 0 : CGFloat(shownHolds.count) * 22 + (holds.count > shownHolds.count ? 18 : 0) + DS.space(3)
        let inner = ctx.size.height - 2 * pad - attention
        let cols = ctx.size.width >= 600 ? 2 : 1
        // Droids already in the attention slot aren't listed again under their station.
        let listed = Set(shownHolds.map(\.id))
        let active = stations.filter { $0.poll != .standby }.map { $0.listing(without: listed) }
        let idle = stations.filter { $0.poll == .standby }
        let idleHeight = idle.isEmpty ? 0 : CGFloat((idle.count + cols - 1) / cols) * Self.idleRow + Self.stationGap
        // Stations get their rows with room kept for a short loop; the loop then takes whatever is left.
        let minLoop = min(events.count, 3)
        let reserved = minLoop > 0 ? Self.loopHeader + CGFloat(minLoop) * Self.loopRow : 0
        let rows = MCLayout.rows(active, columns: cols, height: Double(inner - reserved - idleHeight),
                                 header: Double(Self.stationHeader), row: Double(Self.row), gap: Double(Self.stationGap))
        let used = CGFloat(MCLayout.stationsHeight(active, rows: rows, columns: cols, header: Double(Self.stationHeader),
                                                   row: Double(Self.row), gap: Double(Self.stationGap))) + idleHeight
        // Listed NO-GO droids may eat into the loop's reserve rather than be cut off.
        let stationsHeight = max(0, min(used, inner))
        return VStack(alignment: .leading, spacing: 0) {
            if !shownHolds.isEmpty {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(shownHolds, id: \.id) { d in
                        HStack(spacing: DS.space(2)) {
                            MCPollWord(poll: .hold, pal: pal)
                            Text(titles[d.id] ?? d.title).font(pal.sans(13, weight: .medium)).foregroundStyle(pal.text)
                                .lineLimit(1).truncationMode(.middle)
                            Spacer(minLength: DS.space(2))
                            if ctx.size.width >= 380 {
                                Text(d.workstream ?? MCLayout.unassigned).font(pal.sans(12)).foregroundStyle(pal.faint)
                                    .lineLimit(1).truncationMode(.tail).layoutPriority(-1)
                            }
                        }
                        .frame(height: 18)
                        .contentShape(Rectangle())
                        .onTapGesture { ctx.open(d.id) }
                        .help("\(d.title) · needs you")
                    }
                    if holds.count > shownHolds.count {
                        Text("+\(holds.count - shownHolds.count) more holding").font(pal.mono(10)).foregroundStyle(pal.accent)
                    }
                }
                .padding(.bottom, DS.space(3))
            }
            ScrollView(.vertical, showsIndicators: false) {
                VStack(alignment: .leading, spacing: Self.stationGap) {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: DS.space(4), alignment: .top), count: cols),
                              alignment: .leading, spacing: Self.stationGap) {
                        ForEach(Array(zip(active, rows)), id: \.0.id) { st, n in
                            MCStation(station: st, titles: titles, rows: n, ctx: ctx, hovered: $hovered)
                        }
                    }
                    // Stations with nothing going on fold to one quiet line each.
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: DS.space(4)), count: cols),
                              alignment: .leading, spacing: 0) {
                        ForEach(idle, id: \.id) { st in
                            HStack(spacing: DS.space(2)) {
                                Text(st.name).font(pal.sans(12)).foregroundStyle(pal.text2).lineLimit(1).truncationMode(.middle)
                                Spacer(minLength: 0)
                                Text("\(st.droids.count) \(MCLayout.Poll.standby.word)").font(pal.mono(10)).foregroundStyle(pal.faint).fixedSize()
                            }
                            .frame(height: Self.idleRow)
                            .help("\(st.name) · \(st.droids.count) idle")
                        }
                    }
                }
            }
            .frame(height: stationsHeight, alignment: .top)
            // The loop takes every line that fits in the height left over.
            GeometryReader { geo in
                let fit = max(0, Int((geo.size.height - MCLoopView.headerHeight) / Self.loopRow))
                if !events.isEmpty && fit > 0 {
                    MCLoopView(events: Array(events.prefix(fit)), droids: ctx.droids, titles: titles, ctx: ctx)
                        .frame(width: geo.size.width, height: geo.size.height, alignment: .top)
                }
            }
        }
        .padding(pad)
    }

    // MARK: Strip

    private func strip(_ stations: [MCLayout.Station], titles: [String: String], events: [MCLayout.LoopEvent]) -> some View {
        let hold = stations.flatMap(\.droids).first { $0.status == .waiting }
        let latest = events.first
        return HStack(spacing: DS.space(4)) {
            if let hold {
                HStack(spacing: DS.space(2)) {
                    MCPollWord(poll: .hold, pal: pal)
                    Text(titles[hold.id] ?? hold.title).font(pal.sans(12, weight: .medium)).foregroundStyle(pal.text)
                        .lineLimit(1).truncationMode(.middle)
                }
                .frame(maxWidth: 260, alignment: .leading)
                .onTapGesture { ctx.open(hold.id) }
            }
            HStack(spacing: DS.space(3)) {
                ForEach(stations.prefix(6), id: \.id) { st in
                    HStack(spacing: DS.space(1)) {
                        Text(st.name).font(pal.sans(12)).foregroundStyle(pal.text2).lineLimit(1).truncationMode(.tail)
                        MCPollWord(poll: st.poll, pal: pal)
                    }
                    .help("\(st.name) · \(st.droids.count) droid\(st.droids.count == 1 ? "" : "s")")
                }
            }
            .layoutPriority(1)
            Spacer(minLength: 0)
            if let latest, let d = ctx.droids.first(where: { $0.id == latest.droidId }) {
                HStack(spacing: DS.space(2)) {
                    Text(MCLayout.clock(latest.at, now: ctx.now)).font(pal.mono(10)).monospacedDigit().foregroundStyle(pal.faint)
                    Text(latest.poll.word).font(pal.mono(10)).foregroundStyle(callColour(latest.poll, pal))
                    Text(titles[d.id] ?? d.title).font(pal.sans(12)).foregroundStyle(pal.text2).lineLimit(1).truncationMode(.middle)
                }
                .frame(maxWidth: 320, alignment: .trailing)
            }
        }
        .padding(.horizontal, DS.space(3))
    }
}

/// The call colour: orange for HOLD only; idle and done recede.
func callColour(_ p: MCLayout.Poll, _ pal: DS.Palette) -> Color {
    switch p {
    case .hold: return pal.accent
    case .standby, .safed: return pal.faint
    case .noGo, .go: return pal.status(p.status)
    }
}

struct MCPollWord: View {
    let poll: MCLayout.Poll
    let pal: DS.Palette

    var body: some View {
        let c = callColour(poll, pal)
        Text(poll.word)
            .font(pal.mono(10))
            .tracking(0.6)
            .foregroundStyle(c)
            .padding(.horizontal, 4).padding(.vertical, 1)
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.xs).strokeBorder(c.opacity(poll == .standby || poll == .safed ? 0.5 : 1),
                                                                               lineWidth: DS.Stroke.line))
            .fixedSize()
    }
}

struct MCStation: View {
    let station: MCLayout.Station
    let titles: [String: String]
    let rows: Int
    let ctx: ModeContext
    @Binding var hovered: String?

    private var pal: DS.Palette { ctx.palette }

    var body: some View {
        let st = station
        let shown = Array(st.droids.prefix(rows))
        let hidden = st.droids.count - shown.count
        if shown.isEmpty {
            folded(st)
        } else {
            listed(st, shown: shown, hidden: hidden)
        }
    }

    /// One line: the name, then how many droids hold each call.
    private func folded(_ st: MCLayout.Station) -> some View {
        HStack(spacing: DS.space(2)) {
            Text(st.name).font(pal.sans(13, weight: .medium)).foregroundStyle(st.workstream == nil ? pal.text2 : pal.text)
                .lineLimit(1).truncationMode(.middle)
            Spacer(minLength: 0)
            HStack(spacing: DS.space(2)) {
                ForEach(st.tally, id: \.poll) { t in
                    Text("\(t.count) \(t.poll.word)").font(pal.mono(10)).foregroundStyle(callColour(t.poll, pal))
                }
            }
            .fixedSize()
        }
        .frame(height: 22)
        .padding(.bottom, 4)
        .help((st.pinned + st.droids).map { titles[$0.id] ?? $0.title }.joined(separator: "\n"))
    }

    private func listed(_ st: MCLayout.Station, shown: [ModeDroid], hidden: Int) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: DS.space(2)) {
                Text(st.name).font(pal.sans(13, weight: .medium)).foregroundStyle(st.workstream == nil ? pal.text2 : pal.text)
                    .lineLimit(1).truncationMode(.middle)
                Spacer(minLength: 0)
                MCPollWord(poll: st.poll, pal: pal)
            }
            .frame(height: 22)
            .overlay(alignment: .bottom) { Rectangle().fill(pal.line).frame(height: DS.hairline) }
            .padding(.bottom, 4)
            ForEach(shown, id: \.id) { d in
                let p = MCLayout.Poll(d.status)
                Button { ctx.open(d.id) } label: {
                    HStack(spacing: DS.space(2)) {
                        Rectangle().fill(callColour(p, pal)).frame(width: 5, height: 5)
                        Text(titles[d.id] ?? d.title).font(pal.sans(12))
                            .foregroundStyle(hovered == d.id || p == .go || p == .hold || p == .noGo ? pal.text : pal.text2)
                            .lineLimit(1).truncationMode(.middle)
                        Spacer(minLength: 0)
                        if p == .hold || p == .noGo || p == .safed {
                            Text(p.word).font(pal.mono(10)).foregroundStyle(callColour(p, pal)).fixedSize()
                        }
                    }
                    .frame(height: 19)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { hovered = $0 ? d.id : (hovered == d.id ? nil : hovered) }
                .help("\(d.title) · \(d.status.label)")
            }
            if hidden > 0 {
                Text(more(st, shown: shown, hidden: hidden)).font(pal.mono(10)).foregroundStyle(pal.faint).lineLimit(1)
                    .frame(height: 19)
                    .help(st.droids.dropFirst(shown.count).map { titles[$0.id] ?? $0.title }.joined(separator: "\n"))
            }
        }
    }

    /// "+9 GO" or "+12 · 9 GO 3 STBY" for the droids not listed.
    private func more(_ st: MCLayout.Station, shown: [ModeDroid], hidden: Int) -> String {
        let ids = Set(shown.map(\.id))
        let rest = st.droids.filter { !ids.contains($0.id) }
        let parts = MCLayout.Poll.allCases.compactMap { p -> String? in
            let n = rest.filter { MCLayout.Poll($0.status) == p }.count
            return n > 0 ? "\(n) \(p.word)" : nil
        }
        return parts.count == 1 ? "+" + parts[0] : "+\(hidden) · " + parts.joined(separator: " ")
    }
}

struct MCLoopView: View {
    /// "00:00" and "SAFED" in 10pt mono, measured once from the face actually in use.
    static let timeWidth: CGFloat = 31, callWidth: CGFloat = 31, headerHeight: CGFloat = 22
    let events: [MCLayout.LoopEvent]
    let droids: [ModeDroid]
    let titles: [String: String]
    let ctx: ModeContext

    private var pal: DS.Palette { ctx.palette }

    var body: some View {
        let byId = Dictionary(droids.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        VStack(alignment: .leading, spacing: 0) {
            Text("Flight loop").dsLabel(pal.faint, size: 10, in: pal)
                .frame(maxWidth: .infinity, minHeight: Self.headerHeight, alignment: .leading)
                .overlay(alignment: .top) { Rectangle().fill(pal.line).frame(height: DS.hairline) }
            ForEach(events, id: \.id) { e in
                let d = byId[e.droidId]
                HStack(alignment: .firstTextBaseline, spacing: DS.space(2)) {
                    Text(MCLayout.clock(e.at, now: ctx.now)).font(pal.mono(10)).monospacedDigit().foregroundStyle(pal.faint)
                        .frame(width: Self.timeWidth, alignment: .leading)
                    Text(e.poll.word).font(pal.mono(10)).foregroundStyle(callColour(e.poll, pal))
                        .frame(width: Self.callWidth, alignment: .leading)
                    // Titles are often comma lists, so a cut keeps the head rather than the middle.
                    Text(d.map { titles[$0.id] ?? $0.title } ?? "Closed session").font(pal.sans(12))
                        .foregroundStyle(d == nil || e.seeded ? pal.faint : pal.text2)
                        .lineLimit(1).truncationMode(.tail)
                }
                .frame(height: 18)
                .contentShape(Rectangle())
                .onTapGesture { if d != nil { ctx.open(e.droidId) } }
                .transition(.opacity)
            }
        }
    }
}

private func mcPreview(_ size: HUDSizeClass, count: Int = 12, palette: DS.Palette = .dark) -> some View {
    let ctx = ModeContext.demo(size, droids: ModeDroid.demo(count: count), palette: palette)
    return MissionControlView(ctx: ctx).frame(width: ctx.size.width, height: ctx.size.height)
}

#Preview("Mission Control · strip") { mcPreview(.strip) }
#Preview("Mission Control · column") { mcPreview(.column) }
#Preview("Mission Control · compact") { mcPreview(.compact) }
#Preview("Mission Control · regular") { mcPreview(.regular) }
#Preview("Mission Control · large") { mcPreview(.large) }
#Preview("Mission Control · 60") { mcPreview(.large, count: 60) }
#Preview("Mission Control · 1") { mcPreview(.regular, count: 1) }
#Preview("Mission Control · empty") { mcPreview(.regular, count: 0) }
#Preview("Mission Control · light") { mcPreview(.regular, palette: .light) }
