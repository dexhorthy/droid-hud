#if os(macOS) && compiler(>=6.2)
import AppIntents
import DroidHUDCore
import SwiftUI
import WidgetKit

// Control Center and menu bar controls arrived on the Mac in macOS 26. Built only with the
// macOS 26 SDK (Swift 6.2); older Xcodes compile the widgets without them.

@available(macOS 26.0, *)
struct NeedsYouCountProvider: ControlValueProvider {
    var previewValue: Int { 2 }

    func currentValue() async throws -> Int {
        SharedData.load()?.counts.needsYou ?? 0
    }
}

@available(macOS 26.0, *)
struct NextDroidControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.dexhorthy.droidhud.control.next", provider: NeedsYouCountProvider()) { count in
            ControlWidgetButton(action: OpenDroidHUDLinkIntent.next) {
                Label(count == 0 ? "All quiet" : "\(count) need\(count == 1 ? "s" : "") you",
                      systemImage: count == 0 ? "checkmark.circle" : "exclamationmark.bubble.fill")
            }
        }
        .displayName("Next Droid")
        .description("Shows how many droids need you; opens the one that has waited longest.")
    }
}

@available(macOS 26.0, *)
struct ToggleHUDControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "com.dexhorthy.droidhud.control.toggle") {
            ControlWidgetButton(action: OpenDroidHUDLinkIntent.toggle) {
                Label("Droid HUD", systemImage: "rectangle.on.rectangle")
            }
        }
        .displayName("Toggle Droid HUD")
        .description("Shows or hides the floating HUD.")
    }
}

/// Opens a droidhud:// link in the app. Controls run in the widget extension, which can't reach
/// the app's state directly, so they go through the same hardened URL scheme as everything else.
@available(macOS 26.0, *)
struct OpenDroidHUDLinkIntent: AppIntent {
    static var title: LocalizedStringResource = "Open Droid HUD Link"
    static var isDiscoverable = false

    @Parameter(title: "Route")
    var route: String

    init() { route = "show" }
    init(route: String) { self.route = route }

    static var next: OpenDroidHUDLinkIntent { OpenDroidHUDLinkIntent(route: "next") }
    static var toggle: OpenDroidHUDLinkIntent { OpenDroidHUDLinkIntent(route: "toggle") }

    func perform() async throws -> some IntentResult & OpensIntent {
        let link: DeepLink = route == "next" ? .next : route == "toggle" ? .toggle : .show
        return .result(opensIntent: OpenURLIntent(link.url))
    }
}
#endif
