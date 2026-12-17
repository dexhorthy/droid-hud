#!/usr/bin/env bash
# One-step check on a Mac: toolchain, secret scan, build, tests, CLI smoke test, app bundle.
#
#   scripts/mac-check.sh            run everything
#   scripts/mac-check.sh --open     ...and launch the app at the end
#   scripts/mac-check.sh --clean    start from a clean .build
#
# Full output goes to dist/mac-check.log. Exits non-zero on the first failing step.
set -uo pipefail
cd "$(dirname "$0")/.." || exit 1

OPEN_APP=0
for arg in "$@"; do
  case "$arg" in
    --open) OPEN_APP=1 ;;
    --clean) rm -rf .build ;;
    -h|--help) sed -n '2,8p' "$0"; exit 0 ;;
    *) echo "unknown option: $arg" >&2; exit 2 ;;
  esac
done

mkdir -p dist
LOG=dist/mac-check.log
: > "$LOG"
bold=$(tput bold 2>/dev/null || true); red=$(tput setaf 1 2>/dev/null || true)
green=$(tput setaf 2 2>/dev/null || true); reset=$(tput sgr0 2>/dev/null || true)

step() {
  local name="$1"; shift
  local start=$SECONDS
  printf '%s▸ %s%s … ' "$bold" "$name" "$reset"
  echo "===== $name: $*" >> "$LOG"
  if "$@" >> "$LOG" 2>&1; then
    printf '%sok%s (%ss)\n' "$green" "$reset" $((SECONDS - start))
  else
    printf '%sFAILED%s (%ss)\n\n' "$red" "$reset" $((SECONDS - start))
    echo "Last lines of $LOG:"
    grep -E 'error:|warning: .*unavailable|FAIL|failed' "$LOG" | head -40 || true
    echo "…"
    tail -n 25 "$LOG"
    exit 1
  fi
}

[[ "$(uname)" == "Darwin" ]] || { echo "This script is for macOS. On Linux run: swift build && swift test" >&2; exit 1; }

toolchain() {
  sw_vers
  xcode-select -p
  xcodebuild -version
  swift --version
  local major
  major=$(sw_vers -productVersion | cut -d. -f1)
  (( major >= 14 )) || { echo "Droid HUD needs macOS 14 or later"; return 1; }
}

smoke() {
  local bin
  bin=$(swift build --show-bin-path)/droidhud
  "$bin" --demo --no-color status > /dev/null
  "$bin" --demo --no-color doctor
  "$bin" --demo --json needs | python3 -c 'import json,sys; json.load(sys.stdin); print("json ok")'
}

verify_bundle() {
  local app="dist/Droid HUD.app"
  test -x "$app/Contents/MacOS/DroidHUD"
  plutil -lint "$app/Contents/Info.plist"
  test -f "$app/Contents/Resources/Fonts/Geist-Regular.ttf"
  codesign --verify --deep --strict "$app"
  /usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist"
}

step "Toolchain"         toolchain
step "Secret scan"       scripts/check-secrets.sh --all
step "Build (debug)"     swift build
step "Tests"             swift test
step "CLI smoke test"    smoke
step "Bundle app"        scripts/bundle-app.sh
step "Verify bundle"     verify_bundle

echo
echo "${green}${bold}All checks passed.${reset} App: dist/Droid HUD.app  ·  Log: $LOG"
if [[ $OPEN_APP == 1 ]]; then open "dist/Droid HUD.app"; fi
