#if os(macOS)
import AppKit
import Combine
import DroidHUDCore
import SwiftUI

/// The app's single source of truth: wraps a `HUDEngine`, keeps user state (pins, mutes,
/// filters, settings) and performs actions against the API.
@MainActor
final class HUDStore: ObservableObject {
    @Published private(set) var snapshot: HUDSnapshot = .empty {
        didSet { droidTitles = DroidTitles(ModeDroid.from(snapshot.sessions, in: snapshot)) }
    }
    /// Shared-prefix rules for every droid in the snapshot, for views outside `ModeContext` (session cards).
    private(set) var droidTitles = DroidTitles([])
    @Published private(set) var connection: ConnectionState = .connecting
    @Published private(set) var history = ActivityHistory()
    @Published private(set) var feed: [HUDEvent] = []
    @Published private(set) var credentialSource: CredentialSource?
    @Published private(set) var lastUpdated: Date?
    @Published private(set) var isRefreshing = false
    /// The error behind the last failed refresh, so empty states can tell a rate limit from an outage.
    @Published private(set) var lastError: APIError?
    @Published var settings: AppSettings { didSet { settingsChanged(from: oldValue) } }
    @Published var filterText = ""
    @Published var selectedSessionId: String?
    @Published var toast: Toast?
    @Published var allClearFlash = false
    /// Droids celebrating right now (just finished or opened a pull request), by session id.
    @Published var celebrations: [String: Celebration] = [:]

    /// Called with each batch of new events (notifications, sounds).
    var onEvents: (([HUDEvent]) -> Void)?
    /// Called when the HUD panel should change visibility.
    var onHUDVisibilityChange: ((Bool) -> Void)?

    private var engine: HUDEngine?
    private var client: FactoryClient?
    private var updatesTask: Task<Void, Never>?
    private(set) var demoWorld: DemoWorld?
    /// Cycles the HUD through view modes while `settings.attract.enabled`.
    let attract = AttractController()
    /// Recent tool calls for view modes that show activity.
    let toolFeed = ToolEventFeed()

    struct Toast: Identifiable, Equatable {
        let id = UUID()
        var text: String
        var isError: Bool
    }

    /// Nothing was saved before this launch.
    let isFirstLaunch: Bool

    init() {
        isFirstLaunch = AppSettings.isFirstLaunch
        settings = AppSettings.load()
        let args = ProcessInfo.processInfo.arguments
        if args.contains("--demo") || DemoProfile.fromArguments(args) != nil { settings.demoMode = true }
        if let cycle = AttractSettings.fromArguments(ProcessInfo.processInfo.arguments) { settings.attract = cycle }
        themeOverride = HUDTheme.launchOverride(arguments: ProcessInfo.processInfo.arguments,
                                                environment: ProcessInfo.processInfo.environment)?.id
        HUDTextScale.current = settings.visuals.textSize.scale
        // Redraw when the user flips Increase Contrast or Reduce Motion in System Settings.
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
                                                          object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.objectWillChange.send() }
        }
        attract.bind(self)
        reconnectWatcher = ReconnectWatcher { [weak self] in
            guard let self, !self.connection.isHealthy, let engine = self.engine else { return }
            Task { await engine.refreshNow() }
        }
    }

    private var reconnectWatcher: ReconnectWatcher?

    /// Theme id from `--theme` / `DROIDHUD_THEME`. It wins over `settings.themeId` for this process and is
    /// never saved; picking a theme in the app clears it.
    var themeOverride: String?

    var theme: HUDTheme {
        guard let id = themeOverride else { return HUDStore.resolvedTheme(settings) }
        var s = settings
        s.themeId = id
        return HUDStore.resolvedTheme(s)
    }
    var stats: HUDStats { HUDStats(snapshot: snapshot) }
    var activeProfile: APIProfile { settings.activeProfile }

    var queryContext: SessionQuery.Context {
        var ctx = SessionQuery.Context(pinned: settings.pinned, muted: settings.muted,
                                       workstreamTitles: Dictionary(snapshot.workstreams.map { ($0.id, $0.title) }, uniquingKeysWith: { a, _ in a }))
        if let stall = settings.watch.stallAfter { ctx.stallAfter = stall }
        return ctx
    }

    /// Sessions after the filter box and sort order, pinned first.
    var visibleSessions: [DroidSession] {
        let filtered = SessionQuery(filterText).filter(snapshot.sessions, context: queryContext)
        return settings.sort.sort(filtered, pinned: settings.pinned)
    }

    /// What the floating HUD shows.
    var hudSessions: [DroidSession] {
        var list = visibleSessions.filter { $0.state != .archived }
        if settings.hideIdleInHUD { list = list.filter { $0.isActive || settings.pinned.contains($0.id) } }
        return list
    }

    // MARK: Lifecycle

    func start() {
        restartEngine()
    }

    func restartEngine() {
        updatesTask?.cancel()
        let old = engine
        Task { await old?.stop() }
        engine = nil
        client = nil
        snapshot = .empty
        history = ActivityHistory()
        lastError = nil
        if settings.demoMode {
            toolFeed.setSource(.demo { [weak self] in self?.modeDroids ?? [] })
        } else {
            toolFeed.setSource(.live(root: ToolEventFeed.defaultRoot))
        }

        let newClient: FactoryClient
        if settings.demoMode {
            let droids = ProcessInfo.processInfo.arguments.lazy.compactMap { $0.hasPrefix("--demo-droids=") ? Int($0.dropFirst(14)) : nil }.first
            let world = DemoWorld(seed: UInt64(Date().timeIntervalSince1970), droids: droids,
                                  profile: DemoProfile.fromArguments(ProcessInfo.processInfo.arguments) ?? .story)
            demoWorld = world
            newClient = DemoTransport.client(world: world)
            credentialSource = .demo
        } else {
            let profile = settings.activeProfile
            let keychainKey = Keychain.read(account: profile.keychainAccount)
            guard let resolved = CredentialResolver.resolve(keychainKey: keychainKey, baseURLOverride: profile.baseURL,
                                                            orgId: profile.orgId) else {
                credentialSource = nil
                connection = .noKey
                return
            }
            credentialSource = resolved.source
            newClient = FactoryClient(credentials: resolved.credentials)
        }
        newClient.userAgent = "DroidHUD/\(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "dev") (macOS)"
        client = newClient

        var options = LoaderOptions()
        options.includeSubagents = settings.includeSubagents
        options.maxSessions = settings.maxSessions
        let engine = HUDEngine(loader: SnapshotLoader(client: newClient, options: options), scheduler: settings.scheduler,
                               isDemo: settings.demoMode)
        let thresholds = settings.watch
        self.engine = engine
        connection = settings.demoMode ? .demo : .connecting
        updatesTask = Task { [weak self] in
            let stream = await engine.updates()
            await engine.setHUDVisible(self?.settings.hudVisible ?? true)
            await engine.setThresholds(thresholds)
            await engine.start()
            for await update in stream {
                guard let self, !Task.isCancelled else { break }
                self.apply(update)
            }
        }
    }

    private func apply(_ update: HUDEngine.Update) {
        let wasBusy = snapshot.sessions.contains { $0.isActive }
        snapshot = update.snapshot
        connection = update.connection
        lastError = update.lastError
        history = update.history
        isRefreshing = false
        if update.lastError == nil { lastUpdated = Date() }
        if !update.events.isEmpty {
            feed = Array((update.events.reversed() + feed).prefix(200))
            onEvents?(update.events)
            celebrate(update.events)
        }
        let nowBusy = snapshot.sessions.contains { $0.isActive }
        if wasBusy && !nowBusy && settings.celebrateAllClear && lastUpdated != nil && snapshot.staleSince == nil {
            allClearFlash = true
            // A Task inherits main-actor isolation; DispatchQueue's @Sendable closure would not.
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                self?.allClearFlash = false
            }
        }
        if let id = selectedSessionId, snapshot.session(id) == nil, !snapshot.sessions.isEmpty { selectedSessionId = nil }
    }

    private func celebrate(_ events: [HUDEvent]) {
        let motion = effectiveMotion
        for c in CelebrationPolicy.celebrations(for: events, enabled: settings.visuals.celebrateFinishes) {
            guard let id = c.sessionId else { continue }
            celebrations[id] = c
            let seconds = CelebrationPolicy.duration(c.kind, level: motion)
            Task { [weak self] in
                try? await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000))
                if self?.celebrations[id]?.id == c.id { self?.celebrations[id] = nil }
            }
        }
    }

    private func settingsChanged(from old: AppSettings) {
        if old.themeId != settings.themeId { themeOverride = nil }
        settings.save()
        HUDTextScale.current = settings.visuals.textSize.scale
        let needsRestart = old.demoMode != settings.demoMode || old.activeProfileId != settings.activeProfileId
            || old.includeSubagents != settings.includeSubagents || old.maxSessions != settings.maxSessions
            || old.profiles.first(where: { $0.id == settings.activeProfileId }) != settings.activeProfile
        if needsRestart { restartEngine(); return }
        if old.scheduler != settings.scheduler, let engine { let s = settings.scheduler; Task { await engine.setScheduler(s) } }
        if old.watch != settings.watch, let engine { let t = settings.watch; Task { await engine.setThresholds(t) } }
        if old.hudVisible != settings.hudVisible {
            onHUDVisibilityChange?(settings.hudVisible)
            if let engine { let v = settings.hudVisible; Task { await engine.setHUDVisible(v) } }
        }
    }

    func refresh() {
        isRefreshing = true
        if let engine { Task { await engine.refreshNow() } } else { restartEngine() }
    }

    // MARK: Keys and profiles

    func saveAPIKey(_ key: String, for profile: APIProfile) -> Bool {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        let ok = trimmed.isEmpty ? Keychain.delete(account: profile.keychainAccount) : Keychain.write(trimmed, account: profile.keychainAccount)
        if profile.id == settings.activeProfileId { restartEngine() }
        return ok
    }

    func hasStoredKey(_ profile: APIProfile) -> Bool { Keychain.read(account: profile.keychainAccount) != nil }

    func maskedKey(_ profile: APIProfile) -> String? { Keychain.read(account: profile.keychainAccount).map(CredentialResolver.mask) }

    /// Verifies a key by calling whoami without changing the running engine.
    func testKey(_ key: String?, profile: APIProfile) async -> Result<Whoami, APIError> {
        let candidate = key?.isEmpty == false ? key : Keychain.read(account: profile.keychainAccount)
        guard let resolved = CredentialResolver.resolve(keychainKey: candidate, baseURLOverride: profile.baseURL, orgId: profile.orgId) else {
            return .failure(.missingAPIKey)
        }
        do { return .success(try await FactoryClient(credentials: resolved.credentials).whoami()) }
        catch { return .failure((error as? APIError) ?? .transport(error.localizedDescription)) }
    }

    /// A key resolves for the active profile from the Keychain, the environment or the config file.
    var hasAnyKey: Bool {
        let profile = activeProfile
        return CredentialResolver.resolve(keychainKey: Keychain.read(account: profile.keychainAccount),
                                          baseURLOverride: profile.baseURL, orgId: profile.orgId) != nil
    }

    /// Runs the doctor checks against a pasted key without saving it or touching the running engine.
    func diagnose(draftKey: String) async -> [DiagnosticCheck] {
        let profile = activeProfile
        // A non-empty draft always wins over the environment and config file, which still supply the base URL.
        guard !draftKey.isEmpty,
              let resolved = CredentialResolver.resolve(keychainKey: draftKey, baseURLOverride: profile.baseURL,
                                                        orgId: profile.orgId) else { return [] }
        return await Diagnostics.run(client: FactoryClient(credentials: resolved.credentials), source: .keychain)
    }

    /// Tests a pasted key, then saves it to the Keychain unless Factory rejected it.
    func testAndSaveKey(_ draft: String) async -> (checks: [DiagnosticCheck], saved: Bool) {
        let key = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        let checks = await diagnose(draftKey: key)
        guard OnboardingPolicy.shouldSave(after: ConnectionVerdict.from(checks)) else { return (checks, false) }
        let saved = saveAPIKey(key, for: activeProfile)
        if saved && settings.demoMode { settings.demoMode = false }
        return (checks, saved)
    }

    /// The key the active profile resolves today, masked, with where it came from.
    var currentKeyDescription: String? {
        let profile = activeProfile
        guard let resolved = CredentialResolver.resolve(keychainKey: Keychain.read(account: profile.keychainAccount),
                                                        baseURLOverride: profile.baseURL, orgId: profile.orgId) else { return nil }
        return "\(CredentialResolver.mask(resolved.credentials.apiKey)) from \(resolved.source.label)"
    }

    /// Runs the doctor checks for whatever key the active profile already resolves.
    func diagnoseCurrentKey() async -> [DiagnosticCheck] {
        let profile = activeProfile
        guard let resolved = CredentialResolver.resolve(keychainKey: Keychain.read(account: profile.keychainAccount),
                                                        baseURLOverride: profile.baseURL, orgId: profile.orgId) else { return [] }
        return await Diagnostics.run(client: FactoryClient(credentials: resolved.credentials), source: resolved.source)
    }

    /// Doubles the polling intervals after a rate limit, and says so.
    func pollLessOften() {
        let before = settings.scheduler.activeInterval
        settings.scheduler = settings.scheduler.slowedDown()
        showToast("Polling every \(HUDFormat.duration(settings.scheduler.activeInterval)) while droids run (was \(HUDFormat.duration(before)))")
    }

    func copyDigest(since: Date? = nil) {
        let start = since ?? Calendar.current.startOfDay(for: Date())
        copyToPasteboard(Digest.build(snapshot, since: start), label: "Digest")
    }

    func snooze(_ option: SnoozeOption?) {
        settings.notifications.snoozedUntil = option?.until(from: Date())
        if let until = settings.notifications.snoozedUntil {
            showToast("Notifications snoozed until \(HUDFormat.timeOfDay(until))")
        } else {
            showToast("Notifications back on")
        }
    }

    var isSnoozed: Bool { settings.notifications.isSnoozed(at: Date()) }

    /// Read-only connectivity checks for the active profile.
    func runDiagnostics() async -> [DiagnosticCheck] {
        guard let client else { return [DiagnosticCheck("API key", .fail, "No key found for \(activeProfile.name)")] }
        return await Diagnostics.run(client: client, source: credentialSource)
    }

    func switchProfile(_ id: UUID) {
        settings.demoMode = false
        settings.activeProfileId = id
    }

    // MARK: Pins, mutes, filters

    func togglePin(_ id: String) {
        if settings.pinned.contains(id) { settings.pinned.remove(id) } else { settings.pinned.insert(id) }
    }

    func toggleMute(_ id: String) {
        if settings.muted.contains(id) { settings.muted.remove(id) } else { settings.muted.insert(id) }
    }

    func isPinned(_ id: String) -> Bool { settings.pinned.contains(id) }
    func isMuted(_ id: String) -> Bool { settings.muted.contains(id) }

    func saveCurrentFilter(named name: String) {
        guard !filterText.isEmpty else { return }
        settings.savedFilters.append(SavedFilter(name: name, query: filterText))
    }

    // MARK: Actions

    func reply(to id: String, text: String) async -> Bool {
        await perform(.sendMessage, session: id, "Message sent") { try await $0.sendMessage(to: id, text: text) }
    }

    func approve(_ id: String, request: PermissionRequest, option: PermissionOption, comment: String? = nil) async -> Bool {
        guard option.isAcceptedByAPI else {
            showToast("“\(option.label)” can only be chosen in Factory. Opening it there.")
            openInFactory(id)
            return false
        }
        let note = comment?.trimmingCharacters(in: .whitespacesAndNewlines)
        // The API drops a comment sent with "cancel"; feedback on a denial goes as a message.
        let sendNoteSeparately = option.isCancel && !(note ?? "").isEmpty
        let ok = await perform(.answerPrompt, session: id, option.isCancel ? "Denied" : "Approved: \(option.label)") {
            try await $0.answer(session: id, requestId: request.requestId,
                                with: .option(option.value, comment: sendNoteSeparately ? nil : note))
        }
        if ok && sendNoteSeparately, let note { _ = await reply(to: id, text: note) }
        return ok
    }

    /// Allows the droid's pending permission prompt once, the safest "yes".
    func allowOnce(_ id: String) async {
        guard case .permission(let p)? = snapshot.session(id)?.elicitations.first, let once = p.allowOnceOption else {
            showToast("Nothing to allow for this droid")
            return
        }
        _ = await approve(id, request: p, option: once)
    }

    func answer(_ id: String, request: AskUserRequest, answers: [Int: String]) async -> Bool {
        let items = request.questions.map { q in
            ElicitationAnswerItem(index: q.index, question: q.question, answer: answers[q.index] ?? "")
        }
        return await perform(.answerPrompt, session: id, "Answer sent") {
            try await $0.answer(session: id, requestId: request.requestId, with: .answers(items))
        }
    }

    func dismiss(_ id: String, request: AskUserRequest) async -> Bool {
        await perform(.answerPrompt, session: id, "Question dismissed") {
            try await $0.answer(session: id, requestId: request.requestId, with: .cancel)
        }
    }

    func interrupt(_ id: String) async -> Bool {
        await perform(.interrupt, session: id, "Interrupted") { try await $0.interrupt(id) }
    }

    func messages(for id: String, limit: Int = 30) async -> [SessionMessage] {
        guard let client else { return [] }
        guard let page = try? await client.messages(of: id, limit: limit) else { return [] }
        return Array(page.messages.reversed())
    }

    func search(_ query: String) async -> Result<[SearchSessionResult], APIError> {
        guard let client else { return .failure(.missingAPIKey) }
        do { return .success(try await client.search(query, limit: 25)) }
        catch { return .failure((error as? APIError) ?? .transport(error.localizedDescription)) }
    }

    func metrics(for computerId: String) async -> [ComputerMetricSample] {
        guard let client else { return [] }
        return (try? await client.computerMetrics(computerId, since: Date().addingTimeInterval(-3600))) ?? []
    }

    func automationRuns(_ id: String) async -> [AutomationRun] {
        guard let client else { return [] }
        return (try? await client.automationRuns(id, limit: 25)) ?? []
    }

    /// Usage, readiness, wikis and environments for the dashboard's Workspace page; nil when not connected.
    func loadWorkspace() async -> WorkspaceOverview? {
        guard let client else { return nil }
        return await WorkspaceLoader(client: client).load()
    }

    /// Runs one write. On failure it says what happened and, when Factory is the place to
    /// finish the job, opens the session there rather than leaving a dead button.
    private func perform<T>(_ kind: WriteAction, session id: String, _ success: String,
                            _ action: @escaping (FactoryClient) async throws -> T) async -> Bool {
        guard let client else { showToast("Not connected", error: true); return false }
        do {
            _ = try await action(client)
            showToast(success)
            refresh()
            return true
        } catch {
            let failure = WriteFailure((error as? APIError) ?? .transport(error.localizedDescription))
            showToast(failure.message(for: kind), error: true)
            if failure.shouldOpenInFactory { openInFactory(id) }
            refresh()
            return false
        }
    }

    func showToast(_ text: String, error: Bool = false) {
        let t = Toast(text: text, isError: error)
        toast = t
        Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_000_000_000)
            if self?.toast == t { self?.toast = nil }
        }
    }

    // MARK: Links

    func webURL(for id: String) -> URL? { FactoryLinks.session(id, webBase: activeProfile.webBaseURL) }

    func openInFactory(_ id: String) {
        guard let url = webURL(for: id) else { return }
        NSWorkspace.shared.open(url)
    }

    func copyToPasteboard(_ text: String, label: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        showToast("Copied \(label)")
    }

    func export(_ format: ExportFormat) {
        guard let text = try? SnapshotExporter.export(snapshot, as: format) else { return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = SnapshotExporter.suggestedFilename(format)
        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK, let url = panel.url {
            do { try text.write(to: url, atomically: true, encoding: .utf8); showToast("Exported \(format.label)") }
            catch { showToast(error.localizedDescription, error: true) }
        }
    }

    /// The session the user most likely wants to deal with next.
    var nextNeedingSession: DroidSession? { snapshot.waitingQueue().first }
}
#endif
