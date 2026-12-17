#if os(macOS)
import Charts
import DroidHUDCore
import SwiftUI

/// The big window: overview, sessions, workstreams, automations, computers, workspace, activity, search.
struct DashboardView: View {
    @EnvironmentObject var store: HUDStore
    @State private var section: SidebarItem? = .overview
    @State private var searchSeed: String?

    enum SidebarItem: String, CaseIterable, Identifiable {
        case overview = "Overview", needs = "Needs You", sessions = "All Droids", workstreams = "Workstreams"
        case automations = "Automations", computers = "Computers", workspace = "Workspace", activity = "Activity", search = "Search"
        var id: String { rawValue }
        var icon: String {
            switch self {
            case .overview: return "gauge.with.dots.needle.67percent"
            case .needs: return "hand.raised.fill"
            case .sessions: return "cpu"
            case .workstreams: return "square.stack.3d.up.fill"
            case .automations: return "clock.arrow.2.circlepath"
            case .computers: return "desktopcomputer"
            case .workspace: return "building.columns"
            case .activity: return "waveform.path.ecg"
            case .search: return "magnifyingglass"
            }
        }
    }

    var body: some View {
        let theme = store.theme
        let colors = ThemeColors(theme: theme)
        NavigationSplitView {
            sidebar
        } detail: {
            VStack(spacing: 0) {
                detailHeader(colors)
                if !store.snapshot.sessions.isEmpty {
                    ConnectionNoticeBar(surface: (section ?? .overview).surface).padding(.horizontal, 16).padding(.top, 10)
                }
                detail
            }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(colors.background)
        }
        .overlay(alignment: .bottom) {
            if let toast = store.toast { ToastView(toast: toast).padding(.bottom, 16) }
        }
        .hudTheme(theme)
        .hudVisuals()
        .preferredColorScheme(theme.prefersDark ? .dark : .light)
        .tint(colors.accent)
        .onReceive(NotificationCenter.default.publisher(for: .dashboardSearch)) { note in
            searchSeed = note.object as? String
            section = .search
        }
        .frame(minWidth: 860, minHeight: 560)
    }

    private var sidebar: some View {
        let colors = ThemeColors(theme: store.theme)
        return VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(SidebarItem.allCases) { s in
                        sidebarRow(s.rawValue, count: badge(for: s), urgent: s == .needs, selected: section == s, colors) { section = s }
                    }
                    if !store.settings.savedFilters.isEmpty {
                        Text("Saved filters").hudLabel(colors, size: 9).foregroundStyle(colors.tertiary)
                            .padding(.horizontal, 8).padding(.top, 20).padding(.bottom, 6)
                        ForEach(store.settings.savedFilters) { f in
                            sidebarRow(f.name, count: 0, urgent: false, selected: false, colors) {
                                store.filterText = f.query
                                section = .sessions
                            }
                        }
                    }
                }
                .padding(.horizontal, 10)
                .padding(.top, 8)
            }
            Rectangle().fill(colors.border).frame(height: 1)
            VStack(alignment: .leading, spacing: 4) {
                ConnectionBadge(state: store.connection, lastUpdated: store.lastUpdated, staleSince: store.snapshot.staleSince)
                if let account = accountLine {
                    Text(account).font(colors.font(size: 11)).foregroundStyle(colors.tertiary).lineLimit(1)
                }
            }
            .padding(12)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(colors.background)
        .navigationSplitViewColumnWidth(min: 190, ideal: 210)
    }

    private func sidebarRow(_ title: String, count: Int, urgent: Bool, selected: Bool, _ colors: ThemeColors,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack {
                Text(title).hudLabel(colors, size: 10)
                    .foregroundStyle(selected ? colors.text : colors.secondary)
                Spacer(minLength: 4)
                if count > 0 {
                    Text("\(count)").font(colors.font(size: 10, mono: true)).monospacedDigit()
                        .foregroundStyle(urgent ? colors.state(.needsInput) : colors.tertiary)
                }
            }
            .padding(.horizontal, 8)
            .frame(height: 28)
            .background(selected ? colors.selection : .clear, in: RoundedRectangle(cornerRadius: 4))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
    private var accountLine: String? {
        guard let me = store.snapshot.identity else { return nil }
        if store.settings.demoMode { return "Demo account" }
        return "\(store.activeProfile.name) · \(me.userId.prefix(10))…"
    }

    @ViewBuilder private var detail: some View {
        switch section ?? .overview {
        case .overview: OverviewView()
        case .needs: SessionsBrowser(fixedQuery: "is:needs")
        case .sessions: SessionsBrowser()
        case .workstreams: WorkstreamsList()
        case .automations: AutomationsView()
        case .computers: ComputersView()
        case .workspace: WorkspaceView()
        case .activity: ActivityView()
        case .search: MessageSearchView(seed: searchSeed)
        }
    }

    private func detailHeader(_ colors: ThemeColors) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 16) {
            Text((section ?? .overview).rawValue)
                .font(colors.font(size: 22))
                .tracking(-0.44)
                .foregroundStyle(colors.text)
            Spacer()
            Menu {
                Picker("Sort", selection: $store.settings.sort) {
                    ForEach(SessionSort.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.inline)
            } label: {
                Text("Sort · \(store.settings.sort.label)")
            }
            .menuStyle(.button).buttonStyle(HUDTextButtonStyle(colors: colors)).menuIndicator(.hidden).fixedSize()
            .help("Sort droids")
            Menu {
                ForEach(ExportFormat.allCases) { f in Button(f.label) { store.export(f) } }
            } label: { Text("Export") }
            .menuStyle(.button).buttonStyle(HUDTextButtonStyle(colors: colors)).menuIndicator(.hidden).fixedSize()
            Button("Refresh") { store.refresh() }
                .keyboardShortcut("r", modifiers: .command)
                .buttonStyle(HUDTextButtonStyle(colors: colors))
        }
        .padding(.horizontal, 20)
        .padding(.top, 14)
        .padding(.bottom, 12)
        .overlay(alignment: .bottom) { Rectangle().fill(colors.border).frame(height: 1) }
    }
    private func badge(for s: SidebarItem) -> Int {
        switch s {
        case .needs: return store.snapshot.count(.needsInput)
        case .sessions: return store.snapshot.count(.running)
        case .workstreams: return store.snapshot.workstreams.filter(\.needsInput).count
        case .automations: return store.snapshot.automations.filter { $0.lastRun?.outcome == .failure }.count
        default: return 0
        }
    }
}

extension DashboardView.SidebarItem {
    var surface: HUDSurface {
        switch self {
        case .overview: return .overview
        case .needs: return .needsYou
        case .sessions: return .droids
        case .workstreams: return .workstreams
        case .automations: return .automations
        case .computers: return .computers
        case .workspace: return .workspace
        case .activity: return .activity
        case .search: return .search
        }
    }
}

struct OverviewView: View {
    @EnvironmentObject var store: HUDStore
    @Environment(\.hudTheme) private var theme
    @State private var window: Double = 3600

    var body: some View {
        let colors = ThemeColors(theme: theme)
        let stats = store.stats
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if store.snapshot.sessions.isEmpty {
                    SurfaceEmptyState(surface: .overview, hasContent: false)
                        .background(colors.panel, in: RoundedRectangle(cornerRadius: theme.cornerRadius))
                        .overlay(RoundedRectangle(cornerRadius: theme.cornerRadius).stroke(colors.border, lineWidth: theme.isFlat ? 1 : 0))
                }
                MetricGrid(stats: stats, colors: colors)

                card("Fleet activity") {
                    VStack(alignment: .leading) {
                        HUDTabBar(selection: $window, tabs: [900.0, 3600.0, 21600.0]) { w in
                            w == 900 ? "15m" : (w == 3600 ? "1h" : "6h")
                        }
                        .frame(width: 180)
                        ActivityChart(history: store.history, window: window)
                            .frame(height: 180)
                    }
                }

                HStack(alignment: .top, spacing: 16) {
                    card("Top models") { RankList(rows: stats.topModels, tint: colors.accent) }
                    card("Top repos") { RankList(rows: stats.topRepos, tint: colors.state(.running)) }
                }

                HStack(alignment: .top, spacing: 16) {
                    card("Top spenders") { SpendList(rows: spenderRows(stats), tint: colors.state(.needsInput)) }
                    card("Credits by repo") { SpendList(rows: repoSpendRows(stats), tint: colors.accent) }
                }

                card("Pull requests") { PullRequestList(links: Array(store.snapshot.pullRequestLinks().prefix(8))) }

                if let runStats = store.snapshot.runStats, !runStats.daily.isEmpty {
                    card("Automation runs, last \(runStats.windowDays) days") { RunStatsChart(stats: runStats).frame(height: 140) }
                }

                if !store.snapshot.needsInput.isEmpty {
                    card("Waiting on you") {
                        VStack(spacing: 8) {
                            ForEach(store.snapshot.needsInput) { SessionCard(session: $0) }
                        }
                    }
                }
            }
            .padding(20)
        }
    }

    private func spenderRows(_ stats: HUDStats) -> [SpendList.Row] {
        stats.topSpenders.map { SpendList.Row(name: $0.title, credits: $0.credits ?? 0, sessionId: $0.id) }
    }

    private func repoSpendRows(_ stats: HUDStats) -> [SpendList.Row] {
        stats.creditsByRepo.map { SpendList.Row(name: $0.name, credits: $0.credits, sessionId: nil) }
    }

    @ViewBuilder private func card<C: View>(_ title: String, @ViewBuilder content: () -> C) -> some View {
        let colors = ThemeColors(theme: theme)
        VStack(alignment: .leading, spacing: 10) {
            if theme.usesUppercaseLabels {
                Text(title).hudLabel(colors).foregroundStyle(colors.tertiary)
            } else {
                Text(title).font(colors.font(.headline)).foregroundStyle(colors.text)
            }
            content()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(colors.panel, in: RoundedRectangle(cornerRadius: theme.cornerRadius))
        .overlay(RoundedRectangle(cornerRadius: theme.cornerRadius).strokeBorder(colors.border, lineWidth: 1))
    }
}

/// The headline numbers at the top of the overview.
private struct MetricGrid: View {
    @EnvironmentObject var store: HUDStore
    var stats: HUDStats
    var colors: ThemeColors

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 12)], spacing: 12) {
            MetricTile(title: "Need you", value: "\(stats.needsInput)", systemImage: "hand.raised.fill",
                       tint: stats.needsInput > 0 ? colors.state(.needsInput) : colors.text, footnote: store.snapshot.needsInput.first?.title)
            MetricTile(title: "Running", value: "\(stats.running)", systemImage: "bolt.fill",
                       tint: colors.text, footnote: longestFootnote)
            MetricTile(title: "Finished (1h)", value: "\(stats.finishedLastHour)", systemImage: "checkmark.circle.fill",
                       tint: colors.accent, footnote: "\(stats.activeToday) active today")
            MetricTile(title: "Credits", value: HUDFormat.compact(stats.totalCredits), systemImage: "bolt.horizontal.circle",
                       tint: colors.text, footnote: creditsFootnote)
            MetricTile(title: "Workstreams", value: "\(stats.workstreams)", systemImage: "square.stack.3d.up.fill",
                       tint: colors.accent, footnote: "\(stats.activeWorkstreams) active")
            MetricTile(title: "Automations", value: "\(stats.automationsActive)", systemImage: "clock.arrow.2.circlepath",
                       tint: colors.text, footnote: automationFootnote)
            MetricTile(title: "Computers", value: "\(stats.computersOnline)/\(stats.computersTotal)", systemImage: "desktopcomputer",
                       tint: colors.text, footnote: computersFootnote)
            MetricTile(title: "Linked PRs", value: "\(stats.openPullRequests)", systemImage: "arrow.triangle.pull",
                       tint: colors.accent, footnote: "\(stats.totalMessages) messages")
        }
    }

    private var longestFootnote: String? {
        stats.longestRunning.map { "Longest: \(HUDFormat.duration($0.elapsed()))" }
    }

    private var creditsFootnote: String {
        if let burn = store.history.creditBurnPerHour() { return "≈ \(HUDFormat.compact(burn))/h now" }
        return "\(HUDFormat.compact(stats.creditsToday)) today"
    }

    private var automationFootnote: String? {
        stats.automationSuccessRate.map { "\(HUDFormat.percent($0)) success (7d)" }
    }

    private var computersFootnote: String {
        let offline = stats.computersTotal - stats.computersOnline
        return offline > 0 ? "online · \(offline) offline" : "online"
    }
}

struct RankList: View {
    var rows: [(name: String, count: Int)]
    var tint: Color
    @Environment(\.hudTheme) private var theme

    var body: some View {
        let colors = ThemeColors(theme: theme)
        let maxCount = max(rows.map { $0.count }.max() ?? 1, 1)
        VStack(alignment: .leading, spacing: 6) {
            if rows.isEmpty { Text("Not enough data yet").font(colors.font(.caption)).foregroundStyle(colors.secondary) }
            ForEach(rows.indices, id: \.self) { i in
                let row = rows[i]
                HStack {
                    Text(row.name).font(colors.font(.caption)).foregroundStyle(colors.text).lineLimit(1).frame(width: 130, alignment: .leading)
                    GeometryReader { geo in
                        RoundedRectangle(cornerRadius: theme.isFlat ? 1 : 3).fill(colors.chartFill(tint.opacity(0.8)))
                            .frame(width: max(4, geo.size.width * CGFloat(row.count) / CGFloat(maxCount)))
                    }
                    .frame(height: 6)
                    Text("\(row.count)").font(colors.font(.caption2)).foregroundStyle(colors.secondary).frame(width: 28, alignment: .trailing)
                }
            }
        }
    }
}

struct SpendList: View {
    struct Row: Identifiable {
        var name: String
        var credits: Double
        var sessionId: String?
        var id: String { sessionId ?? name }
    }
    var rows: [Row]
    var tint: Color
    @EnvironmentObject var store: HUDStore
    @Environment(\.hudTheme) private var theme

    var body: some View {
        let colors = ThemeColors(theme: theme)
        let top = max(rows.map(\.credits).max() ?? 1, 1)
        VStack(alignment: .leading, spacing: 6) {
            if rows.isEmpty { Text("No credit data yet").font(colors.font(.caption)).foregroundStyle(colors.secondary) }
            ForEach(rows) { row in
                HStack {
                    Text(row.name).font(colors.font(.caption)).foregroundStyle(colors.text).lineLimit(1)
                        .frame(width: 160, alignment: .leading)
                    GeometryReader { geo in
                        RoundedRectangle(cornerRadius: theme.isFlat ? 1 : 3).fill(colors.chartFill(tint.opacity(0.8)))
                            .frame(width: max(4, geo.size.width * CGFloat(row.credits / top)))
                    }
                    .frame(height: 6)
                    Text(HUDFormat.credits(row.credits)).font(colors.font(.caption2)).foregroundStyle(colors.secondary)
                        .frame(width: 64, alignment: .trailing)
                }
                .contentShape(Rectangle())
                .onTapGesture { if let id = row.sessionId { store.selectedSessionId = id } }
            }
        }
    }
}

/// The most recent pull requests the fleet has linked, each opening on GitHub.
struct PullRequestList: View {
    var links: [PullRequestLink]
    @EnvironmentObject var store: HUDStore
    @Environment(\.hudTheme) private var theme
    @Environment(\.openURL) private var openURL

    var body: some View {
        let colors = ThemeColors(theme: theme)
        VStack(alignment: .leading, spacing: 6) {
            if links.isEmpty { Text("No linked pull requests yet").font(colors.font(.caption)).foregroundStyle(colors.secondary) }
            ForEach(links) { link in
                HStack(spacing: 8) {
                    Circle().fill(colors.state(link.state)).frame(width: 6, height: 6)
                    Text(link.label).font(colors.font(.caption)).foregroundStyle(colors.accent).lineLimit(1)
                        .frame(width: 180, alignment: .leading)
                    Text(link.sessionTitle).font(colors.font(.caption)).foregroundStyle(colors.text).lineLimit(1)
                    Spacer()
                    Text(HUDFormat.relative(link.updatedAt)).font(colors.font(.caption2)).foregroundStyle(colors.secondary)
                }
                .contentShape(Rectangle())
                .onTapGesture { if let url = URL(string: link.url) { openURL(url) } }
                .contextMenu { Button("Select Droid") { store.selectedSessionId = link.sessionId } }
                .help(link.url)
            }
        }
    }
}
struct ActivityChart: View {
    var history: ActivityHistory
    var window: TimeInterval
    @Environment(\.hudTheme) private var theme

    var body: some View {
        let colors = ThemeColors(theme: theme)
        let now = Date()
        let points = history.points(window: window, now: now)
        if points.isEmpty {
            Text("Collecting activity… the chart fills in as the HUD polls.").font(colors.font(.caption)).foregroundStyle(colors.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            chart(points, colors: colors)
                .chartXScale(domain: now.addingTimeInterval(-window)...now)
        }
    }

    private func chart(_ points: [ActivityPoint], colors: ThemeColors) -> some View {
        let latest = points.last?.date
        return Chart(points) { p in
            LineMark(x: .value("Time", p.date), y: .value("Droids", p.count))
                .foregroundStyle(by: .value("State", p.series))
                .lineStyle(StrokeStyle(lineWidth: 1, lineCap: .round, lineJoin: .round))
                .interpolationMethod(.monotone)
            // A line needs two samples; right after launch the latest sample is still shown as a dot.
            if p.date == latest {
                PointMark(x: .value("Time", p.date), y: .value("Droids", p.count))
                    .foregroundStyle(by: .value("State", p.series))
                    .symbolSize(10)
            }
        }
        .chartForegroundStyleScale([
            ActivityPoint.needsYou: colors.state(.needsInput),
            ActivityPoint.running: colors.text,
            ActivityPoint.queued: colors.tertiary,
        ])
        .chartXAxis {
            AxisMarks { _ in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(colors.border)
                AxisValueLabel().font(colors.font(size: 9, mono: true)).foregroundStyle(colors.tertiary)
            }
        }
        .chartYAxis {
            AxisMarks { _ in
                AxisGridLine(stroke: StrokeStyle(lineWidth: 0.5)).foregroundStyle(colors.border)
                AxisValueLabel().font(colors.font(size: 9, mono: true)).foregroundStyle(colors.tertiary)
            }
        }
        .chartLegend(position: .bottom, alignment: .leading)
    }
}

struct RunStatsChart: View {
    var stats: AutomationRunStats
    @Environment(\.hudTheme) private var theme

    var body: some View {
        let colors = ThemeColors(theme: theme)
        Chart(stats.daily, id: \.date) { d in
            let day = String(d.date.suffix(5))
            let failed = d.failed ?? 0
            BarMark(x: .value("Day", day), y: .value("Runs", d.total - failed))
                .foregroundStyle(colors.chartFill(colors.state(.running)))
            if failed > 0 {
                BarMark(x: .value("Day", day), y: .value("Runs", failed))
                    .foregroundStyle(colors.danger)
            }
        }
    }
}

/// Filterable list of droids with a detail pane.
struct SessionsBrowser: View {
    @EnvironmentObject var store: HUDStore
    var fixedQuery: String?
    @Environment(\.hudTheme) private var theme

    var body: some View {
        let colors = ThemeColors(theme: theme)
        let base = store.visibleSessions
        let sessions = fixedQuery.map { SessionQuery($0).filter(base, context: store.queryContext) } ?? base
        HSplitView {
            VStack(spacing: 0) {
                HStack {
                    TextField("", text: $store.filterText,
                              prompt: Text("Filter · is:running repo:web model:opus -is:idle").foregroundStyle(colors.tertiary))
                        .hudField(colors, mono: true)
                    if !store.filterText.isEmpty {
                        Button { store.filterText = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain)
                        Menu("Save") {
                            Button("Save as filter") { store.saveCurrentFilter(named: store.filterText) }
                        }
                        .menuStyle(.borderlessButton).fixedSize()
                    }
                }
                .padding(10)
                Text("\(sessions.count) droids").hudLabel(colors, size: 9).foregroundStyle(colors.tertiary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(.vertical, 4)
                ScrollView {
                    LazyVStack(spacing: 6) {
                        if sessions.isEmpty { EmptyHUDState(surface: fixedQuery == nil ? .droids : .needsYou, compact: false) }
                        ForEach(sessions) { s in
                            SessionCard(session: s, isSelected: store.selectedSessionId == s.id)
                        }
                    }
                    .padding(10)
                }
            }
            .frame(minWidth: 300, idealWidth: 380, maxWidth: 520)
            Group {
                if let id = store.selectedSessionId, let s = store.snapshot.session(id) {
                    SessionDetailView(session: s)
                } else {
                    VStack(spacing: 8) {
                        Image(systemName: "sidebar.right").font(.largeTitle).foregroundStyle(colors.secondary)
                        Text("Select a droid to see its transcript").foregroundStyle(colors.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
            .frame(minWidth: 360, maxWidth: .infinity)
        }
    }
}

struct AutomationsView: View {
    @EnvironmentObject var store: HUDStore
    @Environment(\.hudTheme) private var theme

    var body: some View {
        let colors = ThemeColors(theme: theme)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                if store.snapshot.automations.isEmpty {
                    SurfaceEmptyState(surface: .automations, hasContent: false)
                }
                ForEach(store.snapshot.automations) { info in
                    AutomationRow(info: info, colors: colors)
                        .padding(12)
                        .background(colors.panel, in: RoundedRectangle(cornerRadius: theme.cornerRadius))
                        .overlay(RoundedRectangle(cornerRadius: theme.cornerRadius).strokeBorder(colors.border, lineWidth: 1))
                }
            }
            .padding(16)
        }
    }
}

private struct AutomationRow: View {
    @EnvironmentObject var store: HUDStore
    var info: AutomationInfo
    var colors: ThemeColors

    private var automation: Automation { info.automation }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            header
            details
            HStack(spacing: 3) {
                ForEach(info.recentRuns.reversed()) { r in
                    RoundedRectangle(cornerRadius: 2)
                        .fill(runColor(r))
                        .frame(width: 10, height: 18)
                        .help(r.summary())
                        .onTapGesture { store.openInFactory(r.sessionId) }
                }
            }
            if let msg = lastFailureMessage {
                Label(msg, systemImage: "exclamationmark.triangle.fill")
                    .font(colors.font(.caption)).foregroundStyle(colors.danger).lineLimit(2)
            }
        }
    }

    private var header: some View {
        HStack {
            Circle().fill(automation.isActive ? colors.state(.running) : colors.idleColor).frame(width: 8, height: 8)
            Text(automation.name).font(colors.font(.headline)).foregroundStyle(colors.text)
            Chip(text: automation.triggerType ?? "manual", systemImage: "bolt")
            if !automation.isActive { Chip(text: automation.status ?? "paused", tint: colors.state(.needsInput)) }
            Spacer()
            if let next = automation.nextExpectedRunAt {
                TimelineView(.periodic(from: .now, by: 30)) { ctx in
                    Text("next \(HUDFormat.relative(Date(epochMillis: next), now: ctx.date))")
                }
                .font(colors.font(.caption)).foregroundStyle(colors.secondary)
            }
            Button(action: openInFactory) { Image(systemName: "safari") }
                .buttonStyle(.plain).help("Open in Factory")
        }
    }

    private var details: some View {
        HStack(spacing: 12) {
            Label(CronDescriber.describe(automation.schedule), systemImage: "calendar")
            if let runs = automation.runCount { Label("\(runs) runs", systemImage: "number") }
            if let comp = automation.computerName { Label(comp, systemImage: "desktopcomputer") }
            if let rate = info.successRate { Label(HUDFormat.percent(rate), systemImage: "checkmark.seal") }
        }
        .font(colors.font(.caption)).foregroundStyle(colors.secondary)
    }

    private var lastFailureMessage: String? {
        guard let fail = info.recentRuns.first(where: { $0.outcome == .failure }) else { return nil }
        return fail.errorMessage ?? fail.failureReason
    }

    private func runColor(_ r: AutomationRun) -> Color {
        switch r.outcome {
        case .success?: return colors.state(.running)
        case .failure?: return colors.danger
        default: return colors.state(.queued)
        }
    }

    private func openInFactory() {
        if let url = FactoryLinks.automation(automation.id, webBase: store.activeProfile.webBaseURL) {
            NSWorkspace.shared.open(url)
        }
    }
}

extension ThemeColors {
    var idleColor: Color { state(.idle) }
}

struct ComputersView: View {
    @EnvironmentObject var store: HUDStore
    @Environment(\.hudTheme) private var theme
    @State private var selected: String?
    @State private var metrics: [ComputerMetricSample] = []

    var body: some View {
        let colors = ThemeColors(theme: theme)
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                if store.snapshot.computers.isEmpty {
                    SurfaceEmptyState(surface: .computers, hasContent: false)
                }
                ForEach(store.snapshot.computers) { c in
                    ComputerRow(computer: c, colors: colors, metrics: selected == c.id ? metrics : nil)
                        .padding(12)
                        .background(colors.panel, in: RoundedRectangle(cornerRadius: theme.cornerRadius))
                        .overlay(RoundedRectangle(cornerRadius: theme.cornerRadius).strokeBorder(colors.border, lineWidth: 1))
                        .contentShape(Rectangle())
                        .onTapGesture { toggle(c.id) }
                }
            }
            .padding(16)
        }
    }

    private func toggle(_ id: String) {
        selected = selected == id ? nil : id
        metrics = []
        if let id = selected { Task { metrics = await store.metrics(for: id) } }
    }
}

private struct ComputerRow: View {
    @EnvironmentObject var store: HUDStore
    var computer: Computer
    var colors: ThemeColors
    /// Recent samples when the row is expanded; nil when collapsed.
    var metrics: [ComputerMetricSample]?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            header
            if let disk = computer.disk {
                HStack {
                    Text("Disk").font(colors.font(.caption)).foregroundStyle(colors.secondary).frame(width: 40, alignment: .leading)
                    ProgressView(value: disk.usedFraction).tint(disk.usedFraction > 0.9 ? colors.danger : colors.accent)
                    Text("\(HUDFormat.bytes(disk.availBytes)) free").font(colors.font(.caption2)).foregroundStyle(colors.secondary)
                }
            }
            if let metrics {
                if metrics.isEmpty {
                    Text("No recent metrics.").font(colors.font(.caption)).foregroundStyle(colors.secondary)
                } else {
                    HStack(spacing: 20) {
                        sparkline("CPU %", metrics.map(\.cpuUsedPct), colors.state(.running))
                        sparkline("Memory", metrics.map { $0.memTotal > 0 ? $0.memUsed / $0.memTotal : 0 }, colors.accent)
                    }
                }
            }
        }
    }

    private var header: some View {
        HStack {
            Image(systemName: computer.isHealthy ? "desktopcomputer" : "xmark.octagon.fill").foregroundStyle(iconColor)
            Text(computer.name).font(colors.font(.headline)).foregroundStyle(colors.text)
            Chip(text: computer.providerStatus ?? computer.status ?? "unknown")
            if let p = computer.providerType { Chip(text: p) }
            Spacer()
            if activeDroids > 0 {
                Chip(text: "\(activeDroids) active droids", systemImage: "bolt.fill", tint: colors.state(.running))
            }
            if let seen = computer.lastSeenAt {
                RelativeText(date: Date(timeIntervalSince1970: seen / 1000)).font(.caption).foregroundStyle(colors.secondary)
            }
        }
    }

    private var iconColor: Color {
        if !computer.isHealthy { return colors.danger }
        return computer.isOnline() ? colors.state(.running) : colors.secondary
    }

    private var activeDroids: Int {
        store.snapshot.sessions.filter { $0.computerId == computer.id && $0.isActive }.count
    }

    private func sparkline(_ title: String, _ values: [Double], _ color: Color) -> some View {
        VStack(alignment: .leading) {
            Text(title).font(colors.font(.caption2)).foregroundStyle(colors.secondary)
            SparklineView(values: values, color: color).frame(height: 40)
        }
    }
}

struct ActivityView: View {
    @EnvironmentObject var store: HUDStore
    @Environment(\.hudTheme) private var theme

    var body: some View {
        let colors = ThemeColors(theme: theme)
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Event feed").font(colors.font(.headline)).foregroundStyle(colors.text)
                Spacer()
                Text("\(store.feed.count) events this session").font(colors.font(.caption)).foregroundStyle(colors.secondary)
            }
            .padding(16)
            ActivityChart(history: store.history, window: 3600).frame(height: 120).padding(.horizontal, 16)
            ActivityFeedList()
        }
    }
}

struct MessageSearchView: View {
    @EnvironmentObject var store: HUDStore
    var seed: String?
    @State private var query = ""
    @State private var results: [SearchSessionResult] = []
    @State private var error: String?
    @State private var searching = false
    @Environment(\.hudTheme) private var theme

    var body: some View {
        let colors = ThemeColors(theme: theme)
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Image(systemName: "magnifyingglass").foregroundStyle(colors.secondary)
                TextField("Search everything your droids said and heard…", text: $query)
                    .textFieldStyle(.plain)
                    .font(colors.font(.title3))
                    .onSubmit(run)
                if searching { ProgressView().controlSize(.small) }
            }
            .padding(14)
            .background(colors.panel)
            if let error { Text(error).foregroundStyle(colors.danger).padding() }
            if results.isEmpty && error == nil && !searching {
                SurfaceEmptyState(surface: .search, hasContent: false)
            }
            List(results) { r in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        if let s = store.snapshot.session(r.sessionId) { PulsingDot(state: s.state) }
                        Text(title(for: r)).font(colors.font(.headline))
                        Spacer()
                        Text(HUDFormat.relative(Date(epochMillis: r.updatedAt))).font(.caption).foregroundStyle(colors.secondary)
                    }
                    ForEach(r.hits.prefix(3), id: \.messageId) { hit in
                        Text(HUDFormat.cleanSnippet(hit.snippet)).font(colors.font(.callout)).foregroundStyle(colors.secondary).lineLimit(2)
                    }
                }
                .padding(.vertical, 4)
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { store.openInFactory(r.sessionId) }
                .onTapGesture { store.selectedSessionId = r.sessionId }
                .contextMenu {
                    Button("Open in Factory") { store.openInFactory(r.sessionId) }
                    Button("Show in HUD") { AppDelegate.shared?.focusSession(r.sessionId) }
                }
            }
            .scrollContentBackground(.hidden)
        }
        .onAppear { if let seed, !seed.isEmpty { query = seed; run() } }
        .onChange(of: seed) { _, s in if let s, !s.isEmpty { query = s; run() } }
    }

    private func title(for r: SearchSessionResult) -> String {
        store.snapshot.session(r.sessionId)?.title ?? "Session \(r.sessionId.prefix(8))"
    }

    private func run() {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return }
        searching = true
        error = nil
        Task {
            switch await store.search(q) {
            case .success(let r): results = r; if r.isEmpty { error = "No matches." }
            case .failure(let e): error = e.description
            }
            searching = false
        }
    }
}
#endif
