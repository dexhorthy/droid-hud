#if os(macOS)
import AppKit
import DroidHUDCore
import SwiftUI

/// Settings → Integrations: widgets, Spotlight, Focus filters, Shortcuts and links.
struct IntegrationsSettings: View {
    @EnvironmentObject var store: HUDStore
    @State private var spotlight = IntegrationPrefs.spotlightEnabled
    @State private var widgets = IntegrationPrefs.widgetsEnabled
    @State private var focus = FocusBridge.current

    private var integrations: SystemIntegrations? { AppDelegate.shared?.integrations }

    var body: some View {
        Form {
            HUDSection("Widgets") {
                Toggle("Share droid status with widgets", isOn: $widgets)
                    .onChange(of: widgets) { _, on in integrations?.setWidgets(on) }
                if let bridge = integrations?.widgets {
                    if !bridge.isAvailable && !WidgetBridge.hasAppGroupEntitlement {
                        note("Widgets are off in this build: it isn't signed with a team ID, so it can't share data with them. Build with TEAM_ID set (see docs/RELEASING.md) to use widgets.")
                    } else if !bridge.isAvailable {
                        note("The App Group container isn't available, so widgets can't read the HUD's data. Build the app with scripts/bundle-app.sh.")
                    } else if let error = bridge.lastError {
                        note("Last write failed: \(error)", color: .red)
                    }
                }
                note("Add widgets from the desktop (right-click → Edit Widgets) or Notification Center. They show what needs you, what's running, an activity sparkline and today's credits.")
            }
            HUDSection("Spotlight") {
                Toggle("Show droids and workstreams in Spotlight", isOn: $spotlight)
                    .onChange(of: spotlight) { _, on in integrations?.setSpotlight(on) }
                note("Titles, repositories and states are indexed on this Mac only. Turning this off removes them.")
            }
            HUDSection("Focus") {
                LabeledContent("Active filter", value: focus.isActive ? focusSummary : "None")
                Button("Open Focus Settings…") {
                    if let url = URL(string: "x-apple.systempreferences:com.apple.Focus-Settings.extension") { NSWorkspace.shared.open(url) }
                }
                note("In System Settings → Focus, pick a Focus, then Add Filter → Droid HUD to choose which droids may interrupt you and whether the HUD hides.")
            }
            HUDSection("Shortcuts and links") {
                note("Shortcuts actions: Get Droid Status, Find Droids, Open Droid, Reply to Droid, Allow Droid Once, Show Next Droid, Snooze, Toggle HUD, Refresh. Replies and approvals always ask before sending.")
                ForEach(examples, id: \.0) { label, link in
                    HStack {
                        Text(label)
                        Spacer()
                        Text(link.url.absoluteString).font(.system(.caption, design: .monospaced)).foregroundStyle(.secondary)
                        Button { store.copyToPasteboard(link.url.absoluteString, label: "link") } label: { Image(systemName: "doc.on.doc") }
                            .buttonStyle(.borderless)
                    }
                }
            }
        }
        .hudForm()
        .onReceive(NotificationCenter.default.publisher(for: .focusFilterChanged)) { _ in focus = FocusBridge.current }
    }

    private var examples: [(String, DeepLink)] {
        [("Next droid that needs you", .next), ("Droids that need you", .needs), ("Toggle the HUD", .toggle),
         ("Running droids", .filter("is:running"))]
    }

    private var focusSummary: String {
        var parts = [focus.alerts.label]
        if focus.hideHUD { parts.append("HUD hidden") }
        if !focus.repos.isEmpty { parts.append(focus.repos.joined(separator: ", ")) }
        return parts.joined(separator: " · ")
    }

    private func note(_ text: String, color: Color = .secondary) -> some View {
        Text(text).font(.caption).foregroundStyle(color).fixedSize(horizontal: false, vertical: true)
    }
}
#endif
