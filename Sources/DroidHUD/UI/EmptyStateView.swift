#if os(macOS)
import AppKit
import DroidHUDCore
import SwiftUI

/// A whole-view empty or error state: what happened and one button to do about it.
struct EmptyStateView: View {
    var state: EmptyState
    var surface: HUDSurface
    var compact = false
    @EnvironmentObject var store: HUDStore
    @Environment(\.hudTheme) private var theme

    var body: some View {
        let colors = ThemeColors(theme: theme)
        VStack(spacing: compact ? 6 : 10) {
            if state.kind == .connecting {
                ProgressView().controlSize(.small)
            } else {
                Image(systemName: state.symbol)
                    .font(.system(size: compact ? 20 : 28, weight: .light))
                    .foregroundStyle(tint(colors))
            }
            Text(state.title)
                .font(colors.font(size: compact ? 13 : 16, weight: .medium))
                .foregroundStyle(colors.text)
                .accessibilityAddTraits(.isHeader)
            Text(state.message)
                .font(colors.font(size: compact ? 11 : 12))
                .foregroundStyle(colors.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: 360)
            if let label = state.actionLabel, let action = state.action {
                Button(label) { EmptyStateActions.perform(action, surface: surface, store: store) }
                    .buttonStyle(HUDButtonStyle(colors: colors, kind: state.tone == .neutral ? .primary : .secondary))
                    .padding(.top, 4)
            }
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(.vertical, compact ? 20 : 48)
        .padding(.horizontal, 16)
        .accessibilityElement(children: .contain)
    }

    private func tint(_ colors: ThemeColors) -> Color {
        switch state.tone {
        case .neutral: return colors.secondary
        case .warning: return colors.text
        case .error: return colors.danger
        }
    }
}

/// The empty state a surface should show right now, if any.
struct SurfaceEmptyState: View {
    var surface: HUDSurface
    var hasContent: Bool
    var filter = ""
    var compact = false
    @EnvironmentObject var store: HUDStore

    var body: some View {
        // Re-resolved every 15 seconds so "tries again in 2m" counts down.
        TimelineView(.periodic(from: .now, by: 15)) { ctx in
            if let state = EmptyState.resolve(surface, connection: store.connection, lastError: store.lastError,
                                              hasContent: hasContent, filter: filter, now: ctx.date) {
                EmptyStateView(state: state, surface: surface, compact: compact)
            }
        }
    }
}

/// A one-line banner over data that may be stale because the connection is in trouble.
struct ConnectionNoticeBar: View {
    var surface: HUDSurface = .droids
    @EnvironmentObject var store: HUDStore
    @Environment(\.hudTheme) private var theme

    var body: some View {
        let colors = ThemeColors(theme: theme)
        TimelineView(.periodic(from: .now, by: 15)) { ctx in
            if let notice = EmptyState.notice(connection: store.connection, lastError: store.lastError, now: ctx.date) {
                HStack(alignment: .top, spacing: 8) {
                    Image(systemName: notice.symbol)
                        .foregroundStyle(notice.tone == .error ? colors.danger : colors.text)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(notice.title).font(colors.font(size: 11, weight: .medium)).foregroundStyle(colors.text)
                        Text(notice.message).font(colors.font(size: 10)).foregroundStyle(colors.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 6)
                    if let label = notice.actionLabel, let action = notice.action {
                        Button(label) { EmptyStateActions.perform(action, surface: surface, store: store) }
                            .buttonStyle(HUDButtonStyle(colors: colors, kind: .secondary))
                    }
                }
                .padding(8)
                .background(colors.panel, in: RoundedRectangle(cornerRadius: theme.cornerRadius))
                .overlay(RoundedRectangle(cornerRadius: theme.cornerRadius)
                    .stroke(notice.tone == .error ? colors.danger.opacity(0.6) : colors.border, lineWidth: 1))
                .accessibilityElement(children: .contain)
            }
        }
    }
}

@MainActor
enum EmptyStateActions {
    static func perform(_ action: EmptyState.Action, surface: HUDSurface, store: HUDStore) {
        switch action {
        case .setUp, .replaceKey: AppDelegate.shared?.showOnboarding(at: .apiKey)
        case .retryNow: store.refresh()
        case .pollLessOften: store.pollLessOften()
        case .tryDemo: store.settings.demoMode = true
        case .clearFilter: store.filterText = ""
        case .openFactory:
            let web = store.activeProfile.webBaseURL
            let url: URL?
            switch surface {
            case .computers: url = FactoryLinks.computers(webBase: web)
            default: url = URL(string: web)
            }
            if let url { NSWorkspace.shared.open(url) }
        }
    }
}
#endif
