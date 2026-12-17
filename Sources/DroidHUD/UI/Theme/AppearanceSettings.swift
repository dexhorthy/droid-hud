#if os(macOS)
import DroidHUDCore
import SwiftUI

/// Settings → Look & Sound: theme gallery, motion, text size, contrast and the sound pack.
struct AppearanceSettings: View {
    @EnvironmentObject var store: HUDStore

    var body: some View {
        Form {
            Section("Theme") {
                ThemeGallery(selection: $store.settings.themeId)
            }
            Section("Motion") {
                Picker("Animation", selection: $store.settings.visuals.motion) {
                    ForEach(MotionLevel.allCases) { Text($0.label).tag($0) }
                }
                Toggle("Follow macOS Reduce Motion", isOn: $store.settings.visuals.followSystemReduceMotion)
                Toggle("Backdrop effects (scanlines, grid, CRT glow)", isOn: $store.settings.visuals.backdropEffects)
                Toggle("Celebrate when a droid finishes", isOn: $store.settings.visuals.celebrateFinishes)
                Toggle("Animate the menu bar icon", isOn: $store.settings.pulseMenuBar)
            }
            Section("Readability") {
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
            Section("Sound") {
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
        .formStyle(.grouped)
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

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(HUDTheme.byFamily) { group in
                Text(group.family.label).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 150), spacing: 10)], spacing: 10) {
                    ForEach(group.themes) { theme in
                        ThemeSwatch(theme: theme, selected: theme.id == selection)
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

    var body: some View {
        let colors = ThemeColors(theme: theme)
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 4) {
                Text(theme.style.brandTitle)
                    .font(theme.usesUppercaseLabels ? colors.font(size: 9, weight: .medium, mono: true)
                          : .system(size: 9, weight: .heavy, design: theme.monospaced ? .monospaced : .rounded))
                    .tracking(theme.usesUppercaseLabels ? 0.8 : 0)
                    .foregroundStyle(colors.accent)
                    .hudGlow(colors.accent, enabled: theme.glow, radius: 3)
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
            Text(theme.name).font(.system(size: 10, weight: .medium)).foregroundStyle(colors.secondary).lineLimit(1)
        }
        .padding(8)
        .background { HUDBackdrop(theme: theme) }
        .clipShape(RoundedRectangle(cornerRadius: max(4, theme.cornerRadius / 2 + 2)))
        .overlay(RoundedRectangle(cornerRadius: max(4, theme.cornerRadius / 2 + 2))
            .stroke(selected ? Color.accentColor : (theme.isFlat ? colors.border : colors.secondary.opacity(0.3)), lineWidth: selected ? 2.5 : 1))
        .hudTheme(theme)
        .environment(\.colorScheme, theme.prefersDark ? .dark : .light)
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
                Label("7:1 text, 4.5:1 states", systemImage: "checkmark.seal.fill").foregroundStyle(.green)
            }
        }
        .font(.caption)
    }
}
#endif
