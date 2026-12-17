#!/usr/bin/env bash
# Generates Xcode/DroidHUD.xcodeproj from Xcode/project.yml (needs XcodeGen: brew install xcodegen).
# Use the Xcode build when you want Shortcuts and Siri to list Droid HUD's actions: only Xcode
# extracts App Intents metadata. scripts/bundle-app.sh stays the quick SwiftPM path.
set -euo pipefail
cd "$(dirname "$0")/../Xcode"
command -v xcodegen > /dev/null || { echo "XcodeGen not found. Install it with: brew install xcodegen" >&2; exit 1; }
xcodegen generate --spec project.yml
echo "✓ Generated Xcode/DroidHUD.xcodeproj. Set your team under Signing & Capabilities, then build the DroidHUD scheme."
if [[ "${OPEN:-0}" == "1" ]]; then open DroidHUD.xcodeproj; fi
