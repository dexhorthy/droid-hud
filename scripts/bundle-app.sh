#!/usr/bin/env bash
# Builds Droid HUD.app from the Swift package and ad-hoc signs it.
#
#   scripts/bundle-app.sh                 release build for this Mac's architecture
#   UNIVERSAL=1 scripts/bundle-app.sh     arm64 + x86_64
#   OPEN=1 scripts/bundle-app.sh          launch it afterwards
#
# Output: dist/Droid HUD.app and dist/DroidHUD.zip
set -euo pipefail
cd "$(dirname "$0")/.."

[[ "$(uname)" == "Darwin" ]] || { echo "Bundling needs macOS with Xcode installed." >&2; exit 1; }

VERSION="${VERSION:-$(git describe --tags --always 2>/dev/null || echo 0.1.0)}"
BUILD_NUMBER="${BUILD_NUMBER:-$(git rev-list --count HEAD 2>/dev/null || echo 1)}"
APP="dist/Droid HUD.app"

args=(-c release --product DroidHUD)
if [[ "${UNIVERSAL:-0}" == "1" ]]; then args+=(--arch arm64 --arch x86_64); fi

echo "▸ Building DroidHUD ($VERSION)…"
swift build "${args[@]}"
BIN_DIR=$(swift build "${args[@]}" --show-bin-path)

echo "▸ Assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/DroidHUD" "$APP/Contents/MacOS/DroidHUD"
sed -e "s/__VERSION__/${VERSION#v}/" -e "s/__BUILD__/$BUILD_NUMBER/" Sources/DroidHUD/Resources/Info.plist > "$APP/Contents/Info.plist"
if [[ -f Sources/DroidHUD/Resources/AppIcon.icns ]]; then
  cp Sources/DroidHUD/Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
else
  scripts/make-icon.sh "$APP/Contents/Resources/AppIcon.icns" || echo "  (icon generation skipped)"
fi
# Geist (SIL OFL 1.1), registered for the app through ATSApplicationFontsPath in Info.plist.
cp -R Sources/DroidHUD/Resources/Fonts "$APP/Contents/Resources/Fonts"

echo "▸ Signing (ad hoc)"
codesign --force --deep --options runtime --sign - "$APP"
codesign --verify --verbose=2 "$APP"

(cd dist && rm -f DroidHUD.zip && ditto -c -k --keepParent "Droid HUD.app" DroidHUD.zip)
echo "✓ Built $APP"
if [[ "${OPEN:-0}" == "1" ]]; then open "$APP"; fi
