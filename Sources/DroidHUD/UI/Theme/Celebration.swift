#if os(macOS)
import DroidHUDCore
import SwiftUI

/// Shown over a session card when its droid finishes or opens a pull request: a small "Done" or
/// "PR opened" label with a check that fades in over 200ms. No burst, pop or confetti.
struct CardCelebration: View {
    var celebration: Celebration
    @Environment(\.hudTheme) private var theme
    @State private var shown = false

    var body: some View {
        let colors = ThemeColors(theme: theme)
        ZStack(alignment: .topTrailing) {
            Color.clear
            Label(celebration.kind == .pullRequest ? "PR opened" : "Done",
                  systemImage: celebration.kind == .pullRequest ? "arrow.triangle.pull" : "checkmark")
                .hudLabel(colors, size: 9)
                .padding(.horizontal, 6).padding(.vertical, 2)
                .background(colors.panel, in: RoundedRectangle(cornerRadius: 3))
                .overlay(RoundedRectangle(cornerRadius: 3).strokeBorder(colors.border, lineWidth: 1))
                .foregroundStyle(colors.secondary)
                .opacity(shown ? 1 : 0)
                .offset(x: -10, y: -9)
        }
        .allowsHitTesting(false)
        .onAppear { withAnimation(.easeOut(duration: 0.2)) { shown = true } }
        .accessibilityElement()
        .accessibilityLabel(celebration.kind == .pullRequest ? "\(celebration.title) opened a pull request" : "\(celebration.title) finished")
    }
}

/// The all-clear moment draws nothing: the HUD's own empty state says everything is done.
struct AllClearConfetti: View {
    var body: some View { EmptyView() }
}
#endif
