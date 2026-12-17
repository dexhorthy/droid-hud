import DroidHUDCore
import SwiftUI

enum MissionControlMode {
    static let descriptor = ModeDescriptor(
        id: "mission-control", name: "Mission Control",
        blurb: "A console wall: workstreams are stations polled GO / NO-GO; needs you is a HOLD.",
        symbol: "antenna.radiowaves.left.and.right", category: .game, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(MissionControlView(ctx: $0)) })
}

typealias MCLayout = MissionControlLayout

struct MissionControlView: View {
    @Environment(\.modePalette) private var pal
    let ctx: ModeContext
    @State private var hovered: String?

    var body: some View {
        let stations = MCLayout.stations(ctx.droids)
        let loop = MCLayout.loop(stations, droids: ctx.droids, now: ctx.now)
        Group {
            switch ctx.sizeClass {
            case .strip:
                HStack(spacing: DS.space(3)) {
                    MCClocks(ctx: ctx, stations: stations, style: .stacked)
                    vline
                    HStack(spacing: DS.space(1)) {
                        ForEach(stations.prefix(6), id: \.callsign) { MCChip(station: $0, ctx: ctx, hovered: $hovered) }
                    }
                    .fixedSize()
                    vline
                    MCCrawl(ctx: ctx, lines: loop)
                }
                .padding(.horizontal, DS.space(3))
            case .column:
                VStack(spacing: 0) {
                    MCClocks(ctx: ctx, stations: stations, style: .stacked).padding(DS.space(2))
                    hline
                    ScrollView {
                        VStack(spacing: DS.space(1)) {
                            ForEach(stations, id: \.callsign) { MCConsole(station: $0, ctx: ctx, hovered: $hovered, maxRows: 2) }
                        }
                        .padding(DS.space(2))
                    }
                    if !loop.isEmpty {
                        hline
                        MCLoop(ctx: ctx, lines: loop, maxLines: 4, narrow: true).padding(DS.space(2))
                    }
                }
            case .compact:
                VStack(spacing: 0) {
                    MCClocks(ctx: ctx, stations: stations, style: .compact).padding(.horizontal, DS.space(2)).padding(.vertical, DS.space(2))
                    hline
                    if stations.isEmpty { empty } else {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: DS.space(1)), count: 2), spacing: DS.space(1)) {
                            ForEach(stations.prefix(8), id: \.callsign) { MCChip(station: $0, ctx: ctx, hovered: $hovered) }
                        }
                        .padding(DS.space(2))
                        Spacer(minLength: 0)
                        // Taller compact windows have room for the loop under the chips.
                        let spare = ctx.size.height - 120 - CGFloat((min(stations.count, 8) + 1) / 2) * 34
                        if spare > 90 && !loop.isEmpty {
                            Rectangle().fill(pal.line).frame(height: DS.hairline)
                            MCLoop(ctx: ctx, lines: loop, maxLines: max(1, min(8, Int((spare - 40) / 20))), narrow: true).padding(DS.space(2))
                        }
                    }
                }
            case .regular:
                VStack(spacing: 0) {
                    MCClocks(ctx: ctx, stations: stations, style: .row).padding(.horizontal, DS.space(3)).padding(.vertical, DS.space(2))
                    hline
                    if stations.isEmpty { empty } else {
                        grid(stations, width: ctx.size.width, maxRows: rows(fixed: 170, stations: stations.count))
                        Spacer(minLength: 0)
                    }
                    if !loop.isEmpty {
                        hline
                        MCLoop(ctx: ctx, lines: loop, maxLines: 3, narrow: false).padding(DS.space(3))
                    }
                }
            case .large:
                VStack(spacing: 0) {
                    MCClocks(ctx: ctx, stations: stations, style: .row).padding(.horizontal, DS.space(3)).padding(.vertical, DS.space(2))
                    hline
                    if stations.isEmpty { empty } else {
                        grid(stations, width: ctx.size.width, maxRows: rows(fixed: 220, stations: stations.count))
                        Spacer(minLength: 0)
                    }
                    if !loop.isEmpty {
                        hline
                        MCLoop(ctx: ctx, lines: loop, maxLines: 5, narrow: false).padding(DS.space(3))
                    }
                }
            }
        }
        .frame(width: ctx.size.width, height: ctx.size.height)
        .background(pal.bg)
    }

    private func grid(_ stations: [MCLayout.Station], width: CGFloat, maxRows: Int) -> some View {
        let cols = MCLayout.columns(count: stations.count, width: Double(width - DS.space(4)), minWidth: 180)
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: DS.space(2), alignment: .top), count: cols),
                         spacing: DS.space(2)) {
            ForEach(stations, id: \.callsign) { MCConsole(station: $0, ctx: ctx, hovered: $hovered, maxRows: maxRows) }
        }
        .padding(DS.space(3))
    }

    /// Member rows per console that fit the height left after the clocks and the loop (`fixed`).
    private func rows(fixed: CGFloat, stations: Int) -> Int {
        let cols = MCLayout.columns(count: stations, width: Double(ctx.size.width - DS.space(4)), minWidth: 180)
        let gridRows = max(1, (stations + cols - 1) / cols)
        let perConsole = (ctx.size.height - fixed) / CGFloat(gridRows) - 70
        return max(1, min(14, Int(perConsole / 19)))
    }

    private var empty: some View {
        Text("No stations on the loop").dsLabel(pal.text2, in: pal).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    private var hline: some View { Rectangle().fill(pal.line).frame(height: DS.hairline) }
    private var vline: some View { Rectangle().fill(pal.line).frame(width: DS.hairline).padding(.vertical, DS.space(2)) }
}

// MARK: - Poll word

struct MCPollWord: View {
    @Environment(\.modePalette) private var pal
    let poll: MCLayout.Poll
    var size: CGFloat = 9

    var body: some View {
        let c = colour(poll, pal)
        Text(poll.word)
            .font(pal.mono(size))
            .tracking(0.6)
            .foregroundStyle(c)
            .padding(.horizontal, 4).padding(.vertical, 1)
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.xs).strokeBorder(c.opacity(poll == .safed || poll == .standby ? 0.5 : 1), lineWidth: DS.Stroke.line))
            .fixedSize()
    }
}

private func colour(_ p: MCLayout.Poll, _ pal: DS.Palette) -> Color { p == .hold ? pal.accent : (p == .safed || p == .standby ? pal.faint : pal.status(p.status)) }

// MARK: - Clocks

struct MCClocks: View {
    @Environment(\.modePalette) private var pal
    enum Style { case row, stacked, compact }
    let ctx: ModeContext
    let stations: [MCLayout.Station]
    let style: Style
    @State private var appeared = Date()

    var body: some View {
        if ctx.reduceMotion {
            content(now: ctx.now)
        } else {
            TimelineView(.periodic(from: .now, by: 1)) { tl in
                content(now: ctx.now.addingTimeInterval(max(0, tl.date.timeIntervalSince(appeared))))
            }
        }
    }

    @ViewBuilder private func content(now: Date) -> some View {
        let met = MCLayout.missionElapsed(ctx.droids, now: now).map(MCLayout.clock) ?? "---:--:--"
        let tminus = MCLayout.countdown(ctx.droids, now: now).map { "T-" + MCLayout.countdownClock($0) } ?? "T---:--:--"
        let overall = MCLayout.overall(stations)
        let holds = stations.filter { $0.poll == .hold }.count
        switch style {
        case .row:
            HStack(spacing: DS.space(3)) {
                if ctx.sizeClass == .large { Text("Mission control").dsLabel(pal.text2, in: pal).fixedSize() }
                MCPollWord(poll: overall, size: 10)
                if holds > 0 { Text("\(holds) station\(holds == 1 ? "" : "s") holding").dsLabel(pal.accent, size: 9, in: pal).fixedSize() }
                Spacer(minLength: 0)
                clock("MET", met)
                clock("NEXT", tminus)
            }
        case .stacked:
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: DS.space(2)) {
                    Text("MET").font(pal.mono(9)).foregroundStyle(pal.faint)
                    Text(met).font(pal.mono(11)).monospacedDigit().foregroundStyle(pal.text)
                    Spacer(minLength: 0)
                    MCPollWord(poll: overall)
                }
                Text(tminus).font(pal.mono(9)).monospacedDigit().foregroundStyle(pal.faint)
            }
            .frame(minWidth: 150, alignment: .leading)
            .fixedSize(horizontal: ctx.sizeClass == .strip, vertical: true)
        case .compact:
            VStack(alignment: .leading, spacing: DS.space(1)) {
                HStack {
                    Text("MET").font(pal.mono(9)).foregroundStyle(pal.faint)
                    Spacer(minLength: 0)
                    MCPollWord(poll: overall)
                }
                Text(met).font(pal.mono(20)).monospacedDigit().foregroundStyle(pal.text)
                Text(tminus).font(pal.mono(9)).monospacedDigit().foregroundStyle(pal.faint)
            }
        }
    }

    private func clock(_ label: String, _ value: String) -> some View {
        HStack(spacing: DS.space(1)) {
            Text(label).font(pal.mono(9)).foregroundStyle(pal.faint)
            Text(value).font(pal.mono(11)).monospacedDigit().foregroundStyle(pal.text)
        }
        .fixedSize()
    }
}

// MARK: - Consoles

struct MCConsole: View {
    @Environment(\.modePalette) private var pal
    let station: MCLayout.Station
    let ctx: ModeContext
    @Binding var hovered: String?
    let maxRows: Int

    var body: some View {
        let st = station
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: DS.space(2)) {
                Text(st.callsign).font(pal.mono(11, weight: .medium)).foregroundStyle(st.poll == .hold ? pal.accent : pal.text)
                Spacer(minLength: 0)
                MCPollWord(poll: st.poll)
            }
            Text(st.workstream ?? "Unassigned").font(pal.mono(9)).foregroundStyle(pal.faint).lineLimit(1)
                .padding(.top, 2)
            Rectangle().fill(pal.line).frame(height: DS.hairline).padding(.vertical, DS.space(1) + 2)
            VStack(alignment: .leading, spacing: 3) {
                ForEach(st.droids.prefix(maxRows), id: \.id) { d in
                    Button { ctx.open(d.id) } label: {
                        HStack(spacing: DS.space(2)) {
                            Rectangle().fill(colour(MCLayout.Poll(d.status), pal)).frame(width: 5, height: 5)
                            Text(d.title).font(pal.sans(11)).foregroundStyle(hovered == d.id ? pal.text : pal.text2)
                                .lineLimit(1).truncationMode(.tail)
                            Spacer(minLength: 0)
                            Text(MCLayout.Poll(d.status).word).font(pal.mono(9)).foregroundStyle(colour(MCLayout.Poll(d.status), pal)).fixedSize()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .onHover { hovered = $0 ? d.id : (hovered == d.id ? nil : hovered) }
                    .help("\(d.title) · \(d.status.label)")
                }
                if st.droids.count > maxRows {
                    Text("+\(st.droids.count - maxRows) more · \(summary(st))").font(pal.mono(9)).foregroundStyle(pal.faint).lineLimit(1)
                }
            }
        }
        .padding(DS.space(2))
        .background(pal.surface, in: RoundedRectangle(cornerRadius: DS.Radius.sm))
        .overlay(RoundedRectangle(cornerRadius: DS.Radius.sm)
            .strokeBorder(st.poll == .hold ? pal.accent : pal.line, lineWidth: DS.Stroke.line))
    }

    private func summary(_ st: MCLayout.Station) -> String {
        [MCLayout.Poll.hold, .noGo, .go, .standby].compactMap { p in st.count(p) > 0 ? "\(st.count(p)) \(p.word)" : nil }.joined(separator: " ")
    }
}

struct MCChip: View {
    @Environment(\.modePalette) private var pal
    let station: MCLayout.Station
    let ctx: ModeContext
    @Binding var hovered: String?

    var body: some View {
        let st = station
        Button { if let d = st.droids.first { ctx.open(d.id) } } label: {
            HStack(spacing: DS.space(2)) {
                Text(st.callsign).font(pal.mono(10)).foregroundStyle(st.poll == .hold ? pal.accent : pal.text).lineLimit(1)
                Spacer(minLength: 0)
                MCPollWord(poll: st.poll)
            }
            .padding(.horizontal, DS.space(2)).padding(.vertical, DS.space(1))
            .background(hovered == st.callsign ? pal.hover : pal.surface, in: RoundedRectangle(cornerRadius: DS.Radius.sm))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.sm).strokeBorder(st.poll == .hold ? pal.accent : pal.line, lineWidth: DS.Stroke.line))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 ? st.callsign : (hovered == st.callsign ? nil : hovered) }
        .help("\(st.callsign) · \(st.workstream ?? "Unassigned") · \(st.droids.count) droid\(st.droids.count == 1 ? "" : "s")")
    }
}

// MARK: - Flight loop

struct MCLoop: View {
    @Environment(\.modePalette) private var pal
    let ctx: ModeContext
    let lines: [MCLayout.LoopLine]
    let maxLines: Int
    let narrow: Bool

    var body: some View {
        if ctx.reduceMotion {
            content(keyed: 0)
        } else {
            // The "on loop" marker moves to the next call every 4 s.
            TimelineView(.periodic(from: .now, by: 4)) { tl in
                content(keyed: Int(tl.date.timeIntervalSinceReferenceDate / 4) % max(1, min(lines.count, maxLines)))
            }
        }
    }

    private func content(keyed: Int) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text("Flight loop").dsLabel(pal.faint, size: 9, in: pal)
            ForEach(Array(lines.prefix(maxLines).enumerated()), id: \.element.id) { i, l in
                HStack(alignment: .firstTextBaseline, spacing: DS.space(2)) {
                    Rectangle().fill(i == keyed ? pal.text : Color.clear).frame(width: 2, height: 9)
                    if !narrow {
                        Text(l.met.map { MCLayout.clock($0) } ?? "---:--:--").font(pal.mono(9)).monospacedDigit().foregroundStyle(pal.faint)
                    }
                    Text(l.callsign).font(pal.mono(9)).foregroundStyle(l.poll == .hold ? pal.accent : pal.text).fixedSize()
                    Text(l.text).font(pal.sans(11)).foregroundStyle(i == keyed ? pal.text : pal.text2)
                        .lineLimit(1).truncationMode(.tail)
                }
                .contentShape(Rectangle())
                .onTapGesture { ctx.open(l.id) }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct MCCrawl: View {
    @Environment(\.modePalette) private var pal
    let ctx: ModeContext
    let lines: [MCLayout.LoopLine]
    @State private var textWidth: CGFloat = 0

    var body: some View {
        GeometryReader { geo in
            let text = row
            if lines.isEmpty {
                Text("Loop quiet").dsLabel(pal.text2, in: pal).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if ctx.reduceMotion {
                text.frame(maxHeight: .infinity, alignment: .leading)
            } else {
                TimelineView(.animation(minimumInterval: 1.0 / 30)) { tl in
                    text
                        .background(GeometryReader { g in Color.clear.onAppear { textWidth = g.size.width } })
                        .offset(x: CGFloat(MCLayout.crawlOffset(t: tl.date.timeIntervalSinceReferenceDate, width: Double(textWidth),
                                                          viewport: Double(geo.size.width))))
                        .frame(width: geo.size.width, height: geo.size.height, alignment: .leading)
                }
            }
        }
        .clipped()
    }

    private var row: some View {
        HStack(spacing: DS.space(4)) {
            ForEach(lines.prefix(12), id: \.id) { l in
                HStack(spacing: DS.space(1)) {
                    Text(l.callsign).font(pal.mono(9)).foregroundStyle(l.poll == .hold ? pal.accent : pal.text)
                    Text(l.text).font(pal.sans(11)).foregroundStyle(pal.text2)
                }
                .onTapGesture { ctx.open(l.id) }
            }
        }
        .fixedSize()
    }
}

#Preview("Mission Control · strip") { MissionControlView(ctx: .demo(.strip)).frame(width: 900, height: 60) }
#Preview("Mission Control · column") { MissionControlView(ctx: .demo(.column)).frame(width: 220, height: 700) }
#Preview("Mission Control · compact") { MissionControlView(ctx: .demo(.compact)).frame(width: 240, height: 240) }
#Preview("Mission Control · regular") { MissionControlView(ctx: .demo(.regular)).frame(width: 420, height: 520) }
#Preview("Mission Control · large") { MissionControlView(ctx: .demo(.large)).frame(width: 800, height: 600) }
#Preview("Mission Control · 60") { MissionControlView(ctx: .demo(.large, droids: ModeDroid.demo(count: 60))).frame(width: 800, height: 600) }
#Preview("Mission Control · empty") { MissionControlView(ctx: .demo(.regular, droids: [])).frame(width: 420, height: 520) }
