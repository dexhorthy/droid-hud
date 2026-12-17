#if os(macOS)
import SwiftUI
import AppKit
import DroidHUDCore

/// A sidebar rather than a TabView: on macOS 26 a TabView's tab bar can't fit seven
/// labelled tabs in this width and hides all of them behind a ">>" overflow menu.
struct SettingsView: View {
    @EnvironmentObject var store: HUDStore
    @State private var pane: Pane? = Pane.requestedAtLaunch ?? .general

    enum Pane: String, CaseIterable, Identifiable {
        case general = "General", apiKeys = "API Keys", hud = "HUD", look = "Look & Sound"
        case notifications = "Notifications", integrations = "Integrations", advanced = "Advanced"
        var id: String { rawValue }

        /// `--settings-pane=look` opens Settings at a pane (matched on the start of its name), for screenshots and QA.
        static var requestedAtLaunch: Pane? {
            guard let arg = ProcessInfo.processInfo.arguments.first(where: { $0.hasPrefix("--settings-pane=") }) else { return nil }
            let name = arg.dropFirst("--settings-pane=".count).lowercased()
            return allCases.first { $0.rawValue.lowercased().hasPrefix(name) }
        }

        var icon: String {
            switch self {
            case .general: return "gearshape"
            case .apiKeys: return "key"
            case .hud: return "rectangle.on.rectangle"
            case .look: return "paintpalette"
            case .notifications: return "bell"
            case .integrations: return "square.grid.2x2"
            case .advanced: return "slider.horizontal.3"
            }
        }
    }

    var body: some View {
        let theme = store.theme
        let colors = ThemeColors(theme: theme)
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(Pane.allCases) { p in
                    let selected = (pane ?? .general) == p
                    Button { pane = p } label: {
                        Text(p.rawValue).hudLabel(colors, size: 10)
                            .foregroundStyle(selected ? colors.text : colors.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.horizontal, 8)
                            .frame(height: 28)
                            .background(selected ? colors.selection : .clear, in: RoundedRectangle(cornerRadius: 4))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(selected ? .isSelected : [])
                }
                Spacer()
            }
            .padding(.horizontal, 10)
            .padding(.top, 12)
            .frame(width: 180)
            .frame(maxHeight: .infinity)
            Rectangle().fill(colors.border).frame(width: 1)
            content
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding()
        }
        .frame(width: 740, height: 500)
        .background(colors.background)
        .hudTheme(theme)
        .tint(colors.accent)
        .preferredColorScheme(theme.prefersDark ? .dark : .light)
        .hudVisuals()
    }
    @ViewBuilder private var content: some View {
        switch pane ?? .general {
        case .general: GeneralSettings()
        case .apiKeys: APIKeySettings()
        case .hud: HUDSettings()
        case .look: AppearanceSettings()
        case .notifications: NotificationSettingsTab()
        case .integrations: IntegrationsSettings()
        case .advanced: AdvancedSettings()
        }
    }
}

// MARK: General

private struct GeneralSettings: View {
    @EnvironmentObject var store: HUDStore
    @State private var launchAtLogin = LaunchAtLogin.isEnabled
    @State private var launchError: String?

    var body: some View {
        Form {
            HUDSection("Setup") {
                LabeledContent("Welcome and setup") {
                    Button("Show Welcome Again…") { AppDelegate.shared?.showOnboarding() }
                }
                Text("Walks through the API key, a connection test, theme, HUD position and hotkey.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            HUDSection("Startup") {
                Toggle("Launch Droid HUD at login", isOn: $launchAtLogin)
                    .onChange(of: launchAtLogin) { _, enabled in
                        launchError = LaunchAtLogin.set(enabled)
                        launchAtLogin = LaunchAtLogin.isEnabled
                    }
                if let launchError { Text(launchError).font(.caption).foregroundStyle(.red) }
            }
            HUDSection("Menu bar") {
                Picker("Show", selection: $store.settings.menuBarStyle) {
                    ForEach(MenuBarStyle.allCases) { Text($0.label).tag($0) }
                }
                Toggle("Animate the icon (pulse when a droid needs you, orbit while one works)", isOn: $store.settings.pulseMenuBar)
            }
            HUDSection("Keyboard") {
                Toggle("Enable global hotkeys", isOn: $store.settings.hotkeyEnabled)
                Picker("Show or hide the HUD", selection: $store.settings.hudHotkey) {
                    ForEach(HUDHotkey.presets) { Text($0.display).tag($0) }
                }
                .disabled(!store.settings.hotkeyEnabled)
                LabeledContent("Command palette", value: "⌥⌘K")
                LabeledContent("Jump to next droid that needs you", value: "⌥⌘J")
                LabeledContent("Open menu bar popover", value: "⌥⌘B")
            }
            HUDSection("Behaviour") {
                Toggle("Demo mode (simulated droids, no API calls)", isOn: $store.settings.demoMode)
                Toggle("Confirm before granting “always allow” permissions", isOn: $store.settings.confirmBroadGrants)
                Toggle("Celebrate when every droid is done", isOn: $store.settings.celebrateAllClear)
                Picker("Default sort", selection: $store.settings.sort) {
                    ForEach(SessionSort.allCases) { Text($0.label).tag($0) }
                }
            }
            UpdateSettingsSection()
        }
        .hudForm()
    }
}

// MARK: API keys

private struct APIKeySettings: View {
    @EnvironmentObject var store: HUDStore
    @State private var selection: UUID?
    @State private var keyDraft = ""
    @State private var testResult: String?
    @State private var testing = false
    @State private var diagnostics: [DiagnosticCheck] = []
    @State private var diagnosing = false

    private var selectedIndex: Int? {
        store.settings.profiles.firstIndex { $0.id == (selection ?? store.settings.activeProfileId) }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading) {
                List(selection: $selection) {
                    ForEach(store.settings.profiles) { profile in
                        HStack {
                            Circle().fill(Color(hex: profile.accentHex)).frame(width: 8, height: 8)
                            Text(profile.name)
                            Spacer()
                            if profile.id == store.settings.activeProfileId {
                                Image(systemName: "checkmark").foregroundStyle(.secondary)
                            }
                        }
                        .tag(profile.id)
                    }
                }
                .frame(width: 170)
                HStack {
                    Button { addProfile() } label: { Image(systemName: "plus") }
                    Button { removeProfile() } label: { Image(systemName: "minus") }
                        .disabled(store.settings.profiles.count <= 1)
                }
                .buttonStyle(.borderless)
            }
            if let i = selectedIndex {
                profileEditor(index: i)
            }
        }
        .onAppear { selection = store.settings.activeProfileId }
        .onChange(of: selection) { _, _ in keyDraft = ""; testResult = nil }
    }

    private func profileEditor(index i: Int) -> some View {
        let profile = store.settings.profiles[i]
        let isActive = profile.id == store.settings.activeProfileId
        return Form {
            profileSection(index: i, isActive: isActive)
            keySection(profile, isActive: isActive)
            if isActive { diagnosticsSection }
        }
        .hudForm()
    }

    private func profileSection(index i: Int, isActive: Bool) -> some View {
        HUDSection("Profile") {
            TextField("Name", text: $store.settings.profiles[i].name)
            TextField("API base URL", text: $store.settings.profiles[i].baseURL)
            TextField("Web app URL", text: $store.settings.profiles[i].webBaseURL)
            TextField("Org ID (optional)", text: orgIdBinding(index: i))
            if !isActive {
                let id = store.settings.profiles[i].id
                Button("Use this profile") { store.switchProfile(id) }
            }
        }
    }

    private func orgIdBinding(index i: Int) -> Binding<String> {
        Binding(get: { store.settings.profiles[i].orgId ?? "" },
                set: { store.settings.profiles[i].orgId = $0.nilIfEmpty })
    }

    private func keySection(_ profile: APIProfile, isActive: Bool) -> some View {
        HUDSection("Factory API key") {
            LabeledContent("Stored in Keychain", value: store.maskedKey(profile) ?? "None")
            if isActive, let source = store.credentialSource {
                LabeledContent("Currently using", value: source.label)
            }
            SecureField("Paste a key to replace it", text: $keyDraft)
            if !keyDraft.isEmpty && !CredentialResolver.looksLikeAPIKey(keyDraft) {
                Text("That doesn't look like a Factory API key.").font(.caption).foregroundStyle(.orange)
            }
            HStack {
                Button("Save to Keychain") {
                    let ok = store.saveAPIKey(keyDraft, for: profile)
                    testResult = ok ? "Saved." : "Couldn't write to the Keychain."
                    keyDraft = ""
                }
                .disabled(keyDraft.isEmpty)
                Button("Test") { test(profile) }.disabled(testing)
                Button("Remove", role: .destructive) {
                    _ = store.saveAPIKey("", for: profile)
                    testResult = "Removed from Keychain."
                }
                .disabled(!store.hasStoredKey(profile))
                if testing { ProgressView().controlSize(.small) }
            }
            if let testResult { Text(testResult).font(.caption).foregroundStyle(.secondary) }
            if let url = FactoryLinks.apiKeys(webBase: profile.webBaseURL) {
                Link("Create a key in Factory…", destination: url).font(.caption)
            }
            Text("Keys are kept in the macOS Keychain. Droid HUD also reads FACTORY_API_KEY from the environment or ~/.env, and ~/.config/droid-hud/config.json.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var diagnosticsSection: some View {
        HUDSection("Diagnostics") {
            HStack {
                Button("Run checks") { diagnose() }.disabled(diagnosing)
                if diagnosing { ProgressView().controlSize(.small) }
            }
            ForEach(diagnostics) { check in
                HStack(alignment: .firstTextBaseline) {
                    Image(systemName: icon(check.status)).foregroundStyle(color(check.status))
                    Text(check.name).frame(width: 90, alignment: .leading)
                    Text(check.detail).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                }
            }
        }
    }

    private func test(_ profile: APIProfile) {
        testing = true
        testResult = nil
        let draft = keyDraft
        Task {
            let result = await store.testKey(draft, profile: profile)
            testing = false
            switch result {
            case .success(let who): testResult = "Works. Signed in as \(who.userId)."
            case .failure(let error): testResult = "Failed: \(error.description)"
            }
        }
    }

    private func diagnose() {
        diagnosing = true
        Task {
            diagnostics = await store.runDiagnostics()
            diagnosing = false
        }
    }

    private func icon(_ s: DiagnosticCheck.Status) -> String {
        switch s {
        case .ok: return "checkmark.circle.fill"
        case .warn: return "exclamationmark.triangle.fill"
        case .fail: return "xmark.octagon.fill"
        }
    }

    private func color(_ s: DiagnosticCheck.Status) -> Color {
        switch s {
        case .ok: return .green
        case .warn: return .orange
        case .fail: return .red
        }
    }

    private func addProfile() {
        let accents = ["#7C5CFF", "#FF7A1A", "#2ECC71", "#3DA5FF", "#FF4D8D"]
        let profile = APIProfile(name: "Profile \(store.settings.profiles.count + 1)",
                                 accentHex: accents[store.settings.profiles.count % accents.count])
        store.settings.profiles.append(profile)
        selection = profile.id
    }

    private func removeProfile() {
        guard let i = selectedIndex, store.settings.profiles.count > 1 else { return }
        let removed = store.settings.profiles.remove(at: i)
        _ = Keychain.delete(account: removed.keychainAccount)
        if removed.id == store.settings.activeProfileId, let first = store.settings.profiles.first {
            store.switchProfile(first.id)
        }
        selection = store.settings.activeProfileId
    }
}

// MARK: HUD

private struct HUDSettings: View {
    @EnvironmentObject var store: HUDStore

    var body: some View {
        Form {
            HUDSection("Look") {
                Picker("Theme", selection: $store.settings.themeId) {
                    ForEach(HUDTheme.all, id: \.id) { theme in
                        HStack {
                            Circle().fill(Color(hex: theme.accent)).frame(width: 8, height: 8)
                            Text(theme.name)
                        }
                        .tag(theme.id)
                    }
                }
                LabeledContent("Opacity") {
                    Slider(value: $store.settings.hudOpacity, in: HUDOpacity.range)
                    Text(HUDFormat.percent(store.settings.hudOpacity)).monospacedDigit().frame(width: 44)
                }
                Picker("View", selection: $store.settings.hudModeId) {
                    ForEach(ModeRegistry.modes) { Label($0.name, systemImage: $0.symbol).tag($0.id) }
                }
                Picker("Window size", selection: $store.settings.hudSizePreset) {
                    ForEach(HUDSizePreset.allCases) { Text($0.label).tag($0) }
                }
                Toggle("Attract mode: cycle through views", isOn: $store.settings.attract.enabled)
                Picker("Cycle every", selection: $store.settings.attract.interval) {
                    ForEach(AttractSettings.intervalChoices, id: \.self) { Text("\(Int($0)) seconds").tag($0) }
                }
                .disabled(!store.settings.attract.enabled)
            }
            HUDSection("Window") {
                Toggle("Show the HUD", isOn: $store.settings.hudVisible)
                Toggle("Click-through (mouse passes to windows below)", isOn: $store.settings.clickThrough)
                Toggle("Show on every Space and over full-screen apps", isOn: $store.settings.hudOnAllSpaces)
                Picker("Snap to corner", selection: $store.settings.hudCorner) {
                    ForEach(HUDCorner.allCases) { Text($0.label).tag($0) }
                }
            }
            HUDSection("Content") {
                Stepper("Show up to \(store.settings.hudMaxRows) droids", value: $store.settings.hudMaxRows, in: 3...30)
                Toggle("Hide idle droids", isOn: $store.settings.hideIdleInHUD)
                Toggle("Show repository in compact rows", isOn: $store.settings.compactRowsShowRepo)
            }
        }
        .hudForm()
    }
}

// MARK: Notifications

private struct NotificationSettingsTab: View {
    @EnvironmentObject var store: HUDStore

    var body: some View {
        Form {
            Section {
                Toggle("Send notifications", isOn: $store.settings.notifications.enabled)
                Toggle("Only for pinned droids", isOn: $store.settings.notifications.onlyPinned)
                Toggle("Play sounds", isOn: $store.settings.notifications.playSounds)
                Toggle("Speak alerts out loud", isOn: $store.settings.notifications.speak)
            }
            HUDSection("Notify me when") {
                ForEach(HUDEventKind.allCases, id: \.self) { kind in
                    Toggle(kind.label, isOn: Binding(
                        get: { store.settings.notifications.kinds.contains(kind) },
                        set: { on in
                            if on { store.settings.notifications.kinds.insert(kind) }
                            else { store.settings.notifications.kinds.remove(kind) }
                        }))
                }
            }
            .disabled(!store.settings.notifications.enabled)
            HUDSection("Quiet hours") {
                Toggle("Hold notifications during quiet hours", isOn: $store.settings.notifications.quietHours.enabled)
                minutePicker("From", $store.settings.notifications.quietHours.startMinute)
                minutePicker("Until", $store.settings.notifications.quietHours.endMinute)
                Toggle("Still alert when a droid needs me", isOn: $store.settings.notifications.urgentBreaksQuiet)
            }
            .disabled(!store.settings.notifications.enabled)
            WatchdogSection()
            HUDSection("Muted droids") {
                if store.settings.muted.isEmpty {
                    Text("None. Mute a droid from its context menu.").foregroundStyle(.secondary)
                } else {
                    Text("\(store.settings.muted.count) muted")
                    Button("Unmute all") { store.settings.muted.removeAll() }
                }
            }
        }
        .hudForm()
    }

    private func minutePicker(_ title: String, _ minutes: Binding<Int>) -> some View {
        DatePicker(title, selection: Binding(
            get: {
                Calendar.current.date(bySettingHour: minutes.wrappedValue / 60, minute: minutes.wrappedValue % 60,
                                      second: 0, of: Date()) ?? Date()
            },
            set: { date in
                let c = Calendar.current.dateComponents([.hour, .minute], from: date)
                minutes.wrappedValue = (c.hour ?? 0) * 60 + (c.minute ?? 0)
            }), displayedComponents: .hourAndMinute)
    }
}

/// Stuck-droid and credit-budget alerts.
private struct WatchdogSection: View {
    @EnvironmentObject var store: HUDStore

    var body: some View {
        HUDSection("Watchdogs") {
            Toggle("Warn when a running droid goes quiet", isOn: stallEnabled)
            if let stall = store.settings.watch.stallAfter {
                Stepper("After \(Int(stall / 60)) minutes without activity", value: stallMinutes(stall), in: 5...240, step: 5)
            }
            Toggle("Remind me when a droid keeps waiting on me", isOn: remindEnabled)
            if let remind = store.settings.watch.remindAfter {
                Stepper("After \(Int(remind / 60)) minutes", value: remindMinutes(remind), in: 5...120, step: 5)
            }
            Toggle("Daily credit budget", isOn: budgetEnabled)
            if let budget = store.settings.watch.dailyCreditBudget {
                TextField("Alert at (credits per day)", value: budgetValue(budget), format: .number)
                Text(budgetUsage(budget)).font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    private var stallEnabled: Binding<Bool> {
        Binding(get: { store.settings.watch.stallAfter != nil },
                set: { store.settings.watch.stallAfter = $0 ? 20 * 60 : nil })
    }

    private func stallMinutes(_ stall: TimeInterval) -> Binding<Double> {
        Binding(get: { stall / 60 }, set: { store.settings.watch.stallAfter = $0 * 60 })
    }

    private var remindEnabled: Binding<Bool> {
        Binding(get: { store.settings.watch.remindAfter != nil },
                set: { store.settings.watch.remindAfter = $0 ? 15 * 60 : nil })
    }

    private func remindMinutes(_ remind: TimeInterval) -> Binding<Double> {
        Binding(get: { remind / 60 }, set: { store.settings.watch.remindAfter = $0 * 60 })
    }

    private var budgetEnabled: Binding<Bool> {
        Binding(get: { store.settings.watch.dailyCreditBudget != nil },
                set: { on in
                    let suggested: Double = max(store.stats.creditsToday * 2, 10_000_000)
                    store.settings.watch.dailyCreditBudget = on ? suggested : nil
                })
    }

    private func budgetValue(_ budget: Double) -> Binding<Double> {
        Binding(get: { budget }, set: { store.settings.watch.dailyCreditBudget = max($0, 1) })
    }

    private func budgetUsage(_ budget: Double) -> String {
        "Used today so far: \(HUDFormat.credits(store.stats.creditsToday)) (\(HUDFormat.credits(budget)) budget)"
    }
}

// MARK: Advanced

private struct AdvancedSettings: View {
    @EnvironmentObject var store: HUDStore

    var body: some View {
        Form {
            HUDSection("Polling") {
                interval("While droids are running", $store.settings.scheduler.activeInterval, 2...60)
                interval("While everything is idle", $store.settings.scheduler.idleInterval, 5...300)
                interval("While the HUD is hidden", $store.settings.scheduler.backgroundInterval, 15...600)
                interval("Computers and automations", $store.settings.scheduler.fleetInterval, 15...600)
                interval("Longest backoff after errors", $store.settings.scheduler.maxBackoff, 30...900)
                Button("Restore defaults") { store.settings.scheduler = PollScheduler() }
            }
            HUDSection("Data") {
                Toggle("Include subagent sessions", isOn: $store.settings.includeSubagents)
                Stepper("Track up to \(store.settings.maxSessions) sessions", value: $store.settings.maxSessions, in: 25...1000, step: 25)
            }
            HUDSection("Saved filters") {
                ForEach(store.settings.savedFilters) { filter in
                    HStack {
                        Text(filter.name)
                        Spacer()
                        Text(filter.query).font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary)
                        Button {
                            store.settings.savedFilters.removeAll { $0.id == filter.id }
                        } label: { Image(systemName: "trash") }
                        .buttonStyle(.borderless)
                    }
                }
                Button("Reset to defaults") { store.settings.savedFilters = SavedFilter.defaults }
            }
            HUDSection("Reset") {
                Button("Clear pins and mutes") {
                    store.settings.pinned.removeAll()
                    store.settings.muted.removeAll()
                }
                Button("Reset all settings", role: .destructive) {
                    let profiles = store.settings.profiles
                    let active = store.settings.activeProfileId
                    var fresh = AppSettings()
                    fresh.profiles = profiles
                    fresh.activeProfileId = active
                    store.settings = fresh
                }
            }
        }
        .hudForm()
    }

    private func interval(_ title: String, _ value: Binding<TimeInterval>, _ range: ClosedRange<TimeInterval>) -> some View {
        Stepper(value: value, in: range, step: range.lowerBound < 5 ? 1 : 5) {
            LabeledContent(title, value: HUDFormat.duration(value.wrappedValue))
        }
    }
}
/// A settings section with Factory's uppercase mono header and flat hairline rows.
struct HUDSection<Content: View>: View {
    var title: String
    @ViewBuilder var content: Content
    @Environment(\.hudTheme) private var theme

    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        let colors = ThemeColors(theme: theme)
        Section {
            content
                .listRowBackground(colors.panel)
                .listRowSeparatorTint(colors.border)
        } header: {
            Text(title).hudLabel(colors, size: 10).foregroundStyle(colors.tertiary)
        }
    }
}

extension View {
    /// Grouped settings form on the theme's flat background instead of the system's grey.
    func hudForm() -> some View {
        formStyle(.grouped).scrollContentBackground(.hidden)
    }
}
#endif
