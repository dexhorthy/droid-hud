#if os(macOS)
import AppKit
import CoreText

/// Registers the bundled Geist fonts for this process when they are not already available.
/// A bundled app gets them through `ATSApplicationFontsPath`; a bare `swift build` binary (local runs,
/// `--render-modes` in CI) has no bundle, so it loads them from the bundle or the source tree.
enum FontLoader {
    static func registerBundledFonts() {
        guard NSFont(name: "Geist-Regular", size: 12) == nil else { return }
        let candidates = [
            Bundle.main.resourceURL?.appendingPathComponent("Fonts"),
            URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .appendingPathComponent("Resources/Fonts"),
        ].compactMap { $0 }
        for dir in candidates {
            guard let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil) else { continue }
            let fonts = files.filter { $0.pathExtension == "ttf" || $0.pathExtension == "otf" }
            guard !fonts.isEmpty else { continue }
            fonts.forEach { CTFontManagerRegisterFontsForURL($0 as CFURL, .process, nil) }
            return
        }
    }
}
#endif
