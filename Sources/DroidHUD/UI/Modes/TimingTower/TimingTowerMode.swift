import DroidHUDCore
import SwiftUI

/// An F1 timing tower. Droids are cars classified by position: running cars first, then the
/// pit lane (droids waiting on you), the garage, finishers and retirements. Intervals and gaps
/// are measured in time since each car's last activity.
enum TimingTowerMode {
    static let descriptor = ModeDescriptor(
        id: "timing-tower", name: "Timing Tower",
        blurb: "An F1 timing tower. Droids are cars; the pit lane is waiting on you.",
        symbol: "flag.checkered", category: .game,
        sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(TimingTowerView(ctx: $0)) })
}

// MARK: - Helpers

enum TimingTowerStyle {
    static func status(_ s: TimingTowerStatus) -> ModeStatus { ModeStatus(rawValue: s.rawValue) ?? .idle }

    static func color(_ row: TimingTowerRow, _ palette: DS.Palette) -> Color { palette.status(status(row.status)) }

    /// The interval column: a time behind the car ahead while racing, otherwise where the car is.
    static func intervalText(_ row: TimingTowerRow, short: Bool = false) -> String {
        switch row.flag {
        case .running:
            if row.position == 1 { return short ? "LDR" : "LEADER" }
            return TimingTowerLayout.formatInterval(row.interval)
        case .pit: return "PIT"
        case .garage: return short ? "GAR" : "GARAGE"
        case .finished: return short ? "FIN" : "FINISH"
        case .out: return "OUT"
        }
    }

    static func intervalColor(_ row: TimingTowerRow, _ palette: DS.Palette) -> Color {
        switch row.flag {
        case .pit: return palette.accent
        case .running: return row.position == 1 ? palette.text2 : palette.text
        case .out: return palette.text
        case .garage, .finished: return palette.faint
        }
    }

    static func gapText(_ row: TimingTowerRow) -> String {
        guard row.position > 1, row.flag == .running || row.flag == .pit else { return "—" }
        return TimingTowerLayout.formatInterval(row.gap)
    }

    static func help(_ row: TimingTowerRow) -> String {
        "P\(row.position) \(row.code) · \(row.title) · \(status(row.status).label)"
    }
}

// MARK: - Root view

struct TimingTowerView: View {
    @Environment(\.modePalette) private var palette
    let ctx: ModeContext
    @State private var hoverID: String?

    private var rows: [TimingTowerRow] {
        let entries = ctx.droids.map { d in
            TimingTowerEntry(id: d.id, title: d.title, status: TimingTowerStatus(rawValue: d.status.rawValue) ?? .idle,
                             startedAt: d.startedAt, lastActivity: d.lastActivity, progress: d.progress,
                             tokens: d.tokens)
        }
        return TimingTowerLayout.rows(entries, now: ctx.now)
    }

    var body: some View {
        let rows = rows
        Group {
            switch ctx.sizeClass {
            case .strip: TimingTowerStrip(rows: rows, ctx: ctx, hoverID: $hoverID)
            case .large: large(rows)
            default: tower(rows, style: TowerStyle.of(ctx.sizeClass))
            }
        }
        .frame(width: ctx.size.width, height: ctx.size.height)
        .background(palette.bg)
    }

    private func tower(_ rows: [TimingTowerRow], style: TowerStyle) -> some View {
        TimingTowerBoard(rows: rows, style: style, ctx: ctx, hoverID: $hoverID)
    }

    private func large(_ rows: [TimingTowerRow]) -> some View {
        let towerW = min(460, ctx.size.width * 0.56)
        let focus = rows.first { $0.id == hoverID } ?? rows.first
        return HStack(spacing: 0) {
            TimingTowerBoard(rows: rows, style: .large, ctx: ctx, hoverID: $hoverID)
                .frame(width: towerW)
            Rectangle().fill(palette.line).frame(width: DS.hairline)
            VStack(spacing: 0) {
                TimingTowerTrack(rows: rows, hoverID: $hoverID, open: ctx.open)
                    .frame(maxHeight: .infinity)
                Rectangle().fill(palette.line).frame(height: DS.hairline)
                TimingTowerDetail(row: focus, now: ctx.now)
                    .frame(height: 150)
            }
        }
    }
}

// MARK: - Tower

/// Which columns a tower shows and how tall its rows are.
struct TowerStyle {
    let rowH: CGFloat
    let codeSize: CGFloat
    let showTitle: Bool
    let showSectors: Bool
    let showGap: Bool
    let showTyre: Bool
    /// Compact fits rows to the height with a "+N" footer instead of scrolling.
    let fits: Bool

    static let column = TowerStyle(rowH: 26, codeSize: 12, showTitle: false, showSectors: false, showGap: false,
                                   showTyre: true, fits: false)
    static let compact = TowerStyle(rowH: 22, codeSize: 11, showTitle: false, showSectors: false, showGap: false,
                                    showTyre: false, fits: true)
    static let regular = TowerStyle(rowH: 28, codeSize: 12, showTitle: true, showSectors: false, showGap: true,
                                    showTyre: true, fits: false)
    static let large = TowerStyle(rowH: 28, codeSize: 12, showTitle: true, showSectors: true, showGap: true,
                                  showTyre: false, fits: false)

    static func of(_ size: HUDSizeClass) -> TowerStyle {
        switch size {
        case .column: return .column
        case .compact: return .compact
        case .large: return .large
        case .regular, .strip: return .regular
        }
    }
}

struct TimingTowerBoard: View {
    @Environment(\.modePalette) private var palette
    let rows: [TimingTowerRow]
    let style: TowerStyle
    let ctx: ModeContext
    @Binding var hoverID: String?

    var body: some View {
        VStack(spacing: 0) {
            TimingTowerHeader(rows: rows, compact: ctx.size.width < 280)
            Rectangle().fill(palette.line).frame(height: DS.hairline)
            TimingTowerColumnsHeader(style: style)
            Rectangle().fill(palette.line).frame(height: DS.hairline)
            if rows.isEmpty {
                Text("NO CARS ON TRACK").dsLabel(palette.faint, in: palette)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if style.fits {
                fitted
            } else {
                ScrollView(.vertical, showsIndicators: false) {
                    LazyVStack(spacing: 0) {
                        ForEach(rows) { row($0) }
                    }
                }
            }
        }
    }

    private var fitted: some View {
        GeometryReader { geo in
            let f = TimingTowerLayout.fit(total: rows.count, height: Double(geo.size.height),
                                          rowHeight: Double(style.rowH), footerHeight: Double(style.rowH))
            VStack(spacing: 0) {
                ForEach(rows.prefix(f.shown)) { row($0) }
                if f.overflow > 0 {
                    Text("+\(f.overflow) MORE").dsLabel(palette.faint, size: 9, in: palette)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.leading, 8)
                        .frame(height: style.rowH)
                }
                Spacer(minLength: 0)
            }
        }
    }

    private func row(_ r: TimingTowerRow) -> some View {
        TimingTowerRowView(row: r, style: style, hovered: hoverID == r.id)
            .contentShape(Rectangle())
            .onHover { inside in
                if inside { hoverID = r.id } else if hoverID == r.id { hoverID = nil }
            }
            .onTapGesture { ctx.open(r.id) }
            .help(TimingTowerStyle.help(r))
    }
}

struct TimingTowerHeader: View {
    @Environment(\.modePalette) private var palette
    let rows: [TimingTowerRow]
    let compact: Bool

    var body: some View {
        let lap = TimingTowerLayout.lap(rows)
        let pit = rows.filter { $0.flag == .pit }.count
        HStack(spacing: 8) {
            Image(systemName: "flag.checkered").font(.system(size: 10)).foregroundStyle(palette.text2)
            Text(compact ? "GP" : "DROID GP").dsLabel(palette.text2, in: palette).lineLimit(1)
            if pit > 0 {
                Text("\(pit) IN PIT").dsLabel(palette.accent, size: 9, in: palette).monospacedDigit().lineLimit(1)
            }
            Spacer(minLength: 4)
            Text("LAP").dsLabel(palette.faint, size: 9, in: palette)
            Text("\(lap.current)/\(lap.total)").font(palette.mono(12)).monospacedDigit().foregroundStyle(palette.text)
                .lineLimit(1)
        }
        .padding(.horizontal, 8)
        .frame(height: 30)
    }
}

struct TimingTowerColumnsHeader: View {
    @Environment(\.modePalette) private var palette
    let style: TowerStyle

    var body: some View {
        HStack(spacing: 6) {
            Text("POS").frame(width: 22, alignment: .trailing)
            Spacer().frame(width: 2)
            Text("CAR").frame(width: 30, alignment: .leading)
            if style.showTitle { Text("DROID").frame(maxWidth: .infinity, alignment: .leading) } else { Spacer(minLength: 0) }
            if style.showSectors { Text("SEC").frame(width: 38, alignment: .leading) }
            if style.showTyre { Text("TYR").frame(width: 22, alignment: .center) }
            Text("INT").frame(width: 56, alignment: .trailing)
            if style.showGap { Text("GAP").frame(width: 56, alignment: .trailing) }
        }
        .dsLabel(palette.faint, size: 9, in: palette)
        .lineLimit(1)
        .padding(.horizontal, 8)
        .frame(height: 20)
    }
}

struct TimingTowerRowView: View {
    @Environment(\.modePalette) private var palette
    let row: TimingTowerRow
    let style: TowerStyle
    let hovered: Bool

    var body: some View {
        HStack(spacing: 6) {
            Text("\(row.position)").font(palette.mono(11)).monospacedDigit()
                .foregroundStyle(row.position <= 3 ? palette.text : palette.text2)
                .frame(width: 22, alignment: .trailing)
            Rectangle().fill(TimingTowerStyle.color(row, palette)).frame(width: 2, height: style.rowH - 10)
            Text(row.code).font(palette.mono(style.codeSize)).foregroundStyle(dim ? palette.text2 : palette.text)
                .frame(width: 30, alignment: .leading).lineLimit(1)
            if style.showTitle {
                Text(row.title).font(palette.sans(12)).foregroundStyle(palette.text2)
                    .lineLimit(1).truncationMode(.tail)
                    .frame(maxWidth: .infinity, alignment: .leading)
            } else {
                Spacer(minLength: 0)
            }
            if style.showSectors {
                TimingTowerSectors(sectors: row.sectors, color: TimingTowerStyle.color(row, palette))
                    .frame(width: 38, alignment: .leading)
            }
            if style.showTyre {
                TimingTowerTyreView(tyre: row.tyre).frame(width: 22)
            }
            Text(TimingTowerStyle.intervalText(row)).font(palette.mono(11)).monospacedDigit()
                .foregroundStyle(TimingTowerStyle.intervalColor(row, palette))
                .lineLimit(1).truncationMode(.tail)
                .frame(width: 56, alignment: .trailing)
            if style.showGap {
                Text(TimingTowerStyle.gapText(row)).font(palette.mono(11)).monospacedDigit()
                    .foregroundStyle(palette.faint)
                    .lineLimit(1).truncationMode(.tail)
                    .frame(width: 56, alignment: .trailing)
            }
        }
        .padding(.horizontal, 8)
        .frame(height: style.rowH)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(hovered ? palette.hover : (row.position % 2 == 0 ? palette.sunken : Color.clear))
        .overlay(alignment: .leading) {
            if hovered { Rectangle().fill(palette.text).frame(width: 1) }
        }
    }

    private var dim: Bool { row.flag == .finished || row.flag == .garage }
}

/// Three mini-sector bars: done sectors solid, the current one in the car's status colour.
struct TimingTowerSectors: View {
    @Environment(\.modePalette) private var palette
    let sectors: [TimingTowerSector]
    let color: Color

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(sectors.enumerated()), id: \.offset) { _, s in
                Rectangle().fill(fill(s)).frame(width: 10, height: 2)
            }
        }
    }

    private func fill(_ s: TimingTowerSector) -> Color {
        switch s {
        case .empty: return palette.line
        case .current: return color
        case .complete: return palette.text2
        }
    }
}

/// Tyre compound as a letter in a 1pt ring (stint length: soft, medium, hard).
struct TimingTowerTyreView: View {
    @Environment(\.modePalette) private var palette
    let tyre: TimingTowerTyre?

    var body: some View {
        if let tyre {
            Text(tyre.rawValue).font(palette.mono(8)).foregroundStyle(palette.text2)
                .frame(width: 14, height: 14)
                .overlay(Circle().strokeBorder(palette.lineStrong, lineWidth: 1))
        } else {
            Color.clear.frame(width: 14, height: 14)
        }
    }
}

// MARK: - Large: track map and detail

/// The circuit: running and garaged cars sit at their lap position; pit cars wait in the pit lane.
struct TimingTowerTrack: View {
    @Environment(\.modePalette) private var palette
    let rows: [TimingTowerRow]
    @Binding var hoverID: String?
    let open: (String) -> Void

    var body: some View {
        GeometryReader { geo in
            let rect = circuit(in: geo.size)
            let pit = rows.filter { $0.flag == .pit }
            ZStack(alignment: .topLeading) {
                Canvas { gc, _ in
                    let r = min(rect.height, rect.width) * 0.28
                    gc.stroke(Path(roundedRect: rect, cornerRadius: r), with: .color(palette.lineStrong), lineWidth: 1)
                    let start = CGPoint(x: rect.midX, y: rect.maxY)
                    gc.fill(Path(CGRect(x: start.x - 0.5, y: start.y - 6, width: 1, height: 12)), with: .color(palette.text2))
                }
                ForEach(onTrack(rect)) { car in
                    TimingTowerCarDot(row: car.row, hovered: hoverID == car.row.id,
                                      showCode: car.labelled || hoverID == car.row.id)
                        .position(car.point)
                        .onHover { inside in
                            if inside { hoverID = car.row.id } else if hoverID == car.row.id { hoverID = nil }
                        }
                        .onTapGesture { open(car.row.id) }
                        .help(TimingTowerStyle.help(car.row))
                }
                Text("CIRCUIT").dsLabel(palette.faint, size: 9, in: palette).padding(10)
                if !pit.isEmpty {
                    pitLane(pit).frame(width: geo.size.width - 20, alignment: .leading)
                        .position(x: geo.size.width / 2, y: geo.size.height - 16)
                }
            }
        }
    }

    private func circuit(in size: CGSize) -> CGRect {
        CGRect(x: 36, y: 36, width: max(10, size.width - 72), height: max(10, size.height - 92))
    }

    private struct Car: Identifiable {
        let row: TimingTowerRow
        let point: CGPoint
        /// False when a car higher up the order already has its code next to this spot.
        let labelled: Bool
        var id: String { row.id }
    }

    private func onTrack(_ rect: CGRect) -> [Car] {
        let radius = min(rect.height, rect.width) * 0.28
        var cars: [Car] = []
        var labels: [CGPoint] = []
        for row in rows {
            guard let f = TimingTowerLayout.trackFraction(row) else { continue }
            let p = TimingTowerLayout.trackPoint(fraction: f, x: Double(rect.minX), y: Double(rect.minY),
                                                 width: Double(rect.width), height: Double(rect.height),
                                                 radius: Double(radius))
            let point = CGPoint(x: p.x, y: p.y)
            let crowded = labels.contains { abs($0.x - point.x) < 30 && abs($0.y - point.y) < 22 }
            if !crowded { labels.append(point) }
            cars.append(Car(row: row, point: point, labelled: !crowded))
        }
        return cars
    }

    private func pitLane(_ pit: [TimingTowerRow]) -> some View {
        HStack(spacing: 8) {
            Text("PIT LANE").dsLabel(palette.accent, size: 9, in: palette)
            ForEach(pit.prefix(8)) { r in
                Text(r.code).font(palette.mono(10)).foregroundStyle(palette.text)
                    .padding(.horizontal, 4).frame(height: 16)
                    .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(hoverID == r.id ? palette.text : palette.accent, lineWidth: 1))
                    .contentShape(Rectangle())
                    .onHover { inside in
                        if inside { hoverID = r.id } else if hoverID == r.id { hoverID = nil }
                    }
                    .onTapGesture { open(r.id) }
                    .help(TimingTowerStyle.help(r))
            }
            if pit.count > 8 { Text("+\(pit.count - 8)").font(palette.mono(10)).foregroundStyle(palette.faint) }
        }
        .lineLimit(1)
    }
}

struct TimingTowerCarDot: View {
    @Environment(\.modePalette) private var palette
    let row: TimingTowerRow
    let hovered: Bool
    let showCode: Bool

    var body: some View {
        VStack(spacing: 2) {
            ZStack {
                Circle().fill(TimingTowerStyle.color(row, palette)).frame(width: 8, height: 8)
                if hovered { Circle().strokeBorder(palette.text, lineWidth: 1).frame(width: 14, height: 14) }
            }
            .frame(width: 14, height: 14)
            Text(row.code).font(palette.mono(9)).foregroundStyle(hovered ? palette.text : palette.text2).fixedSize()
                .opacity(showCode ? 1 : 0)
        }
        .frame(width: 36, height: 30)
        .contentShape(Rectangle())
    }
}

/// The selected car (hovered, else the leader): code, title and timing.
struct TimingTowerDetail: View {
    @Environment(\.modePalette) private var palette
    let row: TimingTowerRow?
    let now: Date

    var body: some View {
        if let row {
            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 8) {
                    Text("P\(row.position)").font(palette.mono(18)).monospacedDigit().foregroundStyle(palette.text)
                    Rectangle().fill(TimingTowerStyle.color(row, palette)).frame(width: 2, height: 18)
                    Text(row.code).font(palette.mono(18)).foregroundStyle(palette.text)
                    Spacer(minLength: 4)
                    Text(TimingTowerStyle.intervalText(row)).font(palette.mono(12)).monospacedDigit()
                        .foregroundStyle(TimingTowerStyle.intervalColor(row, palette)).lineLimit(1)
                }
                Text(row.title).font(palette.sans(13, weight: .medium)).foregroundStyle(palette.text)
                    .lineLimit(1).truncationMode(.tail)
                HStack(spacing: 18) {
                    stat("STINT", TimingTowerLayout.formatClock(row.stint))
                    stat("QUIET", TimingTowerLayout.formatClock(row.quiet))
                    stat("GAP", TimingTowerStyle.gapText(row))
                    if let t = row.tokens { stat("FUEL", TimingTowerLayout.formatTokens(t)) }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("SECTORS").dsLabel(palette.faint, size: 9, in: palette)
                        TimingTowerSectors(sectors: row.sectors, color: TimingTowerStyle.color(row, palette)).frame(height: 13)
                    }
                }
            }
            .padding(12)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        } else {
            Text("NO CARS ON TRACK").dsLabel(palette.faint, in: palette).frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private func stat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).dsLabel(palette.faint, size: 9, in: palette)
            Text(value).font(palette.mono(12)).monospacedDigit().foregroundStyle(palette.text).lineLimit(1)
        }
    }
}

// MARK: - Strip

/// A horizontal running order: a lap counter, then cars in position order, paging along the field.
struct TimingTowerStrip: View {
    @Environment(\.modePalette) private var palette
    let rows: [TimingTowerRow]
    let ctx: ModeContext
    @Binding var hoverID: String?

    static let cellW: CGFloat = 128
    static let pageDwell: TimeInterval = 8

    var body: some View {
        let lap = TimingTowerLayout.lap(rows)
        let pit = rows.filter { $0.flag == .pit }.count
        let lapW: CGFloat = 112
        let visible = max(1, Int((ctx.size.width - lapW - 16) / Self.cellW))
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Image(systemName: "flag.checkered").font(.system(size: 9)).foregroundStyle(palette.text2)
                    Text("LAP").dsLabel(palette.faint, size: 9, in: palette)
                    Text("\(lap.current)/\(lap.total)").font(palette.mono(12)).monospacedDigit().foregroundStyle(palette.text)
                }
                if pit > 0 {
                    Text("\(pit) IN PIT").dsLabel(palette.accent, size: 9, in: palette).monospacedDigit()
                } else {
                    Text("DROID GP").dsLabel(palette.faint, size: 9, in: palette)
                }
            }
            .lineLimit(1)
            .padding(.horizontal, 10)
            .frame(width: lapW, alignment: .leading)
            .frame(maxHeight: .infinity)
            .background(palette.surface)
            Rectangle().fill(palette.line).frame(width: DS.hairline)
            if rows.isEmpty {
                Text("NO CARS ON TRACK").dsLabel(palette.faint, in: palette).frame(maxWidth: .infinity)
            } else {
                running(visible: visible)
            }
        }
    }

    private func running(visible: Int) -> some View {
        let paging = rows.count > visible && !ctx.reduceMotion && hoverID == nil
        return TimelineView(.periodic(from: .now, by: paging ? Self.pageDwell : 3600)) { tl in
            let start = paging ? startIndex(at: tl.date, visible: visible) : 0
            let window = TimingTowerLayout.tickerWindow(start: start, count: rows.count, visible: visible)
            HStack(spacing: 0) {
                ForEach(window, id: \.self) { i in
                    cell(rows[i])
                    Rectangle().fill(palette.line).frame(width: DS.hairline, height: 22)
                }
                Spacer(minLength: 0)
                if rows.count > visible && !paging {
                    Text("+\(rows.count - visible)").font(palette.mono(10)).foregroundStyle(palette.faint)
                        .padding(.trailing, 8)
                }
            }
        }
    }

    private func startIndex(at date: Date, visible: Int) -> Int {
        let page = Int((date.timeIntervalSince1970 / Self.pageDwell).rounded(.down))
        return (page * visible) % rows.count
    }

    private func cell(_ r: TimingTowerRow) -> some View {
        HStack(spacing: 6) {
            Text("\(r.position)").font(palette.mono(11)).monospacedDigit().foregroundStyle(palette.text2)
                .frame(width: 20, alignment: .trailing)
            Rectangle().fill(TimingTowerStyle.color(r, palette)).frame(width: 2, height: 16)
            Text(r.code).font(palette.mono(12)).foregroundStyle(palette.text).fixedSize()
            Spacer(minLength: 2)
            Text(TimingTowerStyle.intervalText(r, short: true)).font(palette.mono(10)).monospacedDigit()
                .foregroundStyle(TimingTowerStyle.intervalColor(r, palette)).lineLimit(1).truncationMode(.tail)
        }
        .padding(.horizontal, 6)
        .frame(width: Self.cellW - DS.hairline)
        .frame(maxHeight: .infinity)
        .background(hoverID == r.id ? palette.hover : Color.clear)
        .contentShape(Rectangle())
        .onHover { inside in
            if inside { hoverID = r.id } else if hoverID == r.id { hoverID = nil }
        }
        .onTapGesture { ctx.open(r.id) }
        .help(TimingTowerStyle.help(r))
    }
}

// MARK: - Previews

private func timingTowerPreview(_ size: HUDSizeClass, count: Int = 12) -> some View {
    let ctx = ModeContext.demo(size, droids: ModeDroid.demo(count: count))
    return TimingTowerView(ctx: ctx).frame(width: ctx.size.width, height: ctx.size.height)
}

#Preview("Strip") { timingTowerPreview(.strip) }
#Preview("Column") { timingTowerPreview(.column, count: 60) }
#Preview("Compact") { timingTowerPreview(.compact) }
#Preview("Regular") { timingTowerPreview(.regular) }
#Preview("Large") { timingTowerPreview(.large) }
#Preview("Empty") { timingTowerPreview(.column, count: 0) }
