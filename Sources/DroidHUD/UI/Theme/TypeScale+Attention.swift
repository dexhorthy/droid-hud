#if os(macOS)
import DroidHUDCore
import SwiftUI

typealias TypeStep = DroidHUDCore.TypeStep

extension DS.Palette {
    /// The font for one step of the type scale in this theme's faces. Numerals use tabular digits.
    func font(_ step: TypeStep, weight: Font.Weight? = nil) -> Font {
        let size = CGFloat(step.size)
        switch step {
        case .label: return mono(size, weight: weight ?? .regular)
        case .body: return sans(size, weight: weight ?? .regular)
        case .title: return sans(size, weight: weight ?? .medium)
        case .numeral: return sans(size, weight: weight ?? .light).monospacedDigit()
        }
    }
}

extension View {
    /// Sets text in one step of the type scale: \`Text("Working").dsType(.label, p.text2, in: p)\`.
    /// \`.label\` is uppercased and tracked; the others keep the case they were written in.
    func dsType(_ step: TypeStep, _ color: Color, in p: DS.Palette, weight: Font.Weight? = nil) -> some View {
        font(p.font(step, weight: weight))
            .textCase(step.isUppercase ? .uppercase : nil)
            .tracking(CGFloat(step.tracking))
            .foregroundStyle(color)
    }
}

/// The one place every view shows what needs you. Lists put it at the top, maps as a callout over the
/// picture. When nothing is waiting it takes no space and draws nothing: no "0 need you", no empty box.
///
///     VStack(spacing: 0) { AttentionSlot(ctx: ctx); list }
///     ZStack(alignment: .bottom) { map; AttentionSlot(ctx: ctx, style: .callout).padding(8) }
struct AttentionSlot: View {
    enum Style {
        /// Full-width rows with a hairline under them, for the top of a list.
        case banner
        /// A floating card, for maps and canvases.
        case callout
    }

    let ctx: ModeContext
    var style: Style = .banner
    /// Rows shown before "+N more".
    var maxRows = 2

    var body: some View {
        let waiting = ModeAttention.waiting(ctx.droids)
        if !waiting.isEmpty {
            let p = ctx.palette
            let shown = waiting.prefix(maxRows)
            VStack(alignment: .leading, spacing: DS.Space.xs) {
                ForEach(shown) { d in
                    Button { ctx.open(d.id) } label: {
                        HStack(spacing: DS.Space.s) {
                            Circle().fill(p.accent).frame(width: 6, height: 6)
                            DroidTitle(d, ctx: ctx)
                            Spacer(minLength: DS.Space.xs)
                            Text("Needs you").dsType(.label, p.accent, in: p).lineLimit(1).fixedSize()
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
                if waiting.count > shown.count {
                    Text("+\(waiting.count - shown.count) more").dsType(.label, p.text2, in: p)
                        .padding(.leading, 6 + DS.Space.s)
                }
            }
            .padding(.horizontal, DS.Space.m)
            .padding(.vertical, DS.Space.s)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(background(p))
            .accessibilityElement(children: .contain)
            .accessibilityLabel("\(waiting.count) need\(waiting.count == 1 ? "s" : "") you")
        }
    }

    @ViewBuilder private func background(_ p: DS.Palette) -> some View {
        switch style {
        case .banner:
            p.surface.overlay(alignment: .bottom) { Rectangle().fill(p.line).frame(height: DS.Stroke.line) }
        case .callout:
            RoundedRectangle(cornerRadius: DS.Radius.lg).fill(p.surface)
                .overlay(RoundedRectangle(cornerRadius: DS.Radius.lg).strokeBorder(p.accent.opacity(0.6), lineWidth: DS.Stroke.line))
        }
    }
}

#Preview("Attention slot · real fleet") {
    let calm = ModeContext.demo(.regular, droids: ModeDroid.realFleet())
    let busy = ModeContext.demo(.regular, droids: ModeDroid.realFleet(waiting: true))
    return VStack(spacing: 12) {
        AttentionSlot(ctx: calm)
        AttentionSlot(ctx: busy)
        AttentionSlot(ctx: busy, style: .callout)
        Text("Working").dsType(.label, DS.textDim, in: .dark)
        Text("12").dsType(.numeral, DS.text, in: .dark)
    }
    .padding().frame(width: 296).background(DS.bg)
}
#endif
