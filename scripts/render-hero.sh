#!/usr/bin/env bash
# Renders docs/images/hero.png from docs/images/hero.html with headless Chrome.
#   scripts/render-hero.sh
set -euo pipefail
cd "$(dirname "$0")/.."
chrome="${CHROME:-$(command -v google-chrome || command -v chromium || command -v chromium-browser || echo "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome")}"
"$chrome" --headless=new --disable-gpu --hide-scrollbars --force-device-scale-factor="${SCALE:-1.5}" \
  --window-size=1600,900 --virtual-time-budget=3000 --allow-file-access-from-files \
  --screenshot="$PWD/docs/images/hero.png" "file://$PWD/docs/images/hero.html" 2>/dev/null
echo "✓ docs/images/hero.png ($(du -h docs/images/hero.png | cut -f1))"
