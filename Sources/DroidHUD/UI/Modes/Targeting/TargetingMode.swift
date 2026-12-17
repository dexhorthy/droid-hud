import DroidHUDCore
import SwiftUI

enum TargetingMode {
    static let descriptor = ModeDescriptor(
        id: "targeting", name: "Targeting", blurb: "A crosshair locks onto the droid that most needs you.",
        symbol: "scope", category: .game, sizes: Set(HUDSizeClass.allCases),
        make: { AnyView(TargetingView(ctx: $0)) })
}

struct TargetingView: View {
    @Environment(\.modePalette) private var pal
    let ctx: ModeContext
    @State private var offset = 0
    @State private var hovered: String?

    private var queue: [String] {
        TargetingLayout.priority(ctx.droids.map { TargetingCandidate(id: $0.id, status: $0.status, age: age($0)) })
    }

    private func age(_ d: ModeDroid) -> TimeInterval? {
        (d.lastActivity ?? d.startedAt).map { ctx.now.timeIntervalSince($0) }
    }

    private var byId: [String: ModeDroid] { Dictionary(ctx.droids.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }) }

    var body: some View {
        let q = queue
        let locked = TargetingLayout.lock(q, offset: offset)
        let target = locked.flatMap { byId[$0] }
        Group {
            switch ctx.sizeClass {
            case .strip:
                HStack(spacing: DS.space(3)) {
                    TargetingLockCard(ctx: ctx, droid: target, age: target.flatMap(age), rank: rank(q, locked), total: q.count,
                                      compact: true, onNext: next)
                        .frame(width: 300)
                    vline
                    TargetingStrip(ctx: ctx, queue: q, locked: locked, byId: byId, hovered: $hovered)
                }
                .padding(.horizontal, DS.space(3))
            case .column:
                VStack(spacing: 0) {
                    field(q, locked).frame(height: min(ctx.size.width, ctx.size.height * 0.4))
                    hline
                    TargetingLockCard(ctx: ctx, droid: target, age: target.flatMap(age), rank: rank(q, locked), total: q.count,
                                      compact: false, onNext: next).padding(DS.space(3))
                    hline
                    TargetingQueue(ctx: ctx, queue: q, locked: locked, byId: byId, ages: age, hovered: $hovered)
                }
            case .compact:
                VStack(spacing: 0) {
                    field(q, locked)
                    hline
                    TargetingLockCard(ctx: ctx, droid: target, age: target.flatMap(age), rank: rank(q, locked), total: q.count,
                                      compact: true, onNext: next)
                        .padding(.horizontal, DS.space(2)).padding(.vertical, DS.space(1))
                }
            case .regular:
                VStack(spacing: 0) {
                    field(q, locked)
                    hline
                    TargetingLockCard(ctx: ctx, droid: target, age: target.flatMap(age), rank: rank(q, locked), total: q.count,
                                      compact: false, onNext: next).padding(DS.space(3))
                }
            case .large:
                HStack(spacing: 0) {
                    field(q, locked)
                    vline
                    VStack(spacing: 0) {
                        TargetingLockCard(ctx: ctx, droid: target, age: target.flatMap(age), rank: rank(q, locked), total: q.count,
                                          compact: false, onNext: next).padding(DS.space(3))
                        hline
                        TargetingQueue(ctx: ctx, queue: q, locked: locked, byId: byId, ages: age, hovered: $hovered)
                    }
                    .frame(width: 260)
                }
            }
        }
        .frame(width: ctx.size.width, height: ctx.size.height)
        .background(pal.bg)
    }

    private func rank(_ q: [String], _ id: String?) -> Int { id.flatMap { q.firstIndex(of: $0) }.map { $0 + 1 } ?? 0 }
    private func next() { offset += 1 }

    private var hline: some View { Rectangle().fill(pal.line).frame(height: DS.hairline) }
    private var vline: some View {
        Rectangle().fill(pal.line).frame(width: DS.hairline).padding(.vertical, ctx.sizeClass == .strip ? DS.space(2) : 0)
    }

    private func field(_ q: [String], _ locked: String?) -> some View {
        TargetingField(ctx: ctx, queue: q, locked: locked, byId: byId, ages: age, hovered: $hovered)
    }
}

// MARK: - Marks

enum TargetingGlyph {
    static func draw(_ s: ModeStatus, at p: CGPoint, size r: CGFloat, in g: GraphicsContext, palette pal: DS.Palette) {
        let c = pal.status(s)
        let box = CGRect(x: p.x - r, y: p.y - r, width: r * 2, height: r * 2)
        switch s {
        case .working: g.fill(Path(ellipseIn: box), with: .color(c))
        case .waiting:
            g.fill(Path(ellipseIn: box), with: .color(c))
            g.stroke(Path(ellipseIn: box.insetBy(dx: -r * 0.7, dy: -r * 0.7)), with: .color(c), lineWidth: DS.Stroke.line)
        case .idle: g.stroke(Path(ellipseIn: box.insetBy(dx: 0.5, dy: 0.5)), with: .color(c), lineWidth: DS.Stroke.line)
        case .error: g.stroke(Path(box.insetBy(dx: 0.5, dy: 0.5)), with: .color(c), lineWidth: DS.Stroke.line)
        case .done:
            var check = Path()
            check.move(to: CGPoint(x: box.minX, y: box.midY))
            check.addLine(to: CGPoint(x: box.minX + r * 0.8, y: box.maxY - r * 0.3))
            check.addLine(to: CGPoint(x: box.maxX, y: box.minY + r * 0.3))
            g.stroke(check, with: .color(c), style: StrokeStyle(lineWidth: DS.Stroke.line, lineCap: .round, lineJoin: .round))
        }
    }

    /// Four corner brackets around a square of half-size `r`.
    static func brackets(at p: CGPoint, r: CGFloat, arm: CGFloat) -> Path {
        var b = Path()
        for (sx, sy) in [(-1.0, -1.0), (1.0, -1.0), (1.0, 1.0), (-1.0, 1.0)] {
            let corner = CGPoint(x: p.x + CGFloat(sx) * r, y: p.y + CGFloat(sy) * r)
            b.move(to: CGPoint(x: corner.x - CGFloat(sx) * arm, y: corner.y))
            b.addLine(to: corner)
            b.addLine(to: CGPoint(x: corner.x, y: corner.y - CGFloat(sy) * arm))
        }
        return b
    }
}

/// The crosshair: a ring, four ticks with a gap at the centre, and corner brackets.
struct TargetingReticle: Shape {
    var radius: CGFloat
    func path(in rect: CGRect) -> Path {
        let c = CGPoint(x: rect.midX, y: rect.midY)
        var p = Path(ellipseIn: CGRect(x: c.x - radius, y: c.y - radius, width: radius * 2, height: radius * 2))
        let gap = radius * 0.35, out = radius * 1.35
        for (dx, dy) in [(1.0, 0.0), (-1.0, 0.0), (0.0, 1.0), (0.0, -1.0)] {
            p.move(to: CGPoint(x: c.x + CGFloat(dx) * gap, y: c.y + CGFloat(dy) * gap))
            p.addLine(to: CGPoint(x: c.x + CGFloat(dx) * out, y: c.y + CGFloat(dy) * out))
        }
        return p
    }
}

// MARK: - Field

struct TargetingField: View {
    @Environment(\.modePalette) private var pal
    let ctx: ModeContext
    let queue: [String]
    let locked: String?
    let byId: [String: ModeDroid]
    let ages: (ModeDroid) -> TimeInterval?
    @Binding var hovered: String?
    @State private var acquire: CGFloat = 1

    var body: some View {
        GeometryReader { geo in
            let inset: CGFloat = ctx.sizeClass == .compact ? 18 : 32
            let area = CGRect(origin: .zero, size: geo.size).insetBy(dx: inset, dy: inset)
            let pts = TargetingLayout.positions(queue, in: area)
            let r = TargetingLayout.reticleRadius(for: geo.size)
            let lockPoint = locked.flatMap { pts[$0] } ?? CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)
            let tracked = Set(queue.prefix(while: { byId[$0].map { $0.status == .waiting || $0.status == .error } ?? false }))
            ZStack(alignment: .topLeading) {
                DSDotGrid(color: pal.faint)
                Canvas { g, size in
                    // Range lines through the lock, edge to edge.
                    var axes = Path()
                    axes.move(to: CGPoint(x: 0, y: lockPoint.y)); axes.addLine(to: CGPoint(x: size.width, y: lockPoint.y))
                    axes.move(to: CGPoint(x: lockPoint.x, y: 0)); axes.addLine(to: CGPoint(x: lockPoint.x, y: size.height))
                    g.stroke(axes, with: .color(pal.line), lineWidth: DS.Stroke.hairline)
                    if ctx.sizeClass != .compact {
                        g.draw(Text(String(format: "X %03d", Int(lockPoint.x))).font(pal.mono(9)).foregroundColor(pal.faint),
                               at: CGPoint(x: lockPoint.x + 4, y: 4), anchor: .topLeading)
                        g.draw(Text(String(format: "Y %03d", Int(lockPoint.y))).font(pal.mono(9)).foregroundColor(pal.faint),
                               at: CGPoint(x: 4, y: lockPoint.y - 3), anchor: .bottomLeading)
                    }
                    let dense = queue.count > 24
                    for id in queue {
                        guard let d = byId[id], let p = pts[id] else { continue }
                        TargetingGlyph.draw(d.status, at: p, size: dense ? 2.5 : 3.5, in: g, palette: pal)
                        if tracked.contains(id) && id != locked {
                            g.stroke(TargetingGlyph.brackets(at: p, r: 9, arm: 3), with: .color(pal.text2), lineWidth: DS.Stroke.line)
                        }
                        if id == hovered && id != locked {
                            g.stroke(Path(ellipseIn: CGRect(x: p.x - 8, y: p.y - 8, width: 16, height: 16)),
                                     with: .color(pal.text), lineWidth: DS.Stroke.emphasis)
                        }
                    }
                    if let h = hovered, h != locked, let d = byId[h], let p = pts[h] {
                        g.draw(Text("\(d.title) · \(d.status.label)").font(pal.mono(9)).foregroundColor(pal.text),
                               at: CGPoint(x: p.x + 12, y: p.y), anchor: .leading)
                    }
                }
                if let id = locked, let d = byId[id] {
                    let colour = d.status == .waiting ? pal.accent : pal.text
                    ZStack {
                        TargetingReticle(radius: r).stroke(colour, lineWidth: DS.Stroke.line)
                        Path { p in p.addPath(TargetingGlyph.brackets(at: CGPoint(x: r * 1.6, y: r * 1.6), r: r * 0.75 * acquire, arm: r * 0.3)) }
                            .stroke(colour, lineWidth: DS.Stroke.emphasis)
                    }
                    .frame(width: r * 3.2, height: r * 3.2)
                    .position(lockPoint)
                    .allowsHitTesting(false)
                    if ctx.sizeClass != .compact {
                        Text("\(targetTag(id)) · \(TargetingLayout.ageLabel(ages(d)))")
                            .font(pal.mono(9)).foregroundStyle(colour).fixedSize()
                            .position(x: min(lockPoint.x + r + 44, geo.size.width - 44), y: max(lockPoint.y - r - 6, 8))
                            .allowsHitTesting(false)
                    }
                }
                if queue.isEmpty {
                    Text("No targets").dsLabel(pal.text2, in: pal).frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .animation(ctx.reduceMotion ? nil : DS.Motion.slow, value: locked)
            .contentShape(Rectangle())
            .onContinuousHover { phase in
                switch phase {
                case .active(let p): hovered = TargetingLayout.hitTest(pts, at: p, tolerance: 10)
                case .ended: hovered = nil
                }
            }
            .gesture(SpatialTapGesture().onEnded { v in
                if let id = TargetingLayout.hitTest(pts, at: v.location, tolerance: 10) { ctx.open(id) }
            })
            .help(hovered.flatMap { byId[$0] }.map { "\($0.title) · \($0.status.label)" } ?? "")
            .onChange(of: locked) { _, _ in
                // One bracket contraction per new lock; nothing loops.
                guard !ctx.reduceMotion else { return }
                acquire = 1.6
                withAnimation(DS.Motion.slow) { acquire = 1 }
            }
        }
        .clipped()
    }
}

func targetTag(_ id: String) -> String {
    "TGT-" + String((id.split(separator: "-").last.map(String.init) ?? id).suffix(3)).uppercased()
}

// MARK: - Lock card

struct TargetingLockCard: View {
    @Environment(\.modePalette) private var pal
    let ctx: ModeContext
    let droid: ModeDroid?
    let age: TimeInterval?
    let rank: Int
    let total: Int
    let compact: Bool
    let onNext: () -> Void

    var body: some View {
        if let d = droid {
            let colour = d.status == .waiting ? pal.accent : pal.text2
            HStack(alignment: compact ? .center : .top, spacing: DS.space(2)) {
                VStack(alignment: .leading, spacing: compact ? 1 : DS.space(1)) {
                    HStack(spacing: DS.space(2)) {
                        Text(compact ? "Lock" : "Target locked").dsLabel(colour, size: 9, in: pal)
                        Text("\(rank)/\(total)").font(pal.mono(9)).monospacedDigit().foregroundStyle(pal.faint)
                    }
                    Text(d.title).font(compact ? pal.sans(11) : pal.sans(13, weight: .medium)).foregroundStyle(pal.text)
                        .lineLimit(compact ? 1 : 2).truncationMode(.tail)
                    if !compact {
                        ViewThatFits(in: .horizontal) {
                            HStack(spacing: DS.space(3)) {
                                field("ID", targetTag(d.id))
                                field("State", d.status.label)
                                field("Quiet", TargetingLayout.ageLabel(age))
                            }
                            HStack(spacing: DS.space(3)) {
                                field("ID", targetTag(d.id))
                                field("Quiet", TargetingLayout.ageLabel(age))
                            }
                        }
                        if let ws = d.workstream { field("WS", ws) }
                        HStack(spacing: DS.space(1)) {
                            button("Open →", primary: true) { ctx.open(d.id) }
                            if total > 1 { button("Next ⇥", primary: false, action: onNext) }
                        }
                        .padding(.top, DS.space(1))
                    }
                }
                Spacer(minLength: 0)
                if compact {
                    button("Open →", primary: true) { ctx.open(d.id) }
                    if total > 1 { button("⇥", primary: false, action: onNext) }
                }
            }
        } else {
            Text("No targets").dsLabel(pal.text2, in: pal).frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func field(_ k: String, _ v: String) -> some View {
        HStack(spacing: DS.space(1)) {
            Text(k).dsLabel(pal.faint, size: 9, in: pal)
            Text(v).font(pal.mono(9)).foregroundStyle(pal.text).lineLimit(1)
        }
        .fixedSize()
    }

    private func button(_ title: String, primary: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).font(pal.mono(10)).textCase(.uppercase).tracking(1.2)
                .foregroundStyle(primary ? pal.bg : pal.text)
                .padding(.horizontal, DS.space(2)).frame(height: 22)
                .background(primary ? pal.text : pal.surface, in: RoundedRectangle(cornerRadius: DS.Radius.md))
                .overlay(RoundedRectangle(cornerRadius: DS.Radius.md).strokeBorder(primary ? .clear : pal.line, lineWidth: DS.Stroke.line))
                .fixedSize()
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Queue

struct TargetingQueue: View {
    @Environment(\.modePalette) private var pal
    let ctx: ModeContext
    let queue: [String]
    let locked: String?
    let byId: [String: ModeDroid]
    let ages: (ModeDroid) -> TimeInterval?
    @Binding var hovered: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("Target queue").dsLabel(pal.faint, size: 9, in: pal).padding(.horizontal, DS.space(3)).padding(.top, DS.space(2))
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(Array(queue.enumerated()), id: \.element) { i, id in
                        if let d = byId[id] {
                            Button { ctx.open(id) } label: {
                                HStack(spacing: DS.space(2)) {
                                    Text(String(format: "%02d", i + 1)).font(pal.mono(9)).monospacedDigit()
                                        .foregroundStyle(id == locked ? pal.text : pal.faint)
                                    Canvas { g, s in TargetingGlyph.draw(d.status, at: CGPoint(x: s.width / 2, y: s.height / 2), size: 3, in: g, palette: pal) }
                                        .frame(width: 12, height: 12)
                                    Text(d.title).font(pal.sans(11)).foregroundStyle(pal.text).lineLimit(1).truncationMode(.tail)
                                    Spacer(minLength: DS.space(1))
                                    Text(TargetingLayout.ageLabel(ages(d))).font(pal.mono(9)).monospacedDigit()
                                        .foregroundStyle(d.status == .waiting ? pal.accent : pal.text2)
                                }
                                .padding(.horizontal, DS.space(2))
                                .frame(height: 24)
                                .background(id == locked || id == hovered ? pal.hover : .clear, in: RoundedRectangle(cornerRadius: DS.Radius.md))
                                .overlay(id == locked ? RoundedRectangle(cornerRadius: DS.Radius.md).strokeBorder(pal.line, lineWidth: DS.Stroke.line) : nil)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .onHover { hovered = $0 ? id : (hovered == id ? nil : hovered) }
                            .help("\(d.title) · \(d.status.label)")
                        }
                    }
                }
                .padding(DS.space(1))
            }
        }
    }
}

// MARK: - Strip

struct TargetingStrip: View {
    @Environment(\.modePalette) private var pal
    let ctx: ModeContext
    let queue: [String]
    let locked: String?
    let byId: [String: ModeDroid]
    @Binding var hovered: String?

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: DS.space(2)) {
                ForEach(queue, id: \.self) { id in
                    if let d = byId[id] {
                        Button { ctx.open(id) } label: {
                            HStack(spacing: DS.space(1) + 2) {
                                Canvas { g, s in
                                    let c = CGPoint(x: s.width / 2, y: s.height / 2)
                                    TargetingGlyph.draw(d.status, at: c, size: 3, in: g, palette: pal)
                                    if id == locked {
                                        g.stroke(TargetingGlyph.brackets(at: c, r: 7, arm: 3),
                                                 with: .color(d.status == .waiting ? pal.accent : pal.text), lineWidth: DS.Stroke.emphasis)
                                    }
                                }
                                .frame(width: 18, height: 18)
                                Text(d.title).font(pal.sans(11)).foregroundStyle(id == locked ? pal.text : pal.text2)
                                    .lineLimit(1).frame(maxWidth: 140, alignment: .leading)
                            }
                            .padding(.horizontal, DS.space(1))
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .help("\(d.title) · \(d.status.label)")
                    }
                }
            }
        }
    }
}

#Preview("Targeting · strip") { TargetingView(ctx: .demo(.strip)).frame(width: 900, height: 60) }
#Preview("Targeting · column") { TargetingView(ctx: .demo(.column)).frame(width: 220, height: 700) }
#Preview("Targeting · compact") { TargetingView(ctx: .demo(.compact)).frame(width: 240, height: 240) }
#Preview("Targeting · regular") { TargetingView(ctx: .demo(.regular)).frame(width: 420, height: 520) }
#Preview("Targeting · large") { TargetingView(ctx: .demo(.large)).frame(width: 800, height: 600) }
#Preview("Targeting · 60") { TargetingView(ctx: .demo(.large, droids: ModeDroid.demo(count: 60))).frame(width: 800, height: 600) }
#Preview("Targeting · empty") { TargetingView(ctx: .demo(.regular, droids: [])).frame(width: 420, height: 520) }
