#if os(macOS)
import DroidHUDCore
import SwiftUI

/// Read-only workspace overview: plan usage windows, agent readiness, wikis and environments.
/// Loads on appear and on demand; it never polls.
struct WorkspaceView: View {
    @EnvironmentObject var store: HUDStore
    @Environment(\.hudTheme) private var theme
    @State private var overview: WorkspaceOverview?
    @State private var loading = false
    @State private var notConnected = false

    var body: some View {
        let colors = ThemeColors(theme: theme)
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header(colors)
                if let overview {
                    card("Usage") {
                        WorkspaceLoadView(load: overview.usage, resource: "usage limits") { usage in
                            UsageSection(usage: usage, fetchedAt: overview.loadedAt)
                        }
                    }
                    HStack(alignment: .top, spacing: 16) {
                        card("Agent readiness") {
                            WorkspaceLoadView(load: overview.readiness, resource: "readiness reports") { ReadinessSection(reports: $0) }
                        }
                        card("Wiki") {
                            WorkspaceLoadView(load: overview.wikis, resource: "wikis") { WikiSection(runs: $0) }
                        }
                    }
                    card("Environments") {
                        WorkspaceLoadView(load: overview.environments, resource: "environments") { EnvironmentsSection(envs: $0) }
                    }
                } else if notConnected {
                    Text("Not connected. Add an API key in Settings to see usage, readiness, wikis and environments.")
                        .font(colors.font(.callout)).foregroundStyle(colors.secondary).padding()
                } else {
                    ProgressView().controlSize(.small).frame(maxWidth: .infinity).padding(40)
                }
            }
            .padding(20)
        }
                // Reload when the account behind the client changes (demo toggle, profile switch).
        .task(id: "\(store.settings.demoMode)-\(store.activeProfile.id)") { await load() }
    }

    private func header(_ colors: ThemeColors) -> some View {
        HStack(spacing: 8) {
            Text("Workspace").font(colors.font(.title2, weight: .semibold)).foregroundStyle(colors.text)
            if store.settings.demoMode { Chip(text: "demo") }
            Spacer()
            if loading {
                ProgressView().controlSize(.small)
            } else if let overview {
                HStack(spacing: 3) {
                    Text("updated")
                    RelativeText(date: overview.loadedAt)
                }
                .font(colors.font(.caption)).foregroundStyle(colors.secondary)
            }
            Button { Task { await load() } } label: { Label("Refresh", systemImage: "arrow.clockwise") }
                .buttonStyle(HUDButtonStyle(colors: colors, kind: .secondary))
                .disabled(loading)
                .help("Reload usage, readiness reports, wikis and environments")
        }
    }

    @MainActor private func load() async {
        guard !loading else { return }
        loading = true
        defer { loading = false }
        if let result = await store.loadWorkspace() {
            overview = result
            notConnected = false
        } else {
            overview = nil
            notConnected = true
        }
    }

    @ViewBuilder private func card<C: View>(_ title: String, @ViewBuilder content: () -> C) -> some View {
        let colors = ThemeColors(theme: theme)
        VStack(alignment: .leading, spacing: 10) {
            if theme.usesUppercaseLabels {
                Text(title).hudLabel(colors).foregroundStyle(colors.secondary)
            } else {
                Text(title).font(colors.font(.headline)).foregroundStyle(colors.text)
            }
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(colors.panel, in: RoundedRectangle(cornerRadius: theme.cornerRadius))
        .overlay(RoundedRectangle(cornerRadius: theme.cornerRadius).stroke(colors.border, lineWidth: theme.isFlat ? 1 : 0))
    }
}

/// Shows a card's content, or one quiet line saying why it couldn't load.
private struct WorkspaceLoadView<Value: Sendable, Content: View>: View {
    var load: WorkspaceLoad<Value>
    /// Plural noun for "This key can't read …".
    var resource: String
    @ViewBuilder var content: (Value) -> Content
    @Environment(\.hudTheme) private var theme

    var body: some View {
        let colors = ThemeColors(theme: theme)
        switch load {
        case .loaded(let value):
            content(value)
        case .failed(let error):
            Label(load.errorMessage(resource: resource) ?? error.description,
                  systemImage: load.isForbidden ? "lock" : "exclamationmark.triangle")
                .font(colors.font(.caption))
                .foregroundStyle(load.isForbidden ? colors.secondary : colors.danger)
                .lineLimit(3)
        }
    }
}

private struct EmptyNote: View {
    var text: String
    @Environment(\.hudTheme) private var theme

    var body: some View {
        let colors = ThemeColors(theme: theme)
        Text(text).font(colors.font(.caption)).foregroundStyle(colors.secondary)
    }
}

// MARK: Usage

private struct UsageSection: View {
    var usage: WorkspaceUsage
    var fetchedAt: Date
    @Environment(\.hudTheme) private var theme

    var body: some View {
        let colors = ThemeColors(theme: theme)
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Text("Plan").hudLabel(colors).foregroundStyle(colors.secondary)
                if usage.limits.hasActiveSubscription == true {
                    Chip(text: "active", tint: theme.isFlat ? nil : colors.state(.running))
                } else {
                    Chip(text: "no active subscription", tint: theme.isFlat ? colors.danger : colors.state(.needsInput))
                }
                if let overage = usage.limits.overagePreference {
                    Text("overage: \(overage)").font(colors.font(.caption)).foregroundStyle(colors.secondary)
                }
            }
            if let limits = usage.limits.limits {
                // Recomputed every minute so "resets in" counts down without refetching.
                TimelineView(.periodic(from: .now, by: 60)) { ctx in
                    HStack(alignment: .top, spacing: 24) {
                        TierMeters(name: "Standard", windows: limits.standard, now: ctx.date, fetchedAt: fetchedAt)
                        TierMeters(name: "Core", windows: limits.core, now: ctx.date, fetchedAt: fetchedAt)
                    }
                }
            } else {
                EmptyNote(text: "This plan doesn't report rolling usage windows.")
            }
            tokens(colors)
        }
    }

    @ViewBuilder private func tokens(_ colors: ThemeColors) -> some View {
        if let analytics = usage.tokens.value {
            if analytics.data.isEmpty {
                EmptyNote(text: "No token usage in the last 7 days.")
            } else {
                HStack(spacing: 8) {
                    Text("Credits, last 7 days").hudLabel(colors).foregroundStyle(colors.secondary)
                    Text(HUDFormat.credits(analytics.totalBillable)).font(colors.font(.callout, weight: .semibold))
                        .foregroundStyle(colors.text)
                    SparklineView(values: analytics.chronological.map { $0.billableTokens ?? 0 }, color: colors.chartFill(colors.accent))
                        .frame(width: 120, height: 20)
                }
            }
        } else if let note = usage.tokensNote {
            EmptyNote(text: note)
        }
    }
}

private struct TierMeters: View {
    var name: String
    var windows: UsageWindows
    var now: Date
    var fetchedAt: Date
    @Environment(\.hudTheme) private var theme

    var body: some View {
        let colors = ThemeColors(theme: theme)
        let rows = windows.all
        VStack(alignment: .leading, spacing: 6) {
            Text(name).font(colors.font(.subheadline, weight: .semibold)).foregroundStyle(colors.text)
            ForEach(rows.indices, id: \.self) { i in
                UsageMeterRow(name: rows[i].name, window: rows[i].window, now: now, fetchedAt: fetchedAt)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct UsageMeterRow: View {
    var name: String
    var window: UsageWindow
    var now: Date
    var fetchedAt: Date
    @Environment(\.hudTheme) private var theme

    var body: some View {
        let colors = ThemeColors(theme: theme)
        let fraction = UsageMeter.fraction(window)
        let reset = UsageMeter.resetsIn(window, now: now, fetchedAt: fetchedAt)
        HStack(spacing: 8) {
            Text(name).font(colors.font(.caption)).foregroundStyle(colors.secondary).frame(width: 52, alignment: .leading)
            if window.unlimited == true {
                Text("unlimited").font(colors.font(.caption)).foregroundStyle(colors.secondary)
                Spacer(minLength: 0)
            } else {
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        RoundedRectangle(cornerRadius: theme.isFlat ? 1 : 3).fill(colors.text.opacity(0.1))
                        RoundedRectangle(cornerRadius: theme.isFlat ? 1 : 3).fill(fill(fraction, colors))
                            .frame(width: max(2, geo.size.width * CGFloat(fraction)))
                    }
                }
                .frame(height: 6)
                Text(UsageMeter.percentText(window)).font(colors.font(.caption2)).monospacedDigit()
                    .foregroundStyle(UsageMeter.band(fraction) == .critical ? colors.danger : colors.text)
                    .frame(width: 34, alignment: .trailing)
                Text(reset ?? "").font(colors.font(.caption2)).foregroundStyle(colors.secondary)
                    .lineLimit(1).frame(width: 104, alignment: .leading)
            }
        }
        .accessibilityElement(children: .combine)
    }

    /// Neutral until 70%, then a warning tint (plain ink on flat themes), danger from 90%.
    private func fill(_ fraction: Double, _ colors: ThemeColors) -> Color {
        switch UsageMeter.band(fraction) {
        case .critical: return colors.danger
        case .warning: return theme.isFlat ? colors.text : colors.state(.needsInput)
        case .normal: return colors.chartFill(colors.accent)
        }
    }
}

// MARK: Readiness

private struct ReadinessSection: View {
    var reports: [ReadinessReport]
    @EnvironmentObject var store: HUDStore
    @Environment(\.hudTheme) private var theme

    var body: some View {
        let colors = ThemeColors(theme: theme)
        VStack(alignment: .leading, spacing: 6) {
            if reports.isEmpty { EmptyNote(text: "No readiness reports yet.") }
            ForEach(reports) { r in
                Button { store.openInFactory(r.sourceSessionId) } label: {
                    HStack(spacing: 8) {
                        Text(r.repoLabel).font(colors.font(.callout, weight: .medium)).foregroundStyle(colors.text).lineLimit(1)
                        if let level = r.level { Chip(text: "level \(level)", tint: theme.isFlat ? nil : colors.accent) }
                        if let branch = r.branch {
                            Label(branch, systemImage: "arrow.triangle.branch").font(colors.font(.caption))
                                .foregroundStyle(colors.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        RelativeText(date: r.created).font(colors.font(.caption2)).foregroundStyle(colors.secondary)
                        Image(systemName: "arrow.up.right.square").imageScale(.small).foregroundStyle(colors.secondary)
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help("Open the session that wrote this report in Factory")
            }
        }
    }
}

// MARK: Wiki

private struct WikiSection: View {
    var runs: [WikiRun]
    @State private var expanded: Set<String> = []
    @Environment(\.hudTheme) private var theme

    var body: some View {
        let colors = ThemeColors(theme: theme)
        VStack(alignment: .leading, spacing: 6) {
            if runs.isEmpty { EmptyNote(text: "No wikis yet.") }
            ForEach(runs) { run in
                let pages = WorkspaceOverview.topPages(run)
                VStack(alignment: .leading, spacing: 4) {
                    Button { toggle(run.id) } label: { row(run, expandable: !pages.isEmpty, colors: colors) }
                        .buttonStyle(.plain)
                    if expanded.contains(run.id) {
                        ForEach(pages) { page in
                            HStack(spacing: 4) {
                                Text("·").foregroundStyle(colors.secondary)
                                Text(page.title).foregroundStyle(colors.text).lineLimit(1)
                                if !page.children.isEmpty {
                                    Text("+\(page.totalCount - 1)").foregroundStyle(colors.secondary)
                                }
                            }
                            .font(colors.font(.caption))
                            .padding(.leading, 18)
                        }
                    }
                }
            }
        }
    }

    private func row(_ run: WikiRun, expandable: Bool, colors: ThemeColors) -> some View {
        HStack(spacing: 8) {
            Image(systemName: expanded.contains(run.id) ? "chevron.down" : "chevron.right")
                .imageScale(.small).foregroundStyle(colors.secondary)
                .opacity(expandable ? 1 : 0)
            Text(run.repoLabel).font(colors.font(.callout, weight: .medium)).foregroundStyle(colors.text).lineLimit(1)
            Chip(text: run.pageCount == 1 ? "1 page" : "\(run.pageCount) pages")
            Text("\(run.branch)@\(String(run.commitHash.prefix(7)))").font(colors.font(size: 10, mono: true))
                .foregroundStyle(colors.secondary).lineLimit(1)
            Spacer(minLength: 4)
            if let video = run.videoOverview { videoLabel(video, colors: colors) }
            RelativeText(date: run.created).font(colors.font(.caption2)).foregroundStyle(colors.secondary)
        }
        .contentShape(Rectangle())
    }

    private func videoLabel(_ video: WikiVideoOverview, colors: ThemeColors) -> some View {
        let ready = video.status == "ready"
        let text = ready ? "video" + (video.durationSeconds.map { " " + HUDFormat.duration($0) } ?? "") : "video \(video.status)"
        return Label(text, systemImage: ready ? "play.rectangle.fill" : "play.rectangle")
            .font(colors.font(.caption2))
            .foregroundStyle(ready && !theme.isFlat ? colors.state(.running) : colors.secondary)
            .lineLimit(1)
    }

    private func toggle(_ id: String) {
        if expanded.contains(id) { expanded.remove(id) } else { expanded.insert(id) }
    }
}

// MARK: Environments

private struct EnvironmentsSection: View {
    var envs: WorkspaceEnvironments
    @Environment(\.hudTheme) private var theme

    var body: some View {
        let colors = ThemeColors(theme: theme)
        VStack(alignment: .leading, spacing: 8) {
            if envs.environments.isEmpty { EmptyNote(text: "No environments yet.") }
            ForEach(envs.environments) { env in
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 8) {
                        Circle().fill(dot(env, colors)).frame(width: 8, height: 8)
                        Text(env.name).font(colors.font(.callout, weight: .medium)).foregroundStyle(colors.text).lineLimit(1)
                        if envs.isDefault(env) { Chip(text: "default", systemImage: "star.fill", tint: theme.isFlat ? nil : colors.accent) }
                        if let scope = env.scope { Chip(text: scope) }
                        Spacer(minLength: 4)
                        Text(env.status).font(colors.font(.caption)).foregroundStyle(env.isFailed ? colors.danger : colors.secondary)
                        if let build = env.latestBuild {
                            HStack(spacing: 3) {
                                Text("build \(build.status)")
                                if let at = WorkspaceOverview.latestBuildDate(env) { RelativeText(date: at) }
                            }
                            .font(colors.font(.caption2)).foregroundStyle(colors.secondary)
                        }
                    }
                    if let reason = WorkspaceOverview.failureReason(env) {
                        Text(reason).font(colors.font(.caption)).foregroundStyle(colors.danger).lineLimit(2)
                            .padding(.leading, 16)
                            .help(reason)
                    }
                }
            }
            if let note = envs.hiddenNote { EmptyNote(text: note) }
        }
    }

    private func dot(_ env: FactoryEnvironment, _ colors: ThemeColors) -> Color {
        switch WorkspaceOverview.health(env) {
        case .ready: return colors.state(.running)
        case .failed: return colors.danger
        case .building: return theme.isFlat ? colors.text.opacity(0.3) : colors.state(.queued)
        }
    }
}
#endif
