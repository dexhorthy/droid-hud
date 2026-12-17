#if !os(macOS)
// The Droid HUD app needs AppKit and SwiftUI. On other platforms this target builds a stub so
// `swift build` and `swift test` still work for the core library and CLI.
@main
enum DroidHUDUnsupported {
    static func main() {
        print("Droid HUD is a macOS app. Try the `droidhud` CLI instead.")
    }
}
#endif
