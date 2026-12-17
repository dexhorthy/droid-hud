#!/usr/bin/env bash
# Builds Droid HUD.app from the Swift package and signs it.
#
#   scripts/bundle-app.sh                 release build for this Mac's architecture, ad-hoc signed
#   UNIVERSAL=1 scripts/bundle-app.sh     arm64 + x86_64
#   OPEN=1 scripts/bundle-app.sh          launch it afterwards
#   WIDGETS=0 scripts/bundle-app.sh       leave out the WidgetKit extension
#   TEAM_ID=ABCDE12345 SIGN_IDENTITY="Developer ID Application: …" scripts/bundle-app.sh
#                                         sign with a real identity; the App Group becomes
#                                         ABCDE12345.com.dexhorthy.droidhud
#   APP_GROUP=… scripts/bundle-app.sh     override the App Group id
#
# Output: dist/Droid HUD.app and dist/DroidHUD.zip
set -euo pipefail
cd "$(dirname "$0")/.."

[[ "$(uname)" == "Darwin" ]] || { echo "Bundling needs macOS with Xcode installed." >&2; exit 1; }

VERSION="${VERSION:-$(git describe --tags --always 2>/dev/null || echo 0.1.0)}"
BUILD_NUMBER="${BUILD_NUMBER:-$(git rev-list --count HEAD 2>/dev/null || echo 1)}"
APP="dist/Droid HUD.app"
WIDGETS="${WIDGETS:-1}"
SIGN_IDENTITY="${SIGN_IDENTITY:--}"
TEAM_ID="${TEAM_ID:-}"
if [[ -n "$TEAM_ID" ]]; then
  APP_GROUP="${APP_GROUP:-$TEAM_ID.com.dexhorthy.droidhud}"
else
  APP_GROUP="${APP_GROUP:-group.com.dexhorthy.droidhud}"
fi

args=(-c release)
if [[ "${UNIVERSAL:-0}" == "1" ]]; then args+=(--arch arm64 --arch x86_64); fi

echo "▸ Building DroidHUD ($VERSION)…"
swift build "${args[@]}" --product DroidHUDApp
if [[ "$WIDGETS" == "1" ]]; then
  echo "▸ Building DroidHUDWidgets…"
  swift build "${args[@]}" --product DroidHUDWidgets
fi
BIN_DIR=$(swift build "${args[@]}" --show-bin-path)

fill() { sed -e "s/__VERSION__/${VERSION#v}/" -e "s/__BUILD__/$BUILD_NUMBER/" -e "s/__APP_GROUP__/$APP_GROUP/" "$1"; }

echo "▸ Assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN_DIR/DroidHUDApp" "$APP/Contents/MacOS/DroidHUD"
fill Sources/DroidHUD/Resources/Info.plist > "$APP/Contents/Info.plist"
# The committed icon (scripts/make-icon.sh draws it); regenerated only if it's missing.
if [[ -f Sources/DroidHUD/Resources/AppIcon.icns ]]; then
  cp Sources/DroidHUD/Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
else
  scripts/make-icon.sh "$APP/Contents/Resources/AppIcon.icns" || echo "  (icon generation skipped)"
fi
# Geist (SIL OFL 1.1), registered for the app through ATSApplicationFontsPath in Info.plist.
cp -R Sources/DroidHUD/Resources/Fonts "$APP/Contents/Resources/Fonts"

# Notarization requires a secure timestamp; ad-hoc signatures can't have one.
ts=(); [[ "$SIGN_IDENTITY" != "-" ]] && ts=(--timestamp)

ENT_DIR=$(mktemp -d)
trap 'rm -rf "$ENT_DIR"' EXIT

if [[ "$WIDGETS" == "1" ]]; then
  APPEX="$APP/Contents/PlugIns/DroidHUDWidgets.appex"
  echo "▸ Embedding widgets (App Group $APP_GROUP)"
  mkdir -p "$APPEX/Contents/MacOS" "$APPEX/Contents/Resources"
  cp "$BIN_DIR/DroidHUDWidgets" "$APPEX/Contents/MacOS/DroidHUDWidgets"
  # The extension runs in its own process and can't see the app's fonts; its Info.plist registers these.
  cp -R Sources/DroidHUD/Resources/Fonts "$APPEX/Contents/Resources/Fonts"
  fill Sources/DroidHUDWidgets/Resources/Info.plist > "$APPEX/Contents/Info.plist"
  fill Sources/DroidHUDWidgets/Resources/DroidHUDWidgets.entitlements > "$ENT_DIR/widgets.entitlements"
  plutil -lint "$APPEX/Contents/Info.plist" "$ENT_DIR/widgets.entitlements" > /dev/null
fi

echo "▸ Signing ($([[ "$SIGN_IDENTITY" == "-" ]] && echo "ad hoc" || echo "$SIGN_IDENTITY"))"
# Sign inside-out without --deep: --deep would re-sign the extension and drop its entitlements.
if [[ "$WIDGETS" == "1" ]]; then
  codesign --force --options runtime ${ts[@]+"${ts[@]}"} --entitlements "$ENT_DIR/widgets.entitlements" --sign "$SIGN_IDENTITY" "$APPEX"
fi
app_sign=(codesign --force --options runtime ${ts[@]+"${ts[@]}"} --sign "$SIGN_IDENTITY")
# Claim the App Group only with a real team, where macOS can verify it; an ad-hoc claim may stop
# the app launching. Without the claim the app skips the group container (writing there would
# make macOS ask for access to other apps' data), so ad-hoc builds have no widget data.
if [[ -n "$TEAM_ID" ]]; then
  fill Sources/DroidHUDWidgets/Resources/DroidHUD-app.entitlements > "$ENT_DIR/app.entitlements"
  app_sign+=(--entitlements "$ENT_DIR/app.entitlements")
fi
"${app_sign[@]}" "$APP"
codesign --verify --deep --strict --verbose=2 "$APP"

(cd dist && rm -f DroidHUD.zip && ditto -c -k --keepParent "Droid HUD.app" DroidHUD.zip)
echo "✓ Built $APP"
if [[ "$WIDGETS" == "1" ]]; then
  echo "  Widgets appear in the widget gallery after the app has launched once (move it to /Applications for best results)."
fi
if [[ "${OPEN:-0}" == "1" ]]; then open "$APP"; fi
