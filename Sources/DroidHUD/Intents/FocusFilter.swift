#if os(macOS)
import AppIntents
import DroidHUDCore
import Foundation

enum FocusAlertsOption: String, AppEnum {
    case all, needsYou, pinned, none

    static var typeDisplayRepresentation: TypeDisplayRepresentation = "Droid Alerts"
    static var caseDisplayRepresentations: [FocusAlertsOption: DisplayRepresentation] = [
        .all: "All alerts",
        .needsYou: "Only droids that need me",
        .pinned: "Only pinned droids",
        .none: "No alerts",
    ]

    var alerts: FocusFilterState.Alerts { FocusFilterState.Alerts(rawValue: rawValue) ?? .all }
}

/// A Focus filter (System Settings → Focus → a Focus → Focus Filters → Droid HUD). macOS calls
/// `perform()` when the Focus turns on, and again with the default values when it turns off.
struct DroidHUDFocusFilter: SetFocusFilterIntent {
    static var title: LocalizedStringResource = "Set Droid Alerts"
    static var description = IntentDescription("Choose which droids may interrupt you, and whether the HUD stays on screen, during this Focus.")

    @Parameter(title: "Alerts", default: .all)
    var alerts: FocusAlertsOption

    @Parameter(title: "Hide the floating HUD", default: false)
    var hideHUD: Bool

    @Parameter(title: "Only these repositories")
    var repos: [String]?

    var displayRepresentation: DisplayRepresentation {
        var parts = [FocusAlertsOption.caseDisplayRepresentations[alerts].map { String(localized: $0.title) } ?? alerts.rawValue]
        if hideHUD { parts.append("HUD hidden") }
        if let repos, !repos.isEmpty { parts.append(repos.joined(separator: ", ")) }
        return DisplayRepresentation(title: "Droid HUD", subtitle: "\(parts.joined(separator: " · "))")
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        let cleaned = (repos ?? []).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        FocusBridge.apply(FocusFilterState(alerts: alerts.alerts, hideHUD: hideHUD, repos: cleaned))
        return .result()
    }
}

/// Keeps the active Focus filter and applies it to the HUD and notifications.
@MainActor
enum FocusBridge {
    static var current: FocusFilterState {
        guard let data = UserDefaults.standard.data(forKey: FocusFilterState.defaultsKey),
              let state = try? JSONDecoder().decode(FocusFilterState.self, from: data) else { return .off }
        return state
    }

    static func apply(_ new: FocusFilterState) {
        let store = AppDelegate.shared?.store
        let result = current.transition(to: new, hudVisible: store?.settings.hudVisible ?? true)
        if let data = try? JSONEncoder().encode(result.state) {
            UserDefaults.standard.set(data, forKey: FocusFilterState.defaultsKey)
        }
        if let visible = result.hudVisible { store?.settings.hudVisible = visible }
        NotificationCenter.default.post(name: .focusFilterChanged, object: nil)
    }

    /// Whether the active Focus lets this notification through.
    static func allows(_ event: HUDEvent, store: HUDStore) -> Bool {
        let focus = current
        guard focus.isActive else { return true }
        let repo = event.sessionId.flatMap { store.snapshot.session($0)?.repo }
        return focus.allows(event, repo: repo, pinned: store.settings.pinned)
    }
}

extension Notification.Name {
    static let focusFilterChanged = Notification.Name("DroidHUD.focusFilterChanged")
}
#endif
