#if os(macOS)
import AppKit

@main
@MainActor
enum DroidHUDMain {
    // Held strongly for the life of the app; NSApplication only keeps a weak delegate.
    static let delegate = AppDelegate()

    static func main() {
        let app = NSApplication.shared
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}
#endif
