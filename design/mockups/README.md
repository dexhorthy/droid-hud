# Droid HUD design mockups

These PNGs are **mockups**, not screenshots. They are HTML/CSS approximations of the SwiftUI views in `Sources/DroidHUD/UI`, filled with data from the demo engine (`droidhud --demo export json`) and colored with the theme hex values in `Sources/DroidHUDCore/Domain/HUDTheme.swift`. Every image is labeled as a mockup.

They follow factory.ai's look, like the app's Factory Dark (default) and Factory Light themes: Geist and Geist Mono, small uppercase mono labels, warm neutrals, 1px hairlines, small radii, and flat surfaces with no gradients, shadows or blur, with orange kept for droids that need you. `hud-panel.png`, `menubar-popover.png` and `notification.png` use Factory Dark on a plain light desktop, `dashboard.png` uses Factory Light, and `hud-themes.png` shows both themes with their palettes.

To regenerate (needs Python 3, `google-chrome`, and the Geist and Geist Mono fonts): run `.build/debug/droidhud --demo export json > design/mockups/demo-snapshot.json` to refresh the data, then run `python3 design/mockups/build.py`. You can pass mockup names to build only those, for example `python3 design/mockups/build.py dashboard`.
The intermediate HTML is written to `design/mockups/html/`. Fleet-activity history and the activity feed are synthesized from the snapshot, because the app keeps them in memory only.
