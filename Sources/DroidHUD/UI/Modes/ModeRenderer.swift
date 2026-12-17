import AppKit
import DroidHUDCore
import SwiftUI

/// Renders every registered mode with the demo context at each size it supports, for CI screenshots.
/// Run as `DroidHUD --render-modes <dir> [--only <slug>] [--count <n>] [--theme <id>] [--demo-profile <id>]`;
/// `--count` renders n demo droids and names files `<slug>-<size>-n<n>.png`; `--theme` renders with that theme's
/// palette and adds `-<theme>` to the names; `--demo-profile real` (or `real-waiting`) renders the real-fleet
/// droids instead (the first n with `--count`) and adds `-real` (or `-real-waiting`).
@MainActor
enum ModeRenderer {
    /// Writes `<dir>/<slug>-<size>.png` files and returns how many renders failed. Failures are logged, never thrown.
    static func renderAll(to dir: URL, only slug: String? = nil, count: Int? = nil, theme: HUDTheme? = nil,
                          profile: DemoProfile = .story) -> Int {
        do {
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        } catch {
            print("render: cannot create \(dir.path): \(error)")
            return 1
        }
        var failures = 0
        for mode in ModeRegistry.modes where slug == nil || mode.id == slug {
            for size in HUDSizeClass.allCases where mode.sizes.contains(size) {
                let name = "\(mode.id)-\(size.rawValue)" + (count.map { "-n\($0)" } ?? "")
                    + (theme.map { "-\($0.id)" } ?? "") + (profile.isReal ? "-\(profile.rawValue)" : "") + ".png"
                if let png = render(mode, size, count: count, theme: theme, profile: profile) {
                    do {
                        try png.write(to: dir.appendingPathComponent(name))
                        print("render: wrote \(name)")
                    } catch {
                        print("render: FAILED \(name): \(error)")
                        failures += 1
                    }
                } else {
                    print("render: FAILED \(name): no image")
                    failures += 1
                }
            }
        }
        return failures
    }

    static func render(_ mode: ModeDescriptor, _ size: HUDSizeClass, count: Int? = nil, theme: HUDTheme? = nil,
                       profile: DemoProfile = .story) -> Data? {
        let palette = theme.map(DS.Palette.init(theme:)) ?? .dark
        let ctx = ModeContext.demo(size, droids: droids(count: count, profile: profile), palette: palette)
        let view = mode.make(ctx)
            .frame(width: ctx.size.width, height: ctx.size.height)
            .background(palette.bg)
            .environment(\.modePalette, palette)
            .environment(\.hudTheme, theme ?? .defaultTheme)
            .environment(\.colorScheme, palette.colorScheme)
        // A hosting view in an off-screen window draws AppKit-backed pieces (scroll views, menus)
        // that ImageRenderer leaves blank; ImageRenderer is the fallback.
        if let png = renderHosted(view, size: ctx.size, dark: palette.isDark) { return png }
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let cg = renderer.cgImage else { return nil }
        return NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])
    }

    static func droids(count: Int?, profile: DemoProfile) -> [ModeDroid] {
        guard profile.isReal else { return count.map { ModeDroid.demo(count: $0) } ?? ModeDroid.demo }
        let fleet = ModeDroid.realFleet(waiting: profile == .realWaiting)
        return count.map { Array(fleet.prefix(max(0, $0))) } ?? fleet
    }

    private static func renderHosted<V: View>(_ view: V, size: CGSize, dark: Bool) -> Data? {
        let rect = NSRect(origin: .zero, size: size)
        let host = NSHostingView(rootView: view)
        host.frame = rect
        let window = NSWindow(contentRect: NSRect(x: -10_000, y: -10_000, width: size.width, height: size.height),
                              styleMask: [.borderless], backing: .buffered, defer: false)
        window.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)
        window.contentView = host
        window.orderFrontRegardless()
        defer { window.orderOut(nil) }
        host.layoutSubtreeIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.1))
        host.layoutSubtreeIfNeeded()
        guard let rep = host.bitmapImageRepForCachingDisplay(in: rect) else { return nil }
        host.cacheDisplay(in: rect, to: rep)
        return rep.representation(using: .png, properties: [:])
    }
}
