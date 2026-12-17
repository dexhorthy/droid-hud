import AppKit
import DroidHUDCore
import SwiftUI

/// Every registered mode drawn live at the compact preset, grouped by category. Clicking a tile selects that view.
struct ModeGalleryView: View {
    @EnvironmentObject var store: HUDStore
    /// Called after a tile is picked, e.g. to bring the HUD forward.
    var onPick: (ModeDescriptor) -> Void = { _ in }

    static let tileSize = HUDSizeClass.compact.presetSize

    var body: some View {
        let modes = ModeRegistry.modes
        let current = store.currentMode.id
        let theme = store.theme
        let p = DS.Palette(theme: theme)
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Space.xl) {
                header(count: modes.count, p)
                ForEach(ModeCategory.allCases, id: \.self) { category in
                    let inCategory = modes.enumerated().filter { $0.element.category == category }
                    if !inCategory.isEmpty {
                        VStack(alignment: .leading, spacing: DS.Space.s) {
                            Text("\(category.label) · \(inCategory.count)").dsLabel(p.text2, in: p)
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: Self.tileSize.width, maximum: Self.tileSize.width),
                                                         spacing: DS.Space.l, alignment: .top)],
                                      alignment: .leading, spacing: DS.Space.l) {
                                ForEach(inCategory, id: \.element.id) { pair in
                                    ModeGalleryTile(mode: pair.element, number: pair.offset + 1,
                                                    isCurrent: pair.element.id == current, palette: p) {
                                        store.selectMode(pair.element.id)
                                        onPick(pair.element)
                                    }
                                }
                            }
                        }
                    }
                }
            }
            .padding(DS.Space.xl)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .background(p.bg.ignoresSafeArea())
        .hudTheme(theme)
        .environment(\.modePalette, p)
        .preferredColorScheme(p.colorScheme)
    }

    private func header(count: Int, _ p: DS.Palette) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: DS.Space.m) {
            Text("View gallery").font(p.sans(16, weight: .medium)).foregroundStyle(p.text)
            Text("\(count) views · live at compact size · click to switch").dsLabel(p.text2, in: p)
            Spacer(minLength: 0)
            Text("Current: \(store.currentMode.name)").dsLabel(p.text2, in: p)
        }
    }
}

/// One live mode preview with its name, shortcut and blurb.
struct ModeGalleryTile: View {
    let mode: ModeDescriptor
    let number: Int
    let isCurrent: Bool
    var palette: DS.Palette = .dark
    let pick: () -> Void
    @State private var hovering = false

    var body: some View {
        let size = ModeGalleryView.tileSize
        let p = palette
        Button(action: pick) {
            VStack(alignment: .leading, spacing: DS.Space.s) {
                ModeHost(mode: mode, windowClass: .compact)
                    .frame(width: size.width, height: size.height)
                    .background(p.bg)
                    .clipShape(RoundedRectangle(cornerRadius: DS.Radius.lg))
                    // The preview is for looking; a click anywhere on the tile picks the view.
                    .allowsHitTesting(false)
                    .overlay(RoundedRectangle(cornerRadius: DS.Radius.lg)
                        .strokeBorder(isCurrent ? p.text : (hovering ? p.lineStrong : p.line),
                                      lineWidth: isCurrent ? DS.Stroke.emphasis : DS.Stroke.line))
                HStack(spacing: DS.Space.xs) {
                    Image(systemName: mode.symbol).font(.system(size: 11, weight: .light)).foregroundStyle(p.text2)
                    Text(mode.name).font(p.sans(13, weight: .medium)).foregroundStyle(p.text).lineLimit(1)
                    Spacer(minLength: DS.Space.xs)
                    if isCurrent { Text("Current").dsLabel(p.text, size: 9, in: p) }
                    if number <= 9 { Text("⌘\(number)").font(p.mono(9)).foregroundStyle(p.faint) }
                }
                Text(mode.blurb).font(p.sans(11)).foregroundStyle(p.text2)
                    .lineLimit(2, reservesSpace: true).truncationMode(.tail)
            }
            .frame(width: size.width, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(DS.Motion.fast, value: hovering)
        .help("\(mode.name): \(mode.blurb)")
        .accessibilityLabel("\(mode.name) view\(isCurrent ? ", current" : "")")
        .accessibilityHint("Switches the HUD to this view")
    }
}
