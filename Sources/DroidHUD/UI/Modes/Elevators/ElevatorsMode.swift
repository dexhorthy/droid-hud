import DroidHUDCore
import SwiftUI

enum ElevatorsMode {
    static let descriptor = ModeDescriptor(
        id: "elevators", name: "Elevators",
        blurb: "A lobby elevator bank: workstreams are shafts, droids ride up as they make progress.",
        symbol: "arrow.up.arrow.down.square", category: .ambient, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(ElevatorsView(ctx: $0)) })
}

struct ElevatorsView: View {
    private var palette: DS.Palette { ctx.palette }
    let ctx: ModeContext
    @State private var hovered: String?

    private var inputs: [ElevatorInput] {
        ctx.droids.map {
            ElevatorInput(id: $0.id, status: ElevatorStatus(rawValue: $0.status.rawValue) ?? .idle,
                          workstream: $0.workstream, progress: $0.progress, startedAt: $0.startedAt)
        }
    }

    var body: some View {
        GeometryReader { geo in
            let arrangement: ElevatorArrangement = ctx.sizeClass == .strip ? .strip : ElevatorLayout.arrangement(geo.size)
            let bank = ElevatorLayout.layout(inputs, size: geo.size, arrangement: arrangement, now: ctx.now)
            let droids = Dictionary(ctx.droids.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
            ZStack(alignment: .topLeading) {
                if bank.arrangement == .strip {
                    ForEach(bank.shafts, id: \.index) { stripCell($0, bank: bank, droids: droids) }
                } else {
                    structure(bank)
                    ForEach(bank.shafts, id: \.index) { indicator($0, compact: $0.indicator.height < 30) }
                    ForEach(bank.cars.filter { $0.lane != nil }, id: \.id) { car in
                        if let d = droids[car.id] { carView(car, droid: d) }
                    }
                    if ctx.droids.isEmpty, let row = bank.floorRows.first {
                        Text("Lobby is empty").dsLabel(palette.faint, size: 9, in: palette)
                            .frame(width: row.width, height: row.height)
                            .offset(x: row.minX, y: row.minY - row.height)
                    }
                }
            }
            .frame(width: geo.size.width, height: geo.size.height, alignment: .topLeading)
        }
    }

    // MARK: Bank

    private func structure(_ bank: ElevatorBank) -> some View {
        let lobbyWaiting = bank.waiting > 0
        return Canvas { gc, _ in
            for s in bank.shafts {
                gc.stroke(Path(roundedRect: s.well, cornerRadius: DS.Radius.xs), with: .color(palette.line),
                          lineWidth: DS.Stroke.line)
                for row in bank.floorRows.dropFirst() {
                    var p = Path()
                    p.move(to: CGPoint(x: s.well.minX, y: row.maxY))
                    p.addLine(to: CGPoint(x: s.well.maxX, y: row.maxY))
                    gc.stroke(p, with: .color(palette.line.opacity(0.5)), lineWidth: DS.Stroke.hairline)
                }
            }
            for (f, row) in bank.floorRows.enumerated() {
                let color = f == 0 && lobbyWaiting ? palette.accent : (f == 0 ? palette.text2 : palette.faint)
                let label = Text(ElevatorLayout.floorLabel(f)).font(palette.mono(f == 0 ? 10 : 9)).foregroundStyle(color)
                gc.draw(label, at: CGPoint(x: bank.axis.maxX - 2, y: row.midY), anchor: .trailing)
            }
        }
        .allowsHitTesting(false)
    }

    private func floorText(_ s: ElevatorShaft) -> String {
        s.shownFloor.map(ElevatorLayout.floorLabel) ?? "–"
    }

    private func indicator(_ s: ElevatorShaft, compact: Bool) -> some View {
        let waiting = s.waiting > 0
        let floorColor = waiting ? palette.accent : (s.shownFloor == nil ? palette.faint : palette.text)
        let count = s.hidden > 0 ? "\(s.count) +\(s.hidden)" : "\(s.count)"
        let floor = HStack(spacing: 2) {
            Text(floorText(s)).font(palette.mono(compact ? 11 : 14)).monospacedDigit().foregroundStyle(floorColor)
            if s.direction == .up {
                Image(systemName: "arrowtriangle.up.fill").font(.system(size: compact ? 5 : 6)).foregroundStyle(palette.text2)
            }
            Spacer(minLength: 0)
            if s.indicator.width >= 44 {
                Text(count).font(palette.mono(8)).monospacedDigit().foregroundStyle(palette.faint)
            }
        }
        return Button { if let id = s.lead { ctx.open(id) } } label: {
            VStack(alignment: .leading, spacing: 1) {
                if !compact {
                    Text(s.name).dsLabel(palette.text2, size: 8, in: palette).lineLimit(1).truncationMode(.tail)
                }
                floor
            }
            .padding(.horizontal, 4).padding(.vertical, 3)
            .frame(width: s.indicator.width, height: s.indicator.height, alignment: .leading)
            .background(palette.sunken, in: RoundedRectangle(cornerRadius: DS.Radius.xs))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.xs).strokeBorder(palette.line, lineWidth: DS.Stroke.line))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(compact ? "\(s.name) · \(s.count) droids" : "\(s.count) droids")
        .offset(x: s.indicator.minX, y: s.indicator.minY)
    }

    private func carView(_ car: ElevatorCar, droid d: ModeDroid) -> some View {
        let f = car.frame
        let isHover = hovered == car.id
        let shape = RoundedRectangle(cornerRadius: 2)
        let stroke: Color = isHover ? palette.text : (car.doorsOpen ? palette.accent : (car.status == .idle || car.status == .done ? palette.line : palette.lineStrong))
        return Button { ctx.open(car.id) } label: {
            ZStack(alignment: .top) {
                if car.doorsOpen {
                    // Doors slid open: two panels pushed to the sides, the gap showing an empty car.
                    HStack(spacing: 0) {
                        Rectangle().fill(palette.surface).frame(width: f.width * 0.22)
                        Spacer(minLength: 0)
                        Rectangle().fill(palette.surface).frame(width: f.width * 0.22)
                    }
                } else {
                    shape.fill(car.status == .done ? palette.sunken : palette.surface)
                    if f.width >= 6, car.status == .working || car.status == .error {
                        Rectangle().fill(palette.status(car.status == .working ? .working : .error))
                            .frame(height: 2).padding(.horizontal, 2).padding(.top, 2)
                    }
                }
                shape.strokeBorder(stroke, lineWidth: isHover ? DS.Stroke.emphasis : DS.Stroke.line)
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .frame(width: f.width, height: f.height)
        .onHover { inside in
            if inside { hovered = car.id } else if hovered == car.id { hovered = nil }
        }
        .help("\(d.title) · \(d.status.label) · floor \(ElevatorLayout.floorLabel(car.floor))")
        .offset(x: f.minX, y: f.minY)
        .animation(ctx.reduceMotion ? nil : .easeInOut(duration: 2.8), value: f)
    }

    // MARK: Strip

    private func stripCell(_ s: ElevatorShaft, bank: ElevatorBank, droids: [String: ModeDroid]) -> some View {
        let waiting = s.waiting > 0
        let cell = s.well
        let lampsW = min(cell.width * 0.45, CGFloat(bank.floors) * 8)
        return Button { if let id = s.lead { ctx.open(id) } } label: {
            HStack(spacing: 8) {
                Text(floorText(s)).font(palette.mono(18)).monospacedDigit()
                    .foregroundStyle(waiting ? palette.accent : (s.shownFloor == nil ? palette.faint : palette.text))
                    .frame(minWidth: 22, alignment: .trailing)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 4) {
                        Text(s.name).dsLabel(palette.text2, size: 9, in: palette).lineLimit(1).truncationMode(.tail)
                        if s.direction == .up {
                            Image(systemName: "arrowtriangle.up.fill").font(.system(size: 6)).foregroundStyle(palette.text2)
                        }
                        Spacer(minLength: 0)
                        Text("\(s.count)").font(palette.mono(9)).monospacedDigit().foregroundStyle(palette.faint)
                    }
                    lamps(s, floors: bank.floors).frame(width: lampsW, height: 6)
                }
            }
            .padding(.horizontal, 8)
            .frame(width: cell.width, height: cell.height, alignment: .leading)
            .background(palette.sunken, in: RoundedRectangle(cornerRadius: DS.Radius.xs))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.xs).strokeBorder(palette.line, lineWidth: DS.Stroke.line))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("\(s.name) · \(s.count) droids")
        .offset(x: cell.minX, y: cell.minY)
    }

    /// One lamp per floor, lobby on the left; a lamp is lit where a car stands.
    private func lamps(_ s: ElevatorShaft, floors: Int) -> some View {
        let lit = Set(s.occupied)
        return HStack(spacing: 2) {
            ForEach(0..<floors, id: \.self) { f in
                let on = lit.contains(f)
                RoundedRectangle(cornerRadius: 1)
                    .fill(on ? (f == 0 && s.waiting > 0 ? palette.accent : palette.text2) : palette.line.opacity(0.6))
            }
        }
    }
}

#Preview("Elevators · strip") { ElevatorsView(ctx: .demo(.strip)).frame(width: 900, height: 60).background(DS.bg) }
#Preview("Elevators · column") { ElevatorsView(ctx: .demo(.column)).frame(width: 220, height: 700).background(DS.bg) }
#Preview("Elevators · compact") { ElevatorsView(ctx: .demo(.compact)).frame(width: 240, height: 240).background(DS.bg) }
#Preview("Elevators · regular") { ElevatorsView(ctx: .demo(.regular)).frame(width: 420, height: 520).background(DS.bg) }
#Preview("Elevators · large") { ElevatorsView(ctx: .demo(.large)).frame(width: 800, height: 600).background(DS.bg) }
#Preview("Elevators · 60") { ElevatorsView(ctx: .demo(.regular, droids: ModeDroid.demo(count: 60))).frame(width: 420, height: 520).background(DS.bg) }
#Preview("Elevators · empty") { ElevatorsView(ctx: .demo(.regular, droids: [])).frame(width: 420, height: 520).background(DS.bg) }
#Preview("Elevators · regular · light") { ElevatorsView(ctx: .demo(.regular, palette: .light)).frame(width: 420, height: 520).background(DS.Palette.light.bg) }
