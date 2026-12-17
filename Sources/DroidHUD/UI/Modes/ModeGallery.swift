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
        ScrollView {
            VStack(alignment: .leading, spacing: DS.Space.xl) {
                header(count: modes.count)
                ForEach(ModeCategory.allCases, id: \.self) { category in
                    let inCategory = modes.enumerated().filter { $0.element.category == category }
                    if !inCategory.isEmpty {
                        VStack(alignment: .leading, spacing: DS.Space.s) {
                            Text("\(category.label) · \(inCategory.count)").dsLabel(DS.textDim)
                            LazyVGrid(columns: [GridItem(.adaptive(minimum: Self.tileSize.width, maximum: Self.tileSize.width),
                                                         spacing: DS.Space.l, alignment: .top)],
                                      alignment: .leading, spacing: DS.Space.l) {
                                ForEach(inCategory, id: \.element.id) { pair in
                                    ModeGalleryTile(mode: pair.element, number: pair.offset + 1,
                                                    isCurrent: pair.element.id == current) {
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
        .background(DS.bg)
        .preferredColorScheme(.dark)
    }

    private func header(count: Int) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: DS.Space.m) {
            Text("View gallery").font(DS.Typeface.title).foregroundStyle(DS.text)
            Text("\(count) views · live at compact size · click to switch").dsLabel(DS.textDim)
            Spacer(minLength: 0)
            Text("Current: \(store.currentMode.name)").dsLabel(DS.textDim)
        }
    }
}

/// One live mode preview with its name, shortcut and blurb.
struct ModeGalleryTile: View {
    let mode: ModeDescriptor
    let number: Int
    let isCurrent: Bool
    let pick: () -> Void
    @State private var hovering = false

    var body: some View {
        let size = ModeGalleryView.tileSize
        Button(action: pick) {
            VStack(alignment: .leading, spacing: DS.Space.s) {
                ModeHost(mode: mode, windowClass: .compact)
                    .frame(width: size.width, height: size.height)
                    .background(DS.bg)
                    .clipShape(RoundedRectangle(cornerRadius: DS.Radius.lg))
                    // The preview is for looking; a click anywhere on the tile picks the view.
                    .allowsHitTesting(false)
                    .overlay(RoundedRectangle(cornerRadius: DS.Radius.lg)
                        .strokeBorder(isCurrent ? DS.text : (hovering ? DS.lineStrong : DS.line),
                                      lineWidth: isCurrent ? DS.Stroke.emphasis : DS.Stroke.line))
                HStack(spacing: DS.Space.xs) {
                    Image(systemName: mode.symbol).font(.system(size: 11, weight: .light)).foregroundStyle(DS.textDim)
                    Text(mode.name).font(DS.Typeface.bodyStrong).foregroundStyle(DS.text).lineLimit(1)
                    Spacer(minLength: DS.Space.xs)
                    if isCurrent { Text("Current").dsLabel(DS.text, size: 9) }
                    if number <= 9 { Text("⌘\(number)").font(DS.Typeface.micro).foregroundStyle(DS.textFaint) }
                }
                Text(mode.blurb).font(DS.Typeface.caption).foregroundStyle(DS.textDim)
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
