#if os(macOS)
import AppKit
import DroidHUDCore
import SwiftUI

/// The first-run window: welcome, API key, connection test, theme, HUD position and hotkey.
/// It draws in the current theme, so picking a theme restyles it on the spot.
struct OnboardingView: View {
    @EnvironmentObject var store: HUDStore
    var start: OnboardingStep
    var finish: () -> Void

    @State private var flow = OnboardingFlow()
    @State private var keyDraft = ""
    @State private var checks: [DiagnosticCheck] = []
    @State private var testing = false
    @State private var keyNote: String?

    var body: some View {
        let theme = store.theme
        let colors = ThemeColors(theme: theme)
        HStack(spacing: 0) {
            OnboardingSidebar(step: flow.step)
                .frame(width: 196)
            Rectangle().fill(colors.border).frame(width: 1)
            VStack(alignment: .leading, spacing: 0) {
                Text(flow.step.progressLabel).hudLabel(colors).foregroundStyle(colors.secondary)
                    .padding(.bottom, 6)
                Text(flow.step.title)
                    .font(colors.font(size: 26, weight: .light))
                    .foregroundStyle(colors.text)
                    .accessibilityAddTraits(.isHeader)
                    .padding(.bottom, 18)
                ScrollView {
                    content(colors)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .scrollIndicators(.never)
                Spacer(minLength: 0)
                footer(colors)
            }
            .padding(.horizontal, 32)
            .padding(.top, 44)
            .padding(.bottom, 22)
        }
        .frame(width: 720, height: 540)
        .background(colors.background)
        .hudTheme(theme)
        .hudVisuals()
        .preferredColorScheme(theme.prefersDark ? .dark : .light)
        .tint(colors.accent)
        .animation(.easeInOut(duration: 0.18), value: flow.step)
        .onAppear {
            flow.hasKey = store.hasAnyKey
            flow.go(to: start)
            if flow.step == .connection { runChecks() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .onboardingGoTo)) { note in
            if let step = note.object as? OnboardingStep { go(to: step) }
        }
    }

    // MARK: Steps

    @ViewBuilder private func content(_ colors: ThemeColors) -> some View {
        switch flow.step {
        case .welcome: WelcomeStep()
        case .apiKey: keyStep(colors)
        case .connection: connectionStep(colors)
        case .theme: ThemeStep()
        case .placement: PlacementStep()
        }
    }

    private func keyStep(_ colors: ThemeColors) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Droid HUD reads your droids through the Factory API. Create a key in Factory under Settings → API keys, then paste it here.")
                .font(colors.font(size: 13)).foregroundStyle(colors.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if let url = FactoryLinks.apiKeys(webBase: store.activeProfile.webBaseURL) {
                Button("Open API keys in Factory ↗") { NSWorkspace.shared.open(url) }
                    .buttonStyle(HUDButtonStyle(colors: colors, kind: .secondary))
            }
            VStack(alignment: .leading, spacing: 6) {
                Text("API key").hudLabel(colors).foregroundStyle(colors.secondary)
                SecureField("fk-…", text: $keyDraft)
                    .textFieldStyle(.plain)
                    .font(colors.font(size: 13, mono: true))
                    .padding(.horizontal, 10).padding(.vertical, 8)
                    .background(colors.panel, in: RoundedRectangle(cornerRadius: colors.theme.cornerRadius))
                    .overlay(RoundedRectangle(cornerRadius: colors.theme.cornerRadius).stroke(colors.border, lineWidth: 1))
                    .onSubmit { if canTestDraft { testDraft() } }
                    .onChange(of: keyDraft) { _, _ in
                        keyNote = nil
                        if flow.verdict?.problem == .rejectedKey { flow.verdict = nil }
                    }
                    .accessibilityLabel("Factory API key")
                if !keyDraft.isEmpty && !CredentialResolver.looksLikeAPIKey(keyDraft) {
                    Text("That doesn't look like a Factory API key. Keys are one long word with no spaces.")
                        .font(colors.font(size: 11)).foregroundStyle(colors.danger)
                }
            }
            if let current = store.currentKeyDescription, keyDraft.isEmpty {
                if store.lastError == .unauthorized {
                    note(colors, symbol: "xmark.octagon", tint: colors.danger,
                         "Factory rejected the current key, \(current). Paste a new one to reconnect.")
                } else {
                    note(colors, symbol: "checkmark.circle", tint: colors.state(.running),
                         "Found a key: \(current). Continue to use it, or paste another to replace it.")
                }
            }
            if let verdict = flow.verdict, verdict.problem == .rejectedKey {
                VerdictBanner(verdict: verdict) { act(on: verdict) }
            }
            if let keyNote { note(colors, symbol: "info.circle", tint: colors.secondary, keyNote) }
            note(colors, symbol: "lock", tint: colors.secondary,
                 "The key is tested first and saved only if Factory accepts it. It's kept in your login Keychain and only ever sent to Factory over HTTPS.")
        }
    }

    private func connectionStep(_ colors: ThemeColors) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("These are the same read-only checks as `droidhud doctor`: Factory's health, who the key belongs to, and whether it can read sessions, workstreams, computers and automations.")
                .font(colors.font(size: 13)).foregroundStyle(colors.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if testing {
                HStack(spacing: 8) {
                    ProgressView().controlSize(.small)
                    Text("Checking…").font(colors.font(size: 12)).foregroundStyle(colors.secondary)
                }
            } else if let verdict = flow.verdict {
                VerdictBanner(verdict: verdict) { act(on: verdict) }
            }
            VStack(spacing: 0) {
                ForEach(checks) { check in
                    CheckRow(check: check)
                    if check.id != checks.last?.id { Rectangle().fill(colors.border).frame(height: 1) }
                }
            }
            .background(colors.panel, in: RoundedRectangle(cornerRadius: colors.theme.cornerRadius))
            .overlay(RoundedRectangle(cornerRadius: colors.theme.cornerRadius).stroke(colors.border, lineWidth: 1))
            .opacity(checks.isEmpty ? 0 : 1)
        }
    }

    private func note(_ colors: ThemeColors, symbol: String, tint: Color, _ text: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: symbol).foregroundStyle(tint)
            Text(text).font(colors.font(size: 12)).foregroundStyle(colors.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    // MARK: Footer

    private func footer(_ colors: ThemeColors) -> some View {
        HStack(spacing: 10) {
            Button("Try demo mode") { tryDemo() }
                .buttonStyle(HUDButtonStyle(colors: colors, kind: .secondary))
                .help("Simulated droids, no API key needed. Turn it off later in Settings → General.")
            Spacer()
            if !flow.isFirst {
                Button("Back") { flow.back() }
                    .buttonStyle(HUDButtonStyle(colors: colors, kind: .secondary))
                    .keyboardShortcut(.cancelAction)
            }
            primaryButton(colors)
        }
        .padding(.top, 16)
        .overlay(alignment: .top) { Rectangle().fill(colors.border).frame(height: 1) }
    }

    @ViewBuilder private func primaryButton(_ colors: ThemeColors) -> some View {
        if flow.step == .apiKey && !keyDraft.isEmpty {
            Button(testing ? "Testing…" : "Test and save") { testDraft() }
                .buttonStyle(HUDButtonStyle(colors: colors))
                .keyboardShortcut(.defaultAction)
                .disabled(!canTestDraft || testing)
                .opacity(canTestDraft ? 1 : 0.5)
        } else {
            Button(flow.primaryLabel) { primary() }
                .buttonStyle(HUDButtonStyle(colors: colors))
                .keyboardShortcut(.defaultAction)
                .disabled(!flow.canAdvance && !flow.isLast)
                .opacity(flow.canAdvance || flow.isLast ? 1 : 0.5)
        }
    }

    private var canTestDraft: Bool { CredentialResolver.looksLikeAPIKey(keyDraft) }

    // MARK: Actions

    private func go(to step: OnboardingStep) {
        flow.hasKey = store.hasAnyKey
        flow.go(to: step)
        if flow.step == .connection && flow.verdict == nil { runChecks() }
    }

    private func primary() {
        if flow.isLast {
            store.settings.onboardingCompleted = true
            store.settings.hudVisible = true
            finish()
            return
        }
        guard flow.advance() else { return }
        if flow.step == .connection && flow.verdict == nil { runChecks() }
    }

    private func testDraft() {
        testing = true
        let draft = keyDraft
        Task {
            let result = await store.testAndSaveKey(draft)
            testing = false
            checks = result.checks
            flow.keyChanged(hasKey: result.saved || store.hasAnyKey)
            flow.verdict = ConnectionVerdict.from(result.checks)
            if result.saved {
                keyDraft = ""
                flow.go(to: .connection)
            } else if result.checks.isEmpty {
                keyNote = "That doesn't look like a Factory API key. Copy it again from Factory."
            } else if flow.verdict?.problem != .rejectedKey {
                keyNote = "Couldn't write to the Keychain. Try again, or set FACTORY_API_KEY instead."
            }
        }
    }

    private func runChecks() {
        guard !testing else { return }
        testing = true
        Task {
            checks = await store.diagnoseCurrentKey()
            flow.verdict = ConnectionVerdict.from(checks)
            testing = false
        }
    }

    private func act(on verdict: ConnectionVerdict) {
        switch verdict.action {
        case .pasteKey: flow.go(to: .apiKey)
        case .createKey:
            if let url = FactoryLinks.apiKeys(webBase: store.activeProfile.webBaseURL) { NSWorkspace.shared.open(url) }
            flow.go(to: .apiKey)
        case .retry:
            flow.verdict = nil
            runChecks()
        case .continue: primary()
        }
    }

    private func tryDemo() {
        store.settings.demoMode = true
        store.settings.hudVisible = true
        store.settings.onboardingCompleted = true
        finish()
    }
}

// MARK: Pieces

private struct OnboardingSidebar: View {
    var step: OnboardingStep
    @Environment(\.hudTheme) private var theme

    var body: some View {
        let colors = ThemeColors(theme: theme)
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 28, height: 28)
                Text(theme.style.brandTitle).hudLabel(colors, size: 11).foregroundStyle(colors.text)
            }
            .padding(.bottom, 28)
            ForEach(OnboardingStep.allCases, id: \.self) { s in
                HStack(spacing: 10) {
                    Text(String(format: "%02d", s.rawValue + 1)).font(colors.font(size: 10, mono: true))
                        .foregroundStyle(s == step ? colors.text : colors.secondary)
                    Text(s.shortName).hudLabel(colors, size: 10)
                        .foregroundStyle(s == step ? colors.text : (s < step ? colors.secondary : colors.state(.idle)))
                    Spacer()
                    if s < step { Image(systemName: "checkmark").font(.system(size: 9, weight: .semibold)).foregroundStyle(colors.secondary) }
                }
                .padding(.vertical, 7)
                .padding(.horizontal, 8)
                .background(s == step ? colors.selection : .clear, in: RoundedRectangle(cornerRadius: theme.cornerRadius))
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("\(s.shortName), step \(s.rawValue + 1)\(s == step ? ", current" : s < step ? ", done" : "")")
            }
            Spacer()
            Text("You can change all of this later in Settings.")
                .font(colors.font(size: 11)).foregroundStyle(colors.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 16)
        .padding(.top, 44)
        .padding(.bottom, 22)
        .frame(maxHeight: .infinity, alignment: .top)
        .background(colors.panel)
    }
}

private struct WelcomeStep: View {
    @Environment(\.hudTheme) private var theme

    var body: some View {
        let colors = ThemeColors(theme: theme)
        VStack(alignment: .leading, spacing: 18) {
            Text("Every Factory droid you're running, one glance away. Droid HUD floats over your editor and tells you which droids are working, which are done, and which are waiting on you.")
                .font(colors.font(size: 14)).foregroundStyle(colors.text)
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 12) {
                row(colors, "rectangle.on.rectangle", "A HUD that stays on top", "Running, queued, done and needs-you, across every Space.")
                row(colors, "hand.raised", "Answer without switching apps", "Allow a command, pick an answer or reply from the HUD.", tint: colors.state(.needsInput))
                row(colors, "lock", "Your key stays on this Mac", "Kept in the Keychain and sent only to Factory. No telemetry.")
            }
            Text("Setup takes about a minute. No key yet? Try demo mode to look around with simulated droids.")
                .font(colors.font(size: 12)).foregroundStyle(colors.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func row(_ colors: ThemeColors, _ symbol: String, _ title: String, _ detail: String, tint: Color? = nil) -> some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol).frame(width: 18).foregroundStyle(tint ?? colors.text)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(colors.font(size: 13, weight: .medium)).foregroundStyle(colors.text)
                Text(detail).font(colors.font(size: 12)).foregroundStyle(colors.secondary)
            }
        }
    }
}

private struct ThemeStep: View {
    @EnvironmentObject var store: HUDStore
    @Environment(\.hudTheme) private var theme

    var body: some View {
        let colors = ThemeColors(theme: theme)
        VStack(alignment: .leading, spacing: 14) {
            Text("Factory Dark is the default. Every theme meets WCAG AA contrast and follows Reduce Motion.")
                .font(colors.font(size: 13)).foregroundStyle(colors.secondary)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 10), count: 5), spacing: 10) {
                ForEach(HUDTheme.all) { t in
                    OnboardingThemeSwatch(theme: t, selected: store.settings.themeId == t.id, isDefault: t.id == HUDTheme.defaultTheme.id)
                        .onTapGesture { store.settings.themeId = t.id }
                        .accessibilityAddTraits(store.settings.themeId == t.id ? [.isButton, .isSelected] : .isButton)
                        .accessibilityAction { store.settings.themeId = t.id }
                }
            }
        }
    }
}

private struct OnboardingThemeSwatch: View {
    var theme: HUDTheme
    var selected: Bool
    var isDefault: Bool
    @Environment(\.hudTheme) private var current

    var body: some View {
        let own = ThemeColors(theme: theme)
        let ui = ThemeColors(theme: current)
        VStack(alignment: .leading, spacing: 6) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 4) {
                    ForEach([DroidState.needsInput, .running, .queued, .idle], id: \.self) { s in
                        Circle().fill(own.state(s)).frame(width: 6, height: 6)
                    }
                    Spacer()
                }
                RoundedRectangle(cornerRadius: 1).fill(own.text.opacity(0.85)).frame(width: 46, height: 3)
                RoundedRectangle(cornerRadius: 1).fill(own.secondary.opacity(0.7)).frame(width: 30, height: 3)
            }
            .padding(8)
            .frame(maxWidth: .infinity, minHeight: 34, alignment: .topLeading)
            .background(own.panel, in: RoundedRectangle(cornerRadius: min(theme.cornerRadius, 6)))
            .padding(6)
            .background(own.background, in: RoundedRectangle(cornerRadius: min(theme.cornerRadius, 6) + 2))
            .overlay(RoundedRectangle(cornerRadius: min(theme.cornerRadius, 6) + 2)
                .stroke(selected ? ui.text : ui.border, lineWidth: selected ? 2 : 1))
            Text(theme.name.components(separatedBy: " (").first ?? theme.name)
                .font(ui.font(size: 11, weight: selected ? .medium : .regular))
                .foregroundStyle(selected ? ui.text : ui.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(theme.name)\(isDefault ? ", default" : "")")
    }
}

private struct PlacementStep: View {
    @EnvironmentObject var store: HUDStore
    @Environment(\.hudTheme) private var theme

    private func snapHUD() {
        let corner = store.settings.hudCorner
        DispatchQueue.main.async { (NSApp.delegate as? AppDelegate)?.snapHUD(to: corner) }
    }

    var body: some View {
        let colors = ThemeColors(theme: theme)
        HStack(alignment: .top, spacing: 28) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Corner").hudLabel(colors).foregroundStyle(colors.secondary)
                // Snap even when the corner is unchanged: the HUD may sit wherever it was last dragged.
                ScreenCornerPicker(corner: Binding(get: { store.settings.hudCorner },
                                                   set: { store.settings.hudCorner = $0; snapHUD() }))
                    .frame(width: 220, height: 140)
                Text(store.settings.hudCorner.label).font(colors.font(size: 12)).foregroundStyle(colors.text)
                Toggle("Show the HUD now", isOn: Binding(get: { store.settings.hudVisible },
                                                          set: { store.settings.hudVisible = $0; if $0 { snapHUD() } }))
                    .toggleStyle(.checkbox)
                    .font(colors.font(size: 12))
                Text("Drag the HUD anywhere later; it remembers where you put it.")
                    .font(colors.font(size: 11)).foregroundStyle(colors.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(width: 220)
            VStack(alignment: .leading, spacing: 10) {
                Text("Show or hide the HUD").hudLabel(colors).foregroundStyle(colors.secondary)
                ForEach(HUDHotkey.presets) { hk in
                    hotkeyRow(colors, label: hk.display, selected: store.settings.hotkeyEnabled && store.settings.hudHotkey == hk) {
                        store.settings.hudHotkey = hk
                        store.settings.hotkeyEnabled = true
                    }
                }
                hotkeyRow(colors, label: "No global hotkeys", selected: !store.settings.hotkeyEnabled) {
                    store.settings.hotkeyEnabled = false
                }
                Text("The palette (⌥⌘K), next droid (⌥⌘J) and popover (⌥⌘B) shortcuts stay as they are.")
                    .font(colors.font(size: 11)).foregroundStyle(colors.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func hotkeyRow(_ colors: ThemeColors, label: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                    .foregroundStyle(selected ? colors.text : colors.secondary)
                Text(label).font(colors.font(size: 13, mono: label.count <= 8)).foregroundStyle(colors.text)
                Spacer()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

/// A miniature screen; click a corner to snap the HUD there.
private struct ScreenCornerPicker: View {
    @Binding var corner: HUDCorner
    @Environment(\.hudTheme) private var theme

    var body: some View {
        let colors = ThemeColors(theme: theme)
        GeometryReader { geo in
            let w = geo.size.width, h = geo.size.height
            let hud = CGSize(width: w * 0.22, height: h * 0.4)
            ZStack(alignment: .topLeading) {
                RoundedRectangle(cornerRadius: 6).fill(colors.panel)
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(colors.border, lineWidth: 1))
                Rectangle().fill(colors.border).frame(height: 8).clipShape(UnevenRoundedRectangle(topLeadingRadius: 6, topTrailingRadius: 6))
                ForEach(HUDCorner.allCases) { c in
                    cornerButton(c, colors: colors, hud: hud, origin: position(c, size: geo.size, hud: hud))
                }
            }
            .frame(width: w, height: h)
        }
    }

    private func cornerButton(_ c: HUDCorner, colors: ThemeColors, hud: CGSize, origin: CGPoint) -> some View {
        let isOn = c == corner
        let fill: Color = isOn ? colors.text : colors.text.opacity(0.06)
        let stroke: Color = isOn ? colors.text : colors.border
        let traits: AccessibilityTraits = isOn ? [.isButton, .isSelected] : .isButton
        return Button { corner = c } label: {
            RoundedRectangle(cornerRadius: 3)
                .fill(fill)
                .overlay(RoundedRectangle(cornerRadius: 3).stroke(stroke, lineWidth: 1))
                .frame(width: hud.width, height: hud.height)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .offset(x: origin.x, y: origin.y)
        .help(c.label)
        .accessibilityLabel(c.label)
        .accessibilityAddTraits(traits)
    }

    private func position(_ c: HUDCorner, size: CGSize, hud: CGSize) -> CGPoint {
        let inset: CGFloat = 8
        let top: CGFloat = 8 + inset
        switch c {
        case .topLeft: return CGPoint(x: inset, y: top)
        case .topRight: return CGPoint(x: size.width - hud.width - inset, y: top)
        case .bottomLeft: return CGPoint(x: inset, y: size.height - hud.height - inset)
        case .bottomRight: return CGPoint(x: size.width - hud.width - inset, y: size.height - hud.height - inset)
        }
    }
}

/// One doctor check: status, name and detail.
private struct CheckRow: View {
    var check: DiagnosticCheck
    @Environment(\.hudTheme) private var theme

    var body: some View {
        let colors = ThemeColors(theme: theme)
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: symbol).foregroundStyle(tint(colors)).frame(width: 14)
            Text(check.name).hudLabel(colors).foregroundStyle(colors.text).frame(width: 96, alignment: .leading)
            Text(check.detail).font(colors.font(size: 11, mono: true)).foregroundStyle(colors.secondary)
                .lineLimit(2).textSelection(.enabled)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 12).padding(.vertical, 7)
        .accessibilityElement(children: .combine)
    }

    private var symbol: String {
        switch check.status {
        case .ok: return "checkmark"
        case .warn: return "exclamationmark.triangle"
        case .fail: return "xmark"
        }
    }

    private func tint(_ colors: ThemeColors) -> Color {
        switch check.status {
        case .ok: return colors.state(.running)
        case .warn: return colors.secondary
        case .fail: return colors.danger
        }
    }
}

/// The verdict in one line, its explanation and one button.
private struct VerdictBanner: View {
    var verdict: ConnectionVerdict
    var action: () -> Void
    @Environment(\.hudTheme) private var theme

    var body: some View {
        let colors = ThemeColors(theme: theme)
        let tint: Color = verdict.status == .ok ? colors.state(.running) : verdict.status == .warn ? colors.text : colors.danger
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: verdict.status == .ok ? "checkmark.circle" : verdict.status == .warn ? "exclamationmark.triangle" : "xmark.octagon")
                .font(.system(size: 16)).foregroundStyle(tint)
            VStack(alignment: .leading, spacing: 4) {
                Text(verdict.headline).font(colors.font(size: 13, weight: .medium)).foregroundStyle(colors.text)
                Text(verdict.detail).font(colors.font(size: 12)).foregroundStyle(colors.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if verdict.action != .continue {
                Button(verdict.actionLabel, action: action)
                    .buttonStyle(HUDButtonStyle(colors: colors, kind: .secondary))
            }
        }
        .padding(12)
        .background(colors.panel, in: RoundedRectangle(cornerRadius: theme.cornerRadius))
        .overlay(RoundedRectangle(cornerRadius: theme.cornerRadius)
            .stroke(verdict.status == .fail ? colors.danger.opacity(0.6) : colors.border, lineWidth: 1))
        .accessibilityElement(children: .contain)
    }
}
#endif
