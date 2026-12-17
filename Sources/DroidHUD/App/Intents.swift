#if os(macOS)
import AppIntents
import DroidHUDCore

// SwiftPM does not run Xcode's App Intents metadata extraction, so these show up in
// Shortcuts only when the app is built from an Xcode project. The types still compile
// and run through the app's own entry points.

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

struct DroidStatusIntent: AppIntent {
    static var title: LocalizedStringResource = "Get Droid Status"
    static var description = IntentDescription("Summarises how many droids are running and which ones need you.")

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        guard let store = AppDelegate.shared?.store else {
            return .result(value: "Droid HUD is not running.", dialog: "Droid HUD is not running.")
        }
        var lines = [store.stats.summaryLine]
        let waiting = store.snapshot.needsInput.prefix(5).map { "• \($0.title)" }
        if !waiting.isEmpty { lines.append("Waiting on you:"); lines.append(contentsOf: waiting) }
        let text = lines.joined(separator: "\n")
        return .result(value: text, dialog: IntentDialog(stringLiteral: text))
    }
}

struct RefreshDroidsIntent: AppIntent {
    static var title: LocalizedStringResource = "Refresh Droids"

    @MainActor
    func perform() async throws -> some IntentResult {
        AppDelegate.shared?.store.refresh()
        return .result()
    }
}

struct DroidHUDShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: DroidStatusIntent(), phrases: ["What are my droids doing in \(.applicationName)",
                                                           "Get droid status from \(.applicationName)"],
                    shortTitle: "Droid Status", systemImageName: "cpu")
        AppShortcut(intent: ToggleHUDIntent(), phrases: ["Toggle \(.applicationName)"],
                    shortTitle: "Toggle HUD", systemImageName: "rectangle.on.rectangle")
        AppShortcut(intent: OpenDashboardIntent(), phrases: ["Open the \(.applicationName) dashboard"],
                    shortTitle: "Dashboard", systemImageName: "chart.bar")
    }
}
#endif
