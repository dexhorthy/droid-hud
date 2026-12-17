#if os(macOS)
import AppKit
import DroidHUDCore

@main
@MainActor
enum DroidHUDMain {
    // Held strongly for the life of the app; NSApplication only keeps a weak delegate.
    static let delegate = AppDelegate()

    static func main() {
        let args = CommandLine.arguments
        FontLoader.registerBundledFonts()
        if args.contains("--list-modes") {
            ModeRegistry.modes.forEach { print($0.id) }
            exit(0)
        }
        if let i = args.firstIndex(of: "--render-modes") {
            let dir = i + 1 < args.count ? args[i + 1] : "renders"
            let only = args.firstIndex(of: "--only").flatMap { $0 + 1 < args.count ? args[$0 + 1] : nil }
            let count = args.firstIndex(of: "--count").flatMap { $0 + 1 < args.count ? Int(args[$0 + 1]) : nil }
            let theme = HUDTheme.launchOverride(arguments: args, environment: ProcessInfo.processInfo.environment)
            NSApplication.shared.setActivationPolicy(.accessory)
            let failures = ModeRenderer.renderAll(to: URL(fileURLWithPath: dir), only: only, count: count, theme: theme,
                                                  profile: DemoProfile.fromArguments(args) ?? .story)
            exit(failures == 0 ? 0 : 1)
        }
        let app = NSApplication.shared
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }
}
#endif
