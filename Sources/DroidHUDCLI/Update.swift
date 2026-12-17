import DroidHUDCore
import Foundation

/// `droidhud version` and `droidhud update`. Neither needs a Factory key.
func runVersionCommand(_ command: String, _ o: Options, _ st: Style) async -> Bool {
    switch command {
    case "version", "--version", "-v":
        print("droidhud \(DroidHUDVersion.current)")
        return true
    case "update":
        let pre = o.positional.contains("--pre") || o.positional.contains("pre")
        let checker = UpdateChecker(includePrereleases: pre)
        do {
            switch try await checker.check() {
            case .available(let release, let current):
                if o.json { printUpdateJSON(release: release, current: current, available: true); return true }
                print(st.bold(st.green("Droid HUD \(release.version?.description ?? release.tagName) is out")) + st.dim(" (you have \(current))"))
                let notes = release.notesExcerpt(limit: 800)
                if !notes.isEmpty { print("\n" + notes + "\n") }
                print("Release:  \(release.htmlURL.absoluteString)")
                if let asset = release.preferredDownload { print("Download: \(asset.downloadURL.absoluteString)") }
                print(st.dim("Homebrew: brew upgrade --cask droid-hud && brew upgrade droidhud"))
            case .upToDate(let latest, let current):
                if o.json { printUpdateJSON(release: nil, current: current, available: false, latest: latest); return true }
                print(st.green("✓ ") + "droidhud \(current) is up to date" + (latest.map { st.dim(" (latest release: \($0))") } ?? ""))
            case .skipped(let release):
                print("Droid HUD \(release.tagName) is available (skipped in the app).")
            case .noReleases:
                if o.json { print(#"{"available":false,"current":"\#(DroidHUDVersion.current)","latest":null}"#); return true }
                print("No releases have been published yet. You have \(DroidHUDVersion.current).")
            }
        } catch {
            FileHandle.standardError.write(Data("error: \(error)\n".utf8))
            exit(1)
        }
        return true
    default:
        return false
    }
}

private func printUpdateJSON(release: GitHubRelease?, current: AppVersion, available: Bool, latest: AppVersion? = nil) {
    var obj: [String: Any] = ["available": available, "current": current.description]
    obj["latest"] = (release?.version ?? latest)?.description ?? NSNull()
    if let release {
        obj["url"] = release.htmlURL.absoluteString
        if let asset = release.preferredDownload { obj["download"] = asset.downloadURL.absoluteString }
    }
    if let data = try? JSONSerialization.data(withJSONObject: obj, options: [.sortedKeys]),
       let s = String(data: data, encoding: .utf8) { print(s) }
}
