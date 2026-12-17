#!/usr/bin/env bash
# Captures real screenshots of `droidhud top` running in demo mode.
# Runs the binary inside tmux, sends keys, captures the screen with its colors, renders it as a
# terminal window in headless Chrome, and writes PNGs to the output directory.
#   scripts/tui-screenshots.sh [out-dir]      (needs tmux, python3, google-chrome or chromium)
# On macOS, Google Chrome in /Applications is used when no chrome is on PATH; CHROME overrides both.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
out="${1:-dist/tui-screenshots}"
mkdir -p "$out"
work="$(mktemp -d)"
trap 'tmux -L droidhud-shots kill-server 2>/dev/null || true; rm -rf "$work"' EXIT
chrome="${CHROME:-$(command -v google-chrome || command -v chromium || command -v chromium-browser || echo "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome")}"
[[ -x "$chrome" ]] || { echo "Chrome or Chromium is required (set CHROME to its path)" >&2; exit 2; }
swift build --product droidhud >/dev/null
bin="$PWD/.build/debug/droidhud"
tm() { tmux -L droidhud-shots -f /dev/null "$@"; }

# name cols rows theme "keys…"   (keys are tmux send-keys arguments, run one at a time with a pause)
shot() {
  local name="$1" cols="$2" rows="$3" theme="$4"; shift 4
  tm new-session -d -s "$name" -x "$cols" -y "$rows" "env COLORTERM=truecolor TERM=xterm-256color $bin --demo --theme $theme top; sleep 60"
  sleep 5
  for k in "$@"; do tm send-keys -t "$name" "$k"; sleep 0.7; done
  sleep 0.6
  tm capture-pane -t "$name" -e -p > "$work/$name.ans"
  tm kill-session -t "$name"
  python3 scripts/ansi2html.py "$work/$name.ans" --cols "$cols" --rows "$rows" \
    --title "droidhud top — ${cols}×${rows}" > "$work/$name.html" 2> "$work/$name.size"
  read -r w h < "$work/$name.size"
  "$chrome" --headless=new --no-sandbox --disable-gpu --hide-scrollbars --force-device-scale-factor=2 \
    --window-size="$w,$h" --screenshot="$out/$name.png" "file://$work/$name.html" >/dev/null 2>&1
  echo "$out/$name.png"
}

shot tui-overview   160 45 factory
shot tui-answer     160 45 factory       Enter
shot tui-confirm    160 45 midnight      j a
shot tui-detail     160 45 synthwave     Tab v
shot tui-phosphor   160 45 phosphor
shot tui-light      160 45 factory-light
shot tui-themes     140 40 tron          t j
shot tui-filter     140 40 amber         / i s : r u n n i n g
shot tui-help       120 36 factory       '?'
shot tui-compact    100 30 midnight
shot tui-search     140 40 factory       f c h e c k o u t Enter
