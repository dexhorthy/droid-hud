import AppKit
import DroidHUDCore
import SwiftUI

enum StripMode {
    static let descriptor = ModeDescriptor(
        id: "strip", name: "Strip", blurb: "Counts and a chip per droid on one line.", symbol: "rectangle.split.3x1",
        category: .classic, sizes: [.strip, .column, .compact],
        make: { AnyView(StripModeView(ctx: $0)) })
}

struct StripModeView: View {
    let ctx: ModeContext

    private var sorted: [ModeDroid] {
        ctx.droids.enumerated()
            .sorted { ($0.element.status.urgency, $0.offset) < ($1.element.status.urgency, $1.offset) }
            .map(\.element)
    }

    var body: some View {
        if ctx.sizeClass == .strip {
            HStack(spacing: DS.space(3)) {
                counts
                Rectangle().fill(DS.line).frame(width: DS.hairline).padding(.vertical, DS.space(2))
                if ctx.droids.isEmpty {
                    Text("No droids").dsLabel(DS.textDim)
                    Spacer(minLength: 0)
                } else {
                    GeometryReader { geo in
                        let shown = fittingChips(in: geo.size.width)
                        HStack(spacing: DS.space(2)) {
                            ForEach(sorted.prefix(shown)) { chip($0) }
                            if shown < sorted.count { overflow(sorted.count - shown) }
                        }
                        .frame(maxHeight: .infinity)
                    }
                }
            }
            .padding(.horizontal, DS.space(3))
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            VStack(alignment: .leading, spacing: DS.space(2)) {
                counts
                Rectangle().fill(DS.line).frame(height: DS.hairline)
                if ctx.droids.isEmpty {
                    Text("No droids").dsLabel(DS.textDim)
                } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: DS.space(1)) { ForEach(sorted) { chip($0) } }
                    }
                }
                Spacer(minLength: 0)
            }
            .padding(DS.space(3))
        }
    }

    private var counts: some View {
        HStack(spacing: DS.space(3)) {
            ForEach([ModeStatus.waiting, .working, .error, .idle], id: \.self) { s in
                let n = ctx.droids.filter { $0.status == s }.count
                HStack(spacing: DS.space(1)) {
                    Circle().fill(DS.status(s)).frame(width: 6, height: 6)
                    Text("\(n)").font(DS.mono(12)).monospacedDigit()
                        .foregroundStyle(n > 0 ? (s == .waiting ? DS.accent : DS.text) : DS.textFaint)
                }
                .help("\(n) \(s.label.lowercased())")
            }
        }
        .fixedSize()
    }

    private static let chipFont = NSFont(name: "Geist-Regular", size: 11) ?? .systemFont(ofSize: 11)
    private static let badgeFont = NSFont(name: "GeistMono-Regular", size: 11) ?? .monospacedSystemFont(ofSize: 11, weight: .regular)

    private static func textWidth(_ s: String, _ font: NSFont) -> Double {
        Double(ceil((s as NSString).size(withAttributes: [.font: font]).width))
    }

    /// Chip width: padding, dot, gap, and the title capped at the strip's max title width. 2pt slack covers rounding.
    private static func chipWidth(_ d: ModeDroid) -> Double {
        DS.space(2) * 2 + 6 + DS.space(1) + 2 + min(180, textWidth(d.title, chipFont)) + 2
    }

    private static func overflowWidth(_ n: Int) -> Double { DS.space(2) * 2 + textWidth("+\(n)", badgeFont) + 2 }

    /// How many chips fit on the line, leaving room for a "+N" badge when some don't.
    private func fittingChips(in width: CGFloat) -> Int {
        let list = sorted
        return StripLayout.fitCount(widths: list.map(Self.chipWidth), available: Double(width),
                                    spacing: DS.space(2), overflowWidth: Self.overflowWidth(list.count))
    }

    private func overflow(_ n: Int) -> some View {
        Text("+\(n)").font(DS.mono(11)).monospacedDigit().foregroundStyle(DS.textDim)
            .lineLimit(1).fixedSize()
            .padding(.horizontal, DS.space(2))
            .padding(.vertical, DS.space(1))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.sm).strokeBorder(DS.line, lineWidth: DS.hairline))
            .help(sorted.suffix(n).map(\.title).joined(separator: "\n"))
    }

    private func chip(_ d: ModeDroid) -> some View {
        Button { ctx.open(d.id) } label: {
            HStack(spacing: DS.space(1) + 2) {
                Circle().fill(DS.status(d.status)).frame(width: 6, height: 6)
                Text(d.title).font(DS.sans(11)).foregroundStyle(d.status == .done ? DS.textDim : DS.text)
                    .lineLimit(1).truncationMode(.tail)
                    .frame(maxWidth: ctx.sizeClass == .strip ? 180 : .infinity, alignment: .leading)
            }
            .padding(.horizontal, DS.space(2))
            .padding(.vertical, DS.space(1))
            .background(DS.surface, in: RoundedRectangle(cornerRadius: DS.Radius.sm))
            .overlay(RoundedRectangle(cornerRadius: DS.Radius.sm)
                .strokeBorder(d.status == .waiting ? DS.accent : DS.line, lineWidth: DS.hairline))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize(horizontal: ctx.sizeClass == .strip, vertical: true)
        .help("\(d.title) · \(d.status.label)")
    }
}

#Preview("Strip · strip") { StripModeView(ctx: .demo(.strip)).frame(width: 900, height: 60).background(DS.bg) }
#Preview("Strip · column") { StripModeView(ctx: .demo(.column)).frame(width: 220, height: 700).background(DS.bg) }
#Preview("Strip · compact") { StripModeView(ctx: .demo(.compact)).frame(width: 240, height: 240).background(DS.bg) }
