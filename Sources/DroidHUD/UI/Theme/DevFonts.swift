#if os(macOS)
import AppKit
import CoreText

/// Registers the bundled Geist fonts when the app runs straight from `swift build` output.
/// A bundled app gets them from `ATSApplicationFontsPath` in its Info.plist; an unbundled debug
/// binary has no Info.plist, so without this every view falls back to SF Pro.
enum DevFonts {
    static func registerIfNeeded(sourceFile: String = #filePath) {
        guard NSFont(name: "Geist-Regular", size: 12) == nil else { return }
        let fonts = URL(fileURLWithPath: sourceFile)
            .deletingLastPathComponent()   // Theme
            .deletingLastPathComponent()   // UI
            .deletingLastPathComponent()   // DroidHUD
            .appendingPathComponent("Resources/Fonts")
        guard let files = try? FileManager.default.contentsOfDirectory(at: fonts, includingPropertiesForKeys: nil) else { return }
        for url in files where url.pathExtension == "ttf" {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
    }
}
#endif
