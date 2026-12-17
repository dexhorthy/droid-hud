#!/usr/bin/env bash
# Blocks commits that contain credentials.
#   scripts/check-secrets.sh          scan the staged diff (used by the pre-commit hook)
#   scripts/check-secrets.sh --all    scan every tracked file (used by CI)
set -euo pipefail

patterns=(
  'fk-[A-Za-z0-9_-]{20,}'                                   # Factory API keys
  '[Bb]earer [A-Za-z0-9._~+/-]{24,}'                        # bearer tokens
  '(api[_-]?key|apikey|secret|token)["'"'"']?[[:space:]]*[:=][[:space:]]*["'"'"'][A-Za-z0-9._-]{16,}["'"'"']'
  'gh[pousr]_[A-Za-z0-9]{30,}'                              # GitHub tokens
  'github_pat_[A-Za-z0-9_]{30,}'
  'AKIA[0-9A-Z]{16}'                                        # AWS access keys
  'sk-[A-Za-z0-9]{32,}'                                     # OpenAI-style keys
  'xox[baprs]-[A-Za-z0-9-]{10,}'                            # Slack tokens
  '-----BEGIN [A-Z ]*PRIVATE KEY-----'
)
regex=$(IFS='|'; echo "${patterns[*]}" | sed -E 's/ +#[^|]*//g')

cd "$(git rev-parse --show-toplevel)"
self="scripts/check-secrets.sh"

if [[ "${1:-}" == "--all" ]]; then
  hits=$(git ls-files -z | grep -zv "^${self}$" | xargs -0 grep -nIE "$regex" -- 2>/dev/null || true)
else
  hits=$(git diff --cached -U0 --no-color -- . ":(exclude)${self}" | grep -E '^\+' | grep -vE '^\+\+\+' | grep -nE "$regex" || true)
fi

# Placeholders in docs and tests are fine.
hits=$(printf '%s\n' "$hits" | grep -vE 'fk-(xxxx|your|example|abcdefghijklmnop|ab…)|test-key|demo-key|<your' | sed '/^$/d' || true)

if [[ -n "$hits" ]]; then
  echo "✗ Possible credentials found. Remove them before committing:" >&2
  printf '%s\n' "$hits" | sed -E 's/(fk-|Bearer |gh[pousr]_|sk-)[A-Za-z0-9._-]{4}[A-Za-z0-9._-]*/\1****REDACTED/g' >&2
  exit 1
fi
echo "✓ No credentials found."
