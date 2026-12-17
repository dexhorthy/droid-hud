#if os(macOS)
import Charts
import DroidHUDCore
import SwiftUI

/// The big window: overview, sessions, workstreams, automations, computers, activity, search.
struct DashboardView: View {
    @EnvironmentObject var store: HUDStore
    @State private var section: SidebarItem? = .overview
    @State private var searchSeed: String?

    enum SidebarItem: String, CaseIterable, Identifiable {
        case overview = "Overview", needs = "Needs You", sessions = "All Droids", workstreams = "Workstreams"
        case automations = "Automations", computers = "Computers", activity = "Activity", search = "Search"
        var id: String { rawValue }
        var icon: String {
            switch self {
            case .overview: return "gauge.with.dots.needle.67percent"
            case .needs: return "hand.raised.fill"
            case .sessions: return "cpu"
            case .workstreams: return "square.stack.3d.up.fill"
            case .automations: return "clock.arrow.2.circlepath"
            case .computers: return "desktopcomputer"
            case .activity: return "waveform.path.ecg"
            case .search: return "magnifyingglass"
            }
        }
    }

    var body: some View {
        let theme = store.theme
        let colors = ThemeColors(theme: theme)
        NavigationSplitView {
            List(selection: $section) {
                ForEach(SidebarItem.allCases) { s in
                    Label(s.rawValue, systemImage: s.icon)
                        .badge(badge(for: s))
                        .tag(s)
                }
                Section("Saved filters") {
                    ForEach(store.settings.savedFilters) { f in
                        Button { store.filterText = f.query; section = .sessions } label: {
                            Label(f.name, systemImage: "line.3.horizontal.decrease.circle")
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .navigationSplitViewColumnWidth(min: 190, ideal: 210)
            .safeAreaInset(edge: .bottom) {
                VStack(alignment: .leading, spacing: 4) {
                    ConnectionBadge(state: store.connection, lastUpdated: store.lastUpdated)
                    if let me = store.snapshot.identity {
                        Text(store.settings.demoMode ? "Demo account" : "\(store.activeProfile.name) · \(me.userId.prefix(10))…")
                            .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                .padding(10)
            }
        } detail: {
            Group {
                switch section ?? .overview {
                case .overview: OverviewView()
                case .needs: SessionsBrowser(fixedQuery: "is:needs")
                case .sessions: SessionsBrowser()
                case .workstreams: WorkstreamsList()
                case .automations: AutomationsView()
                case .computers: ComputersView()
                case .activity: ActivityView()
                case .search: MessageSearchView(seed: searchSeed)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(colors.background)
            .toolbar {
                ToolbarItemGroup {
                    Picker("Sort", selection: $store.settings.sort) {
                        ForEach(SessionSort.allCases) { Text($0.label).tag($0) }
                    }
                    .help("Sort droids")
                    Menu {
                        ForEach(ExportFormat.allCases) { f in Button(f.label) { store.export(f) } }
                    } label: { Label("Export", systemImage: "square.and.arrow.up") }
                    Button { store.refresh() } label: { Label("Refresh", systemImage: "arrow.clockwise") }
                        .keyboardShortcut("r", modifiers: .command)
                }
            }
        }
        .overlay(alignment: .bottom) {
            if let toast = store.toast { ToastView(toast: toast).padding(.bottom, 16) }
        }
        .hudTheme(theme)
        .preferredColorScheme(theme.prefersDark ? .dark : .light)
        .tint(colors.accent)
        .onReceive(NotificationCenter.default.publisher(for: .dashboardSearch)) { note in
            searchSeed = note.object as? String
            section = .search
        }
        .frame(minWidth: 860, minHeight: 560)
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

struct OverviewView: View {
    @EnvironmentObject var store: HUDStore
    @Environment(\.hudTheme) private var theme
    @State private var window: Double = 3600

    var body: some View {
        let colors = ThemeColors(theme: theme)
        let stats = store.stats
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 170), spacing: 12)], spacing: 12) {
                    MetricTile(title: "Need you", value: "\(stats.needsInput)", systemImage: "hand.raised.fill", tint: colors.state(.needsInput),
                               footnote: store.snapshot.needsInput.first?.title)
                    MetricTile(title: "Running", value: "\(stats.running)", systemImage: "bolt.fill", tint: colors.state(.running),
                               footnote: stats.longestRunning.map { "Longest: \(HUDFormat.duration($0.elapsed()))" })
                    MetricTile(title: "Finished (1h)", value: "\(stats.finishedLastHour)", systemImage: "checkmark.circle.fill", tint: colors.accent,
                               footnote: "\(stats.activeToday) active today")
                    MetricTile(title: "Credits", value: HUDFormat.compact(stats.totalCredits), systemImage: "bolt.horizontal.circle", tint: colors.text,
                               footnote: store.history.creditBurnPerHour().map { "≈ \(HUDFormat.compact($0))/h now" } ?? "\(HUDFormat.compact(stats.creditsToday)) today")
                    MetricTile(title: "Workstreams", value: "\(stats.workstreams)", systemImage: "square.stack.3d.up.fill", tint: colors.accent,
                               footnote: "\(stats.activeWorkstreams) active")
                    MetricTile(title: "Automations", value: "\(stats.automationsActive)", systemImage: "clock.arrow.2.circlepath", tint: colors.state(.queued),
                               footnote: stats.automationSuccessRate.map { "\(HUDFormat.percent($0)) success (7d)" })
                    MetricTile(title: "Computers", value: "\(stats.computersOnline)/\(stats.computersTotal)", systemImage: "desktopcomputer",
                               tint: stats.computersOnline < stats.computersTotal ? colors.state(.needsInput) : colors.state(.running), footnote: "online")
                    MetricTile(title: "Linked PRs", value: "\(stats.openPullRequests)", systemImage: "arrow.triangle.pull", tint: colors.accent,
                               footnote: "\(stats.totalMessages) messages")
                }

                card("Fleet activity") {
                    VStack(alignment: .leading) {
                        Picker("", selection: $window) {
                            Text("15m").tag(900.0)
                            Text("1h").tag(3600.0)
                            Text("6h").tag(21600.0)
                        }
                        .pickerStyle(.segmented).labelsHidden().frame(width: 180)
                        ActivityChart(history: store.history, window: window)
                            .frame(height: 180)
                    }
                }

                HStack(alignment: .top, spacing: 16) {
                    card("Top models") { RankList(rows: stats.topModels, tint: colors.accent) }
                    card("Top repos") { RankList(rows: stats.topRepos, tint: colors.state(.running)) }
                }

                HStack(alignment: .top, spacing: 16) {
                    card("Top spenders") {
                        SpendList(rows: stats.topSpenders.map { SpendList.Row(name: $0.title, credits: $0.credits ?? 0, sessionId: $0.id) },
                                  tint: colors.state(.needsInput))
                    }
                    card("Credits by repo") {
                        SpendList(rows: stats.creditsByRepo.map { SpendList.Row(name: $0.name, credits: $0.credits, sessionId: nil) },
                                  tint: colors.accent)
                    }
                }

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

    @ViewBuilder private func card<C: View>(_ title: String, @ViewBuilder content: () -> C) -> some View {
        let colors = ThemeColors(theme: theme)
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(colors.font(.headline)).foregroundStyle(colors.text)
            content()
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(colors.panel, in: RoundedRectangle(cornerRadius: theme.cornerRadius))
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
                        Capsule().fill(tint.opacity(0.8)).frame(width: max(4, geo.size.width * CGFloat(row.count) / CGFloat(maxCount)))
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
                        Capsule().fill(tint.opacity(0.8)).frame(width: max(4, geo.size.width * CGFloat(row.credits / top)))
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

struct ActivityChart: View {
    var history: ActivityHistory
    var window: TimeInterval
    @Environment(\.hudTheme) private var theme

    struct Point: Identifiable {
        let id = UUID()
        let date: Date
        let state: String
        let count: Int
    }

    var body: some View {
        let colors = ThemeColors(theme: theme)
        let cutoff = Date().addingTimeInterval(-window)
        let points = history.samples.filter { $0.date >= cutoff }.flatMap { s in
            [Point(date: s.date, state: "Needs you", count: s.needsInput),
             Point(date: s.date, state: "Running", count: s.running),
             Point(date: s.date, state: "Queued", count: s.queued)]
        }
        if points.isEmpty {
            Text("Collecting activity… the chart fills in as the HUD polls.").font(colors.font(.caption)).foregroundStyle(colors.secondary)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            Chart(points) { p in
                AreaMark(x: .value("Time", p.date), y: .value("Droids", p.count))
                    .foregroundStyle(by: .value("State", p.state))
                    .interpolationMethod(.monotone)
            }
            .chartForegroundStyleScale([
                "Needs you": colors.state(.needsInput), "Running": colors.state(.running), "Queued": colors.state(.queued),
            ])
            .chartXScale(domain: cutoff...Date())
        }
    }
}

struct RunStatsChart: View {
    var stats: AutomationRunStats
    @Environment(\.hudTheme) private var theme

    var body: some View {
        let colors = ThemeColors(theme: theme)
        Chart(stats.daily, id: \.date) { d in
            BarMark(x: .value("Day", String(d.date.suffix(5))), y: .value("Runs", d.total - (d.failed ?? 0)))
                .foregroundStyle(colors.state(.running))
            if let failed = d.failed, failed > 0 {
                BarMark(x: .value("Day", String(d.date.suffix(5))), y: .value("Runs", failed))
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
                    Image(systemName: "line.3.horizontal.decrease").foregroundStyle(colors.secondary)
                    TextField("is:running repo:web model:opus -is:idle \"exact title\"", text: $store.filterText)
                        .textFieldStyle(.plain)
                    if !store.filterText.isEmpty {
                        Button { store.filterText = "" } label: { Image(systemName: "xmark.circle.fill") }.buttonStyle(.plain)
                        Menu("Save") {
                            Button("Save as filter") { store.saveCurrentFilter(named: store.filterText) }
                        }
                        .menuStyle(.borderlessButton).fixedSize()
                    }
                }
                .padding(10)
                .background(colors.panel)
                Text("\(sessions.count) droids").font(colors.font(.caption2)).foregroundStyle(colors.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(.vertical, 4)
                ScrollView {
                    LazyVStack(spacing: 6) {
                        if sessions.isEmpty { EmptyHUDState() }
                        ForEach(sessions) { s in
                            SessionCard(session: s, isSelected: store.selectedSessionId == s.id)
                        }
                    }
                    .padding(10)
                }
            }
            .frame(minWidth: 340, idealWidth: 420)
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
            .frame(minWidth: 400)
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
                    Text("No automations on this account.").foregroundStyle(colors.secondary).padding()
                }
                ForEach(store.snapshot.automations) { info in
                    let a = info.automation
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Circle().fill(a.isActive ? colors.state(.running) : colors.idleColor).frame(width: 8, height: 8)
                            Text(a.name).font(colors.font(.headline)).foregroundStyle(colors.text)
                            Chip(text: a.triggerType ?? "manual", systemImage: "bolt")
                            if !a.isActive { Chip(text: a.status ?? "paused", tint: colors.state(.needsInput)) }
                            Spacer()
                            if let next = a.nextExpectedRunAt {
                                TimelineView(.periodic(from: .now, by: 30)) { ctx in
                                    Text("next \(HUDFormat.relative(Date(epochMillis: next), now: ctx.date))")
                                }
                                .font(colors.font(.caption)).foregroundStyle(colors.secondary)
                            }
                            Button { if let url = FactoryLinks.automation(a.id, webBase: store.activeProfile.webBaseURL) { NSWorkspace.shared.open(url) } } label: {
                                Image(systemName: "safari")
                            }
                            .buttonStyle(.plain).help("Open in Factory")
                        }
                        HStack(spacing: 12) {
                            Label(CronDescriber.describe(a.schedule), systemImage: "calendar")
                            if let runs = a.runCount { Label("\(runs) runs", systemImage: "number") }
                            if let comp = a.computerName { Label(comp, systemImage: "desktopcomputer") }
                            if let rate = info.successRate { Label(HUDFormat.percent(rate), systemImage: "checkmark.seal") }
                        }
                        .font(colors.font(.caption)).foregroundStyle(colors.secondary)
                        HStack(spacing: 3) {
                            ForEach(info.recentRuns.reversed()) { r in
                                RoundedRectangle(cornerRadius: 2)
                                    .fill(r.outcome == .success ? colors.state(.running) : (r.outcome == .failure ? colors.danger : colors.state(.queued)))
                                    .frame(width: 10, height: 18)
                                    .help(runHelp(r))
                                    .onTapGesture { store.openInFactory(r.sessionId) }
                            }
                        }
                        if let fail = info.recentRuns.first(where: { $0.outcome == .failure }), let msg = fail.errorMessage ?? fail.failureReason {
                            Label(msg, systemImage: "exclamationmark.triangle.fill").font(colors.font(.caption)).foregroundStyle(colors.danger).lineLimit(2)
                        }
                    }
                    .padding(12)
                    .background(colors.panel, in: RoundedRectangle(cornerRadius: theme.cornerRadius))
                }
            }
            .padding(16)
        }
    }

    private func runHelp(_ r: AutomationRun) -> String {
        var text = "\(r.outcome?.rawValue ?? r.status.rawValue) · \(HUDFormat.relative(Date(timeIntervalSince1970: r.startedAt / 1000)))"
        if let d = r.duration { text += " · \(HUDFormat.duration(d))" }
        if let msg = r.errorMessage { text += "\n\(msg)" }
        return text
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
                    Text("No computers registered to this account.").foregroundStyle(colors.secondary).padding()
                }
                ForEach(store.snapshot.computers) { c in
                    let online = c.isOnline()
                    let droids = store.snapshot.sessions.filter { $0.computerId == c.id && $0.isActive }
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Image(systemName: !c.isHealthy ? "xmark.octagon.fill" : "desktopcomputer")
                                .foregroundStyle(!c.isHealthy ? colors.danger : (online ? colors.state(.running) : colors.secondary))
                            Text(c.name).font(colors.font(.headline)).foregroundStyle(colors.text)
                            Chip(text: c.providerStatus ?? c.status ?? "unknown")
                            if let p = c.providerType { Chip(text: p) }
                            Spacer()
                            if !droids.isEmpty { Chip(text: "\(droids.count) active droids", systemImage: "bolt.fill", tint: colors.state(.running)) }
                            if let seen = c.lastSeenAt { RelativeText(date: Date(timeIntervalSince1970: seen / 1000)).font(.caption).foregroundStyle(colors.secondary) }
                        }
                        if let disk = c.disk {
                            HStack {
                                Text("Disk").font(colors.font(.caption)).foregroundStyle(colors.secondary).frame(width: 40, alignment: .leading)
                                ProgressView(value: disk.usedFraction).tint(disk.usedFraction > 0.9 ? colors.danger : colors.accent)
                                Text("\(HUDFormat.bytes(disk.availBytes)) free").font(colors.font(.caption2)).foregroundStyle(colors.secondary)
                            }
                        }
                        if selected == c.id {
                            if metrics.isEmpty {
                                Text("No recent metrics.").font(colors.font(.caption)).foregroundStyle(colors.secondary)
                            } else {
                                HStack(spacing: 20) {
                                    VStack(alignment: .leading) {
                                        Text("CPU %").font(colors.font(.caption2)).foregroundStyle(colors.secondary)
                                        SparklineView(values: metrics.map(\.cpuUsedPct), color: colors.state(.running)).frame(height: 40)
                                    }
                                    VStack(alignment: .leading) {
                                        Text("Memory").font(colors.font(.caption2)).foregroundStyle(colors.secondary)
                                        SparklineView(values: metrics.map { $0.memTotal > 0 ? $0.memUsed / $0.memTotal : 0 }, color: colors.accent).frame(height: 40)
                                    }
                                }
                            }
                        }
                    }
                    .padding(12)
                    .background(colors.panel, in: RoundedRectangle(cornerRadius: theme.cornerRadius))
                    .contentShape(Rectangle())
                    .onTapGesture {
                        selected = selected == c.id ? nil : c.id
                        metrics = []
                        if let id = selected { Task { metrics = await store.metrics(for: id) } }
                    }
                }
            }
            .padding(16)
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
            List(results) { r in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        let s = store.snapshot.session(r.sessionId)
                        if let s { PulsingDot(state: s.state) }
                        Text(s?.title ?? "Session \(r.sessionId.prefix(8))").font(colors.font(.headline))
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
