#if os(macOS)
import AppIntents
import AppKit
import DroidHUDCore

// SwiftPM does not run Xcode's App Intents metadata extraction, so Shortcuts and Spotlight only
// list these when the app is built from the Xcode project (`scripts/make-xcodeproj.sh`). The
// types compile either way and run through the app's own entry points.

// MARK: Shared access

/// Where intents get their data: the running app's store, or the widget summary on disk when
/// the app has only just been launched to run the intent.
@MainActor
enum IntentContext {
    static var store: HUDStore? { AppDelegate.shared?.store }

    static var sessions: [DroidSession] { store?.snapshot.sessions ?? [] }

    static var hasLiveData: Bool { !(store?.snapshot.sessions.isEmpty ?? true) }

    static func entities(_ sessions: [DroidSession]) -> [DroidEntity] {
        let webBase = store?.activeProfile.webBaseURL ?? FactoryLinks.defaultWebBase
        return sessions.map { DroidEntity($0, webBase: webBase) }
    }

    static func widgetEntities() -> [DroidEntity] {
        (WidgetBridge.sharedStore?.read()?.droids ?? []).map(DroidEntity.init)
    }

    static func requireStore() throws -> HUDStore {
        guard let store else { throw DroidIntentError.notRunning }
        return store
    }
}

enum DroidIntentError: Error, CustomLocalizedStringResourceConvertible {
    case notRunning
    case notFound
    case emptyReply
    case replyTooLong(Int)
    case nothingToAllow
    case refused

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .notRunning: return "Droid HUD isn't running."
        case .notFound: return "That droid isn't in Droid HUD any more."
        case .emptyReply: return "The message is empty."
        case .replyTooLong(let n): return "The message is \(n) characters; the limit is \(ReplyDraft.maxLength)."
        case .nothingToAllow: return "That droid isn't waiting on a permission prompt."
        case .refused: return "Factory didn't accept that. Droid HUD opened the droid in Factory instead."
        }
    }
}

// MARK: Droid entity

struct DroidEntity: AppEntity, Identifiable {
    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Droid"
    static var defaultQuery = DroidEntityQuery()

    var id: String

    @Property(title: "Title")
    var title: String

    @Property(title: "State")
    var stateLabel: String

    @Property(title: "Needs You")
    var needsYou: Bool

    @Property(title: "Repository")
    var repo: String?

    @Property(title: "Branch")
    var branch: String?

    @Property(title: "Waiting Since")
    var waitingSince: Date?

    @Property(title: "Started")
    var startedAt: Date

    @Property(title: "Pull Requests")
    var pullRequests: [URL]

    @Property(title: "Factory Link")
    var factoryURL: URL?

    var symbolName: String

    init(_ s: DroidSession, webBase: String) {
        id = s.id
        symbolName = s.state.symbolName
        title = s.title.isEmpty ? "Untitled droid" : s.title
        stateLabel = s.needsInput ? (s.attention?.kind?.label ?? s.state.label) : s.state.label
        needsYou = s.needsInput
        repo = s.repo
        branch = s.branch
        waitingSince = s.waitingSince
        startedAt = s.createdAt
        pullRequests = s.pullRequests.compactMap(URL.init(string:))
        factoryURL = FactoryLinks.session(s.id, webBase: webBase)
    }

    init(_ d: WidgetDroid) {
        id = d.id
        symbolName = d.state.symbolName
        title = d.title
        stateLabel = d.attentionLabel ?? d.state.label
        needsYou = d.state == .needsInput
        repo = d.repo
        branch = d.branch
        waitingSince = d.waitingSince
        startedAt = d.startedAt
        pullRequests = []
        factoryURL = FactoryLinks.session(d.id)
    }

    var displayRepresentation: DisplayRepresentation {
        let sub = [stateLabel, repo].compactMap { $0 }.joined(separator: " · ")
        return DisplayRepresentation(title: "\(title)", subtitle: "\(sub)", image: DisplayRepresentation.Image(systemName: symbolName))
    }
}

struct DroidEntityQuery: EntityStringQuery {
    func entities(for identifiers: [DroidEntity.ID]) async throws -> [DroidEntity] {
        await MainActor.run {
            let live = IntentContext.entities(IntentContext.sessions.filter { identifiers.contains($0.id) })
            if !live.isEmpty { return live }
            return IntentContext.widgetEntities().filter { identifiers.contains($0.id) }
        }
    }

    func entities(matching string: String) async throws -> [DroidEntity] {
        await MainActor.run {
            if IntentContext.hasLiveData {
                return IntentContext.entities(DroidLookup.match(string, in: IntentContext.sessions))
            }
            let q = string.lowercased()
            return IntentContext.widgetEntities().filter { $0.title.lowercased().contains(q) || $0.id.hasPrefix(string) }
        }
    }

    func suggestedEntities() async throws -> [DroidEntity] {
        await MainActor.run {
            IntentContext.hasLiveData ? IntentContext.entities(DroidLookup.suggested(IntentContext.sessions))
                                      : IntentContext.widgetEntities()
        }
    }
}

enum DroidStateFilterOption: String, AppEnum {
    case any, needsYou, running, active, idle

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Droid State"
    static var caseDisplayRepresentations: [DroidStateFilterOption: DisplayRepresentation] = [
        .any: "Any state",
        .needsYou: "Needs me",
        .running: "Running",
        .active: "Running, queued or waiting",
        .idle: "Idle",
    ]

    var filter: DroidLookup.StateFilter { DroidLookup.StateFilter(rawValue: rawValue) ?? .any }
}

// MARK: Read intents

struct DroidStatusIntent: AppIntent {
    static var title: LocalizedStringResource = "Get Droid Status"
    static var description = IntentDescription("Says how many droids are running and which ones need you.")

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let status: FleetStatus
        if let store = IntentContext.store, IntentContext.hasLiveData {
            status = FleetStatus(snapshot: store.snapshot)
        } else if let cached = WidgetBridge.sharedStore?.read() {
            status = FleetStatus(widget: cached)
        } else {
            throw DroidIntentError.notRunning
        }
        let text = status.spoken
        return .result(value: text, dialog: "\(text)")
    }
}

struct FindDroidsIntent: AppIntent {
    static var title: LocalizedStringResource = "Find Droids"
    static var description = IntentDescription("Lists your droids, optionally only those in one state or matching some text.")

    @Parameter(title: "State", default: .any)
    var state: DroidStateFilterOption

    @Parameter(title: "Matching")
    var text: String?

    @Parameter(title: "Limit", default: 20, inclusiveRange: (1, 100))
    var limit: Int

    static var parameterSummary: some ParameterSummary {
        Summary("Find droids that are \(\.$state)") {
            \.$text
            \.$limit
        }
    }

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<[DroidEntity]> {
        var sessions = IntentContext.sessions.filter { state.filter.includes($0) }
        if let text, !text.trimmingCharacters(in: .whitespaces).isEmpty {
            sessions = DroidLookup.match(text, in: sessions, limit: limit)
        } else {
            sessions = DroidLookup.suggested(sessions, limit: limit)
        }
        return .result(value: IntentContext.entities(sessions))
    }
}

// MARK: Navigation intents

struct OpenDroidIntent: AppIntent {
    static var title: LocalizedStringResource = "Open Droid in HUD"
    static var description = IntentDescription("Shows the HUD with this droid selected.")
    static var openAppWhenRun = true

    @Parameter(title: "Droid")
    var droid: DroidEntity

    static var parameterSummary: some ParameterSummary { Summary("Open \(\.$droid) in the HUD") }

    @MainActor
    func perform() async throws -> some IntentResult {
        AppDelegate.shared?.focusSession(droid.id)
        return .result()
    }
}

struct OpenDroidInFactoryIntent: AppIntent {
    static var title: LocalizedStringResource = "Open Droid in Factory"
    static var description = IntentDescription("Opens the droid's session in Factory.")

    @Parameter(title: "Droid")
    var droid: DroidEntity

    static var parameterSummary: some ParameterSummary { Summary("Open \(\.$droid) in Factory") }

    @MainActor
    func perform() async throws -> some IntentResult {
        guard let url = droid.factoryURL ?? FactoryLinks.session(droid.id) else { throw DroidIntentError.notFound }
        NSWorkspace.shared.open(url)
        return .result()
    }
}

struct NextDroidIntent: AppIntent {
    static var title: LocalizedStringResource = "Show Next Droid That Needs Me"
    static var description = IntentDescription("Selects the droid that has waited on you longest.")
    static var openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        AppDelegate.shared?.jumpToNextNeedingSession()
        return .result()
    }
}

struct ToggleHUDIntent: AppIntent {
    static var title: LocalizedStringResource = "Toggle Droid HUD"
    static var description = IntentDescription("Shows or hides the floating droid HUD.")

    @MainActor
    func perform() async throws -> some IntentResult {
        AppDelegate.shared?.toggleHUD()
        return .result()
    }
}

struct OpenDashboardIntent: AppIntent {
    static var title: LocalizedStringResource = "Open Droid Dashboard"
    static var openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        AppDelegate.shared?.showDashboard()
        return .result()
    }
}

struct RefreshDroidsIntent: AppIntent {
    static var title: LocalizedStringResource = "Refresh Droids"

    @MainActor
    func perform() async throws -> some IntentResult {
        try IntentContext.requireStore().refresh()
        return .result()
    }
}

enum SnoozeLengthOption: String, AppEnum {
    case thirtyMinutes, oneHour, fourHours, tomorrowMorning, resume

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Snooze Length"
    static var caseDisplayRepresentations: [SnoozeLengthOption: DisplayRepresentation] = [
        .thirtyMinutes: "30 minutes",
        .oneHour: "1 hour",
        .fourHours: "4 hours",
        .tomorrowMorning: "Until tomorrow, 9:00",
        .resume: "Turn notifications back on",
    ]

    var option: SnoozeOption? { SnoozeOption(rawValue: rawValue) }
}

struct SnoozeDroidAlertsIntent: AppIntent {
    static var title: LocalizedStringResource = "Snooze Droid Notifications"
    static var description = IntentDescription("Silences Droid HUD notifications for a while, or turns them back on.")

    @Parameter(title: "For", default: .oneHour)
    var length: SnoozeLengthOption

    static var parameterSummary: some ParameterSummary { Summary("Snooze droid notifications for \(\.$length)") }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let store = try IntentContext.requireStore()
        store.snooze(length.option)
        if let until = store.settings.notifications.snoozedUntil {
            return .result(dialog: "Droid notifications are off until \(HUDFormat.timeOfDay(until)).")
        }
        return .result(dialog: "Droid notifications are back on.")
    }
}

// MARK: Write intents
// Both use documented endpoints (POST /sessions/{id}/messages and /elicitations/{requestId})
// through the store, so refusals explain themselves and open the session in Factory.

struct ReplyToDroidIntent: AppIntent {
    static var title: LocalizedStringResource = "Reply to Droid"
    static var description = IntentDescription("Sends a message to a droid after you confirm it. Factory enables this for selected organizations only; when it's refused, the droid opens in Factory.")

    @Parameter(title: "Droid")
    var droid: DroidEntity

    @Parameter(title: "Message", inputOptions: String.IntentInputOptions(multiline: true))
    var message: String

    static var parameterSummary: some ParameterSummary { Summary("Reply \(\.$message) to \(\.$droid)") }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let text: String
        switch ReplyDraft.validate(message) {
        case .success(let t): text = t
        case .failure(.empty): throw DroidIntentError.emptyReply
        case .failure(.tooLong(let n)): throw DroidIntentError.replyTooLong(n)
        }
        let store = try IntentContext.requireStore()
        try await requestConfirmation(result: .result(dialog: "Send this to “\(droid.title)”?\n\n\(HUDFormat.truncate(text, 400))"),
                                      confirmationActionName: .send)
        guard await store.reply(to: droid.id, text: text) else { throw DroidIntentError.refused }
        return .result(dialog: "Sent to \(droid.title).")
    }
}

struct AllowDroidOnceIntent: AppIntent {
    static var title: LocalizedStringResource = "Allow Droid Once"
    static var description = IntentDescription("Answers a droid's pending permission prompt with its “allow once” option, after you confirm.")

    @Parameter(title: "Droid")
    var droid: DroidEntity

    static var parameterSummary: some ParameterSummary { Summary("Allow \(\.$droid) once") }

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let store = try IntentContext.requireStore()
        guard let session = store.snapshot.session(droid.id) else { throw DroidIntentError.notFound }
        guard case .permission(let request)? = session.elicitations.first, let once = request.allowOnceOption else {
            throw DroidIntentError.nothingToAllow
        }
        let what = request.toolUses.first.map { HUDFormat.truncate($0.summary, 200) } ?? "its next step"
        try await requestConfirmation(result: .result(dialog: "Allow “\(session.title)” to run \(what) once?"),
                                      confirmationActionName: .go)
        guard await store.approve(droid.id, request: request, option: once) else { throw DroidIntentError.refused }
        return .result(dialog: "Allowed once.")
    }
}

// MARK: Shortcuts

struct DroidHUDShortcuts: AppShortcutsProvider {
    static var shortcutTileColor: ShortcutTileColor = .orange

    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: DroidStatusIntent(), phrases: ["What are my droids doing in \(.applicationName)",
                                                           "Get droid status from \(.applicationName)",
                                                           "Check my droids in \(.applicationName)"],
                    shortTitle: "Droid Status", systemImageName: "cpu")
        AppShortcut(intent: NextDroidIntent(), phrases: ["Which droid needs me in \(.applicationName)",
                                                         "Show the next droid in \(.applicationName)"],
                    shortTitle: "Next Droid", systemImageName: "exclamationmark.bubble")
        AppShortcut(intent: FindDroidsIntent(), phrases: ["Find droids in \(.applicationName)",
                                                          "List my droids in \(.applicationName)"],
                    shortTitle: "Find Droids", systemImageName: "magnifyingglass")
        AppShortcut(intent: OpenDroidIntent(), phrases: ["Open a droid in \(.applicationName)",
                                                         "Open \(\.$droid) in \(.applicationName)"],
                    shortTitle: "Open Droid", systemImageName: "rectangle.portrait.and.arrow.right")
        AppShortcut(intent: ReplyToDroidIntent(), phrases: ["Reply to a droid in \(.applicationName)",
                                                            "Reply to \(\.$droid) in \(.applicationName)"],
                    shortTitle: "Reply", systemImageName: "arrowshape.turn.up.left")
        AppShortcut(intent: ToggleHUDIntent(), phrases: ["Toggle \(.applicationName)"],
                    shortTitle: "Toggle HUD", systemImageName: "rectangle.on.rectangle")
        AppShortcut(intent: SnoozeDroidAlertsIntent(), phrases: ["Snooze \(.applicationName)",
                                                                 "Snooze droid notifications in \(.applicationName)"],
                    shortTitle: "Snooze", systemImageName: "moon.zzz")
        AppShortcut(intent: OpenDashboardIntent(), phrases: ["Open the \(.applicationName) dashboard"],
                    shortTitle: "Dashboard", systemImageName: "chart.bar")
    }
}
#endif
