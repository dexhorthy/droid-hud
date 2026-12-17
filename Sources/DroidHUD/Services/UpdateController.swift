#if os(macOS)
import AppKit
import Combine
import DroidHUDCore
import SwiftUI

/// Checks GitHub releases for a newer Droid HUD, once a day by default. It only tells you; the
/// download opens in your browser, and Homebrew installs are pointed at `brew upgrade`.
@MainActor
final class UpdateController: ObservableObject {
    static let shared = UpdateController()

    @Published var schedule: UpdateSchedule { didSet { save() } }
    @Published private(set) var checking = false
    @Published private(set) var available: GitHubRelease?
    @Published private(set) var status: String?

    private weak var store: HUDStore?
    private var timer: Timer?
    private static let defaultsKey = "DroidHUD.updates.v1"

    private init() {
        if let data = UserDefaults.standard.data(forKey: Self.defaultsKey),
           let saved = try? JSONDecoder().decode(UpdateSchedule.self, from: data) {
            schedule = saved
        } else {
            schedule = UpdateSchedule()
        }
    }

    /// The running build's version. Local builds stamped by `git describe` count as their base release.
    var currentVersion: AppVersion {
        AppVersion.forBuild(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String)
    }

    var installedWithHomebrew: Bool {
        ["/opt/homebrew/Caskroom/droid-hud", "/usr/local/Caskroom/droid-hud"]
            .contains { FileManager.default.fileExists(atPath: $0) }
    }

    func start(store: HUDStore) {
        self.store = store
        // Let launch settle before touching the network.
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in self?.checkIfDue() }
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 60 * 60, repeats: true) { _ in
            Task { @MainActor in UpdateController.shared.checkIfDue() }
        }
    }

    func checkIfDue() {
        if schedule.isDue() { check(userInitiated: false) }
    }

    /// A check you asked for ignores the skipped version and always answers with an alert.
    func check(userInitiated: Bool) {
        guard !checking else { return }
        checking = true
        status = "Checking…"
        let checker = UpdateChecker(currentVersion: currentVersion.description,
                                    includePrereleases: schedule.includePrereleases)
        let skipped = userInitiated ? nil : schedule.skippedVersion
        Task { @MainActor in
            defer { checking = false }
            do {
                let result = try await checker.check(skipping: skipped)
                schedule.lastChecked = Date()
                schedule.lastFailure = nil
                handle(result, userInitiated: userInitiated)
            } catch {
                schedule.lastFailure = Date()
                status = "Last check failed: \(error)"
                if userInitiated { inform("Couldn't check for updates", "\(error)") }
            }
        }
    }

    private func handle(_ result: UpdateCheckResult, userInitiated: Bool) {
        switch result {
        case .available(let release, _):
            available = release
            status = "Droid HUD \(release.version?.description ?? release.tagName) is available."
            if userInitiated { presentAvailable() } else {
                store?.showToast("Droid HUD \(release.version?.description ?? release.tagName) is available. Menu bar → Update Available…")
            }
        case .upToDate(let latest, let current):
            available = nil
            status = "Up to date (\(current))."
            if userInitiated {
                let detail = latest.map { "The newest release is \($0)." } ?? "No stable release is newer."
                inform("You're up to date", "Droid HUD \(current) is the latest version. \(detail)")
            }
        case .skipped(let release):
            available = nil
            status = "Skipping \(release.tagName)."
        case .noReleases:
            available = nil
            status = "No releases published yet."
            if userInitiated { inform("No releases yet", "Droid HUD hasn't published a release on GitHub yet.") }
        }
    }

    func presentAvailable() {
        guard let release = available else { return }
        let alert = NSAlert()
        let version = release.version?.description ?? release.tagName
        alert.messageText = "Droid HUD \(version) is available"
        var info = "You have \(currentVersion)."
        if installedWithHomebrew { info += " You installed with Homebrew, so update with:\n\nbrew upgrade --cask droid-hud" }
        let notes = release.notesExcerpt(limit: 500)
        if !notes.isEmpty { info += "\n\n" + notes }
        alert.informativeText = info
        alert.addButton(withTitle: installedWithHomebrew ? "Copy Command" : "Download")
        alert.addButton(withTitle: "Release Notes")
        alert.addButton(withTitle: "Later")
        alert.addButton(withTitle: "Skip This Version")
        NSApp.activate(ignoringOtherApps: true)
        let response = alert.runModal()
        let skip = NSApplication.ModalResponse(rawValue: NSApplication.ModalResponse.alertThirdButtonReturn.rawValue + 1)
        if response == .alertFirstButtonReturn {
            if installedWithHomebrew {
                NSPasteboard.general.clearContents()
                NSPasteboard.general.setString("brew upgrade --cask droid-hud", forType: .string)
                store?.showToast("Copied: brew upgrade --cask droid-hud")
            } else {
                NSWorkspace.shared.open(release.preferredDownload?.downloadURL ?? release.htmlURL)
            }
        } else if response == .alertSecondButtonReturn {
            NSWorkspace.shared.open(release.htmlURL)
        } else if response == skip {
            schedule.skippedVersion = release.tagName
            available = nil
            status = "Skipping \(release.tagName)."
        }
    }

    private func inform(_ title: String, _ text: String) {
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = text
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    private func save() {
        if let data = try? JSONEncoder().encode(schedule) { UserDefaults.standard.set(data, forKey: Self.defaultsKey) }
    }

    /// The menu bar menu item: "Update Available…" once one is found, otherwise "Check for Updates…".
    func menuItem() -> NSMenuItem {
        if let release = available {
            return ActionMenuItem(title: "Update Available: \(release.version?.description ?? release.tagName)…") { [weak self] in
                self?.presentAvailable()
            }
        }
        return ActionMenuItem(title: "Check for Updates…") { [weak self] in self?.check(userInitiated: true) }
    }
}

/// Settings → General → Updates.
struct UpdateSettingsSection: View {
    @ObservedObject private var updates = UpdateController.shared

    var body: some View {
        HUDSection("Updates") {
            LabeledContent("Version", value: updates.currentVersion.description)
            Toggle("Check for updates automatically", isOn: $updates.schedule.automatic)
            Toggle("Include pre-releases", isOn: $updates.schedule.includePrereleases)
            HStack {
                Button("Check Now") { updates.check(userInitiated: true) }.disabled(updates.checking)
                if updates.checking { ProgressView().controlSize(.small) }
                if updates.available != nil {
                    Button("Show Update…") { updates.presentAvailable() }
                }
            }
            if let status = updates.status {
                Text(status).font(.caption).foregroundStyle(.secondary)
            } else if let last = updates.schedule.lastChecked {
                Text("Last checked \(HUDFormat.relative(last)).").font(.caption).foregroundStyle(.secondary)
            }
            if let skipped = updates.schedule.skippedVersion {
                HStack {
                    Text("Skipping \(skipped)").font(.caption).foregroundStyle(.secondary)
                    Button("Stop skipping") { updates.schedule.skippedVersion = nil }
                        .buttonStyle(.link).font(.caption)
                }
            }
            Text("Checks github.com/\(DroidHUDVersion.repository) releases. Nothing about your droids or your key is sent.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}
#endif
