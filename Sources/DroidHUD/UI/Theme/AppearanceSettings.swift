#if os(macOS)
import DroidHUDCore
import SwiftUI

/// Settings → Look & Sound: theme gallery, motion, text size, contrast and the sound pack.
struct AppearanceSettings: View {
    @EnvironmentObject var store: HUDStore

    var body: some View {
        Form {
            HUDSection("Theme") {
                ThemeGallery(selection: $store.settings.themeId)
            }
            HUDSection("Motion") {
                Picker("Animation", selection: $store.settings.visuals.motion) {
                    ForEach(MotionLevel.allCases) { Text($0.label).tag($0) }
                }
                Toggle("Follow macOS Reduce Motion", isOn: $store.settings.visuals.followSystemReduceMotion)
                Toggle("Celebrate when a droid finishes", isOn: $store.settings.visuals.celebrateFinishes)
                Toggle("Animate the menu bar icon", isOn: $store.settings.pulseMenuBar)
            }
            HUDSection("Readability") {
                Picker("Text size", selection: $store.settings.visuals.textSize) {
                    ForEach(TextSizePreference.allCases) { Text($0.label).tag($0) }
                }
                Picker("Contrast", selection: $store.settings.visuals.contrast) {
                    ForEach(ContrastPreference.allCases) { Text($0.label).tag($0) }
                }
                Toggle("Show state shapes as well as colors", isOn: $store.settings.visuals.stateShapes)
                    .help("Needs you ◆, running ●, queued ▲, idle ■. Always on in the high-contrast themes and with Differentiate Without Color.")
                ContrastReport(theme: store.theme)
            }
            HUDSection("Sound") {
                Picker("Sound pack", selection: $store.settings.visuals.soundPack) {
                    Text("Match theme (\(store.theme.style.soundPack.label))").tag(SoundPack?.none)
                    ForEach(SoundPack.allCases) { Text($0.label).tag(SoundPack?.some($0)) }
                }
                Text(store.soundPack.detail).font(.caption).foregroundStyle(.secondary)
                LabeledContent("Volume") {
                    Slider(value: $store.settings.visuals.soundVolume, in: 0...1)
                    Text(HUDFormat.percent(store.settings.visuals.soundVolume)).monospacedDigit().frame(width: 44)
                }
                HStack {
                    Text("Preview")
                    Spacer()
                    ForEach(HUDSound.allCases, id: \.self) { cue in
                        Button(cue.previewLabel) {
                            SoundPlayer.shared.play(cue, pack: store.soundPack, volume: store.settings.visuals.soundVolume)
                        }
                        .controlSize(.small)
                        .disabled(store.soundPack == .silent)
                    }
                }
            }
        }
        .hudForm()
    }
}

extension HUDSound {
    var previewLabel: String {
        switch self {
        case .chime: return "Chime"
        case .alert: return "Needs you"
        case .success: return "Done"
        case .failure: return "Failed"
        case .blip: return "Blip"
        }
    }
}

/// A grid of live theme swatches, grouped by family. Each swatch is a tiny HUD in that theme.
struct ThemeGallery: View {
    @Binding var selection: String
    @Environment(\.hudTheme) private var current

    var body: some View {
        let colors = ThemeColors(theme: current)
        VStack(alignment: .leading, spacing: 10) {
            ForEach(HUDTheme.byFamily) { group in
                Text(group.family.label).hudLabel(colors, size: 9).foregroundStyle(colors.tertiary)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                    ForEach(group.themes) { theme in
                        ThemeSwatch(theme: theme, selected: theme.id == selection, selectionColor: colors.text)
                            .onTapGesture { withAnimation(.easeInOut(duration: 0.2)) { selection = theme.id } }
                            .accessibilityElement(children: .ignore)
                            .accessibilityLabel(theme.name)
                            .accessibilityAddTraits(theme.id == selection ? AccessibilityTraits([.isButton, .isSelected]) : AccessibilityTraits.isButton)
                            .accessibilityAction { selection = theme.id }
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }
}

struct ThemeSwatch: View {
    var theme: HUDTheme
    var selected: Bool
    /// Outline for the chosen swatch, in the ink of the theme the settings window is drawn in.
    var selectionColor: Color = .primary

    var body: some View {
        let colors = ThemeColors(theme: theme)
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                Text(theme.style.brandTitle)
                    .font(theme.usesUppercaseLabels ? colors.font(size: 9, weight: .medium, mono: true)
                          : .system(size: 9, weight: .heavy, design: theme.monospaced ? .monospaced : .rounded))
                    .tracking(theme.usesUppercaseLabels ? 0.8 : 0)
                    .foregroundStyle(colors.accent)
                    .lineLimit(1)
                Spacer()
            }
            ForEach([DroidState.needsInput, .running, .idle], id: \.self) { s in
                HStack(spacing: 5) {
                    StatusRing(state: s, size: 6)
                    RoundedRectangle(cornerRadius: 2).fill(colors.text.opacity(0.75)).frame(width: s == .running ? 54 : 40, height: 4)
                    Spacer()
                    RoundedRectangle(cornerRadius: 2).fill(colors.state(s)).frame(width: 14, height: 4)
                }
            }
            Text(theme.name).font(colors.font(size: 10)).foregroundStyle(colors.secondary).lineLimit(1)
        }
        .padding(8)
        .background { HUDBackdrop(theme: theme) }
        .clipShape(RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(colors.border, lineWidth: 1))
        .hudTheme(theme)
        .environment(\.colorScheme, theme.prefersDark ? .dark : .light)
        // High-contrast swatches carry a strong border of their own, so the selection is a
        // separate ring outside the swatch rather than a recoloured edge.
        .padding(3)
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(selected ? selectionColor : .clear, lineWidth: 1.5))
        .contentShape(Rectangle())
    }
}

/// Shows the current theme's worst contrast pair, so the user can see what "Increase contrast" buys.
struct ContrastReport: View {
    var theme: HUDTheme

    var body: some View {
        let issues = theme.contrastIssues(.increased)
        let worst = issues.min { $0.ratio < $1.ratio }
        LabeledContent("Contrast check") {
            if let worst {
                Text("Meets WCAG AA. Increase contrast lifts \(worst.role.replacingOccurrences(of: "/", with: " on ")) from \(String(format: "%.1f", worst.ratio)):1")
                    .foregroundStyle(.secondary)
            } else {
                Label("7:1 text, 4.5:1 states", systemImage: "checkmark").foregroundStyle(.secondary)
            }
        }
        .font(.caption)
    }
}
#endif
