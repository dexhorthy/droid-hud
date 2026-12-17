#!/usr/bin/env bash
# Points git at the repo's hooks (secret scanning before every commit).
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
git config core.hooksPath .githooks
chmod +x .githooks/* scripts/*.sh
echo "Hooks installed (core.hooksPath=.githooks)."
