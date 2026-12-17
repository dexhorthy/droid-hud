#if os(macOS)
import DroidHUDCore
import SwiftUI

/// The menu bar popover: a pocket dashboard with what needs you first.
struct MenuPopoverView: View {
    @EnvironmentObject var store: HUDStore
    @State private var tab = Tab.droids
    @Namespace private var cards

    enum Tab: String, CaseIterable, Identifiable {
        case droids = "Droids", workstreams = "Workstreams", activity = "Activity"
        var id: String { rawValue }
    }

    var body: some View {
        let theme = store.theme
        let colors = ThemeColors(theme: theme)
        VStack(spacing: 0) {
            HUDHeader(onClose: { AppDelegate.shared?.closePopover() }, showFilter: .constant(false))
            HStack {
                Picker("", selection: $tab) {
                    ForEach(Tab.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 6)
            if !store.snapshot.sessions.isEmpty {
                ConnectionNoticeBar().padding(.horizontal, 10).padding(.bottom, 6)
            }
            if tab == .droids {
                TextField("Filter (is:running repo:web model:opus …)", text: $store.filterText)
                    .textFieldStyle(.roundedBorder)
                    .controlSize(.small)
                    .padding(.horizontal, 10)
                    .padding(.bottom, 6)
            }
            Group {
                switch tab {
                case .droids: ExpandedHUDList(namespace: cards)
                case .workstreams: WorkstreamsList(compact: true)
                case .activity: ActivityFeedList(limit: 60)
                }
            }
            .frame(maxHeight: .infinity)
            Divider()
            HStack(spacing: 10) {
                Button { AppDelegate.shared?.toggleHUD() } label: {
                    Label(store.settings.hudVisible ? "Hide HUD" : "Show HUD", systemImage: "rectangle.on.rectangle")
                }
                Button { AppDelegate.shared?.showDashboard() } label: { Label("Dashboard", systemImage: "gauge.with.dots.needle.67percent") }
                Spacer()
                Button { store.refresh() } label: { Image(systemName: "arrow.clockwise") }
                    .help("Refresh now")
                Button { AppDelegate.shared?.showSettings() } label: { Image(systemName: "gearshape") }
                    .help("Settings")
            }
            .buttonStyle(.borderless)
            .hudLabel(colors, size: 10)
            .padding(10)
        }
        .frame(width: 400, height: 560)
        .background(theme.isFlat ? colors.background : colors.background.opacity(0.4))
        .overlay(alignment: .bottom) {
            if let toast = store.toast { ToastView(toast: toast).padding(.bottom, 44) }
        }
        .hudTheme(theme)
        .hudVisuals()
        .preferredColorScheme(theme.prefersDark ? .dark : .light)
    }
}

/// Workstreams with their orchestrator and agents.
struct WorkstreamProgressBar: View {
    var progress: WorkstreamProgress
    @Environment(\.hudTheme) private var theme

    var body: some View {
        let colors = ThemeColors(theme: theme)
        GeometryReader { geo in
            HStack(spacing: 1) {
                segment(progress.finished, colors.state(.idle), geo.size.width)
                segment(progress.working, colors.state(.running), geo.size.width)
                segment(progress.waiting, colors.state(.needsInput), geo.size.width)
                Spacer(minLength: 0)
            }
        }
        .frame(height: 4)
        .background(colors.secondary.opacity(0.15), in: Capsule())
        .clipShape(Capsule())
        .help(progress.label)
    }

    private func segment(_ count: Int, _ color: Color, _ width: CGFloat) -> some View {
        let share = progress.total == 0 ? 0 : CGFloat(count) / CGFloat(progress.total)
        return Rectangle().fill(color).frame(width: width * share)
    }
}

struct WorkstreamsList: View {
    @EnvironmentObject var store: HUDStore
    var compact = false
    @Environment(\.hudTheme) private var theme
    @State private var collapsed: Set<String> = []

    var body: some View {
        let colors = ThemeColors(theme: theme)
        let progress = store.snapshot.workstreamProgress()
        let agents = store.snapshot.agentsByWorkstream()
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                if store.snapshot.workstreams.isEmpty {
                    SurfaceEmptyState(surface: .workstreams, hasContent: false, compact: compact)
                }
                ForEach(store.snapshot.workstreams) { ws in
                    VStack(alignment: .leading, spacing: 6) {
                        Button {
                            if collapsed.contains(ws.id) { collapsed.remove(ws.id) } else { collapsed.insert(ws.id) }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: collapsed.contains(ws.id) ? "chevron.right" : "chevron.down")
                                    .imageScale(.small).foregroundStyle(colors.secondary)
                                Image(systemName: "square.stack.3d.up.fill").foregroundStyle(colors.accent)
                                Text(ws.title).font(colors.font(.callout, weight: .bold)).foregroundStyle(colors.text).lineLimit(1)
                                if ws.needsInput {
                                    Chip(text: "\(max(ws.needsActionCount, 1)) waiting", systemImage: "hand.raised.fill", tint: colors.state(.needsInput))
                                }
                                Spacer()
                                Text((progress[ws.id] ?? WorkstreamProgress()).label).font(colors.font(.caption2)).foregroundStyle(colors.secondary)
                                RelativeText(date: ws.updatedAt).font(colors.font(.caption2)).foregroundStyle(colors.secondary)
                            }
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button("Open in Factory") { store.openInFactory(ws.id) }
                            Button("Filter to this workstream") { store.filterText = "ws:\(ws.id.prefix(8))" }
                        }
                        WorkstreamProgressBar(progress: progress[ws.id] ?? WorkstreamProgress()).padding(.leading, 22)
                        if let preview = ws.preview, !collapsed.contains(ws.id) {
                            Text(preview).font(colors.font(.caption)).foregroundStyle(colors.secondary).lineLimit(compact ? 2 : 4)
                                .padding(.leading, 22)
                        }
                        if !collapsed.contains(ws.id) {
                            ForEach(agents[ws.id] ?? []) { agent in
                                SessionCard(session: agent, compact: compact, isSelected: store.selectedSessionId == agent.id)
                                    .padding(.leading, 16)
                            }
                        }
                    }
                }
            }
            .padding(10)
        }
    }
}

struct ActivityFeedList: View {
    @EnvironmentObject var store: HUDStore
    var limit = 200
    @Environment(\.hudTheme) private var theme

    var body: some View {
        let colors = ThemeColors(theme: theme)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 8) {
                if store.feed.isEmpty {
                    SurfaceEmptyState(surface: .activity, hasContent: false, compact: limit < 200)
                }
                ForEach(store.feed.prefix(limit)) { e in
                    HStack(alignment: .top, spacing: 8) {
                        Image(systemName: icon(e.kind)).foregroundStyle(color(e.kind, colors)).frame(width: 16)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(e.kind.label).font(colors.font(.caption2, weight: .semibold)).foregroundStyle(color(e.kind, colors))
                            Text(e.title).font(colors.font(.caption)).foregroundStyle(colors.text).lineLimit(1)
                            if let d = e.detail { Text(d).font(colors.font(.caption2)).foregroundStyle(colors.secondary).lineLimit(2) }
                        }
                        Spacer()
                        RelativeText(date: e.date).font(colors.font(.caption2)).foregroundStyle(colors.secondary)
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { if let id = e.sessionId { AppDelegate.shared?.focusSession(id) } }
                }
            }
            .padding(10)
        }
    }

    func icon(_ k: HUDEventKind) -> String {
        switch k {
        case .sessionStarted: return "play.circle.fill"
        case .sessionFinished: return "checkmark.circle.fill"
        case .needsInput: return "hand.raised.fill"
        case .inputResolved: return "hand.thumbsup.fill"
        case .newSession: return "sparkles"
        case .newWorkstream: return "square.stack.3d.up.fill"
        case .automationSucceeded: return "clock.badge.checkmark"
        case .automationFailed: return "clock.badge.exclamationmark"
        case .computerOffline: return "desktopcomputer.trianglebadge.exclamationmark"
        case .computerOnline: return "desktopcomputer"
        case .connectionLost: return "wifi.slash"
        case .connectionRestored: return "wifi"
        case .droidStalled: return "hourglass"
        case .creditBudget: return "creditcard.trianglebadge.exclamationmark"
        case .pullRequestOpened: return "arrow.triangle.pull"
        case .waitingTooLong: return "bell.badge.fill"
        }
    }

    func color(_ k: HUDEventKind, _ c: ThemeColors) -> Color {
        switch k {
        case .needsInput, .waitingTooLong: return c.state(.needsInput)
        case .sessionFinished, .automationSucceeded, .connectionRestored, .computerOnline, .inputResolved, .pullRequestOpened: return c.state(.running)
        case .automationFailed, .computerOffline, .connectionLost, .droidStalled, .creditBudget: return c.danger
        default: return c.accent
        }
    }
}
#endif
