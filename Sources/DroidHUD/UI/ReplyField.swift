#if os(macOS)
import DroidHUDCore
import SwiftUI

/// Inline message box. Return sends; Escape cancels.
struct ReplyField: View {
    @EnvironmentObject var store: HUDStore
    var sessionId: String
    var placeholder = "Reply…"
    var onDone: (() -> Void)?
    @State private var text = ""
    @State private var sending = false
    @FocusState private var focused: Bool
    @Environment(\.hudTheme) private var theme

    static let quickReplies = ["Looks good, continue.", "Please open a PR.", "Run the tests first.", "Stop and summarize where you are."]

    var body: some View {
        let colors = ThemeColors(theme: theme)
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                TextField(placeholder, text: $text, axis: .vertical)
                    .textFieldStyle(.plain)
                    .lineLimit(1...4)
                    .focused($focused)
                    .onSubmit(send)
                    .onExitCommand { onDone?() }
                    .padding(6)
                    .background(colors.background.opacity(0.6), in: RoundedRectangle(cornerRadius: min(6, theme.cornerRadius)))
                    .overlay(RoundedRectangle(cornerRadius: min(6, theme.cornerRadius)).stroke(colors.border, lineWidth: theme.isFlat ? 1 : 0))
                Button(action: send) {
                    Image(systemName: sending ? "hourglass" : "paperplane.fill")
                }
                .buttonStyle(HUDButtonStyle(colors: colors))
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || sending)
                .keyboardShortcut(.return, modifiers: .command)
            }
            // Scrolls instead of widening the window: four chips need ~560pt, wider than the detail pane.
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(Self.quickReplies, id: \.self) { q in
                    Button(q) { text = q; send() }
                        .buttonStyle(.plain)
                        .font(colors.font(.caption2))
                        .foregroundStyle(colors.secondary)
                        .padding(.horizontal, 5).padding(.vertical, 2)
                        .background(colors.secondary.opacity(0.12), in: RoundedRectangle(cornerRadius: theme.isFlat ? 3 : 8))
                        .lineLimit(1)
                    }
                }
            }
        }
        .onAppear { focused = true }
    }

    private func send() {
        let message = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !message.isEmpty, !sending else { return }
        sending = true
        Task {
            if await store.reply(to: sessionId, text: message) { text = ""; onDone?() }
            sending = false
        }
    }
}
#endif
