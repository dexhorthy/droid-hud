# Droid HUD design mockups

These PNGs are **mockups**, not screenshots. They are HTML/CSS approximations of the SwiftUI views in `Sources/DroidHUD/UI`, filled with data from the demo engine (`droidhud --demo export json`) and colored with the theme hex values in `Sources/DroidHUDCore/Domain/HUDTheme.swift`. Every image is labeled as a mockup.

To regenerate (needs Python 3 and `google-chrome`): run `.build/debug/droidhud --demo export json > design/mockups/demo-snapshot.json` to refresh the data, then run `python3 design/mockups/build.py`. You can pass mockup names to build only those, for example `python3 design/mockups/build.py dashboard`.
Widget and Control Center mockups (`widgets-desktop.png`, `widgets-themes.png`) come from `python3 design/mockups/widgets.py`, which reuses the same data and helpers and mirrors `WidgetSnapshot.make` for what each widget shows.
The intermediate HTML is written to `design/mockups/html/`. Fleet-activity history and the activity feed are synthesized from the snapshot, because the app keeps them in memory only.
