#if os(macOS)
import DroidHUDCore
import SwiftUI

/// What sits behind the HUD's content: the theme's flat background. No materials, overlays or effects.
struct HUDBackdrop: View {
    var theme: HUDTheme

    var body: some View {
        ThemeColors(theme: theme).background
            .accessibilityHidden(true)
    }
}
#endif
