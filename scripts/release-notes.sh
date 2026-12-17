#!/usr/bin/env bash
# Prints the CHANGELOG.md section for a version, for use as GitHub release notes.
#   scripts/release-notes.sh 0.2.0
# Exits 1 if CHANGELOG.md has no "## [0.2.0]" section.
set -euo pipefail
cd "$(dirname "$0")/.."

version="${1:?usage: release-notes.sh <version>}"
version="${version#v}"
notes=$(awk -v v="$version" '
  /^## \[/ { if (found) exit; if (index($0, "## [" v "]") == 1) { found = 1; next } }
  found { print }
' CHANGELOG.md)
# Trim leading and trailing blank lines.
notes=$(printf '%s\n' "$notes" | sed -e '/./,$!d' | sed -e ':a' -e '/^\n*$/{$d;N;ba' -e '}')
if [[ -z "$notes" ]]; then
  echo "✗ CHANGELOG.md has no section for [$version]." >&2
  exit 1
fi
printf '%s\n' "$notes"
