#!/usr/bin/env bash
# End-to-end CLI check over real HTTP: starts the mock Factory API, runs every read
# command against it, then fails if any request was undocumented.
#   Tests/tools/cli_smoke.sh [path/to/droidhud]
set -euo pipefail
cd "$(dirname "$0")/../.."
bin="${1:-.build/debug/droidhud}"
[[ -x "$bin" ]] || { echo "build droidhud first (swift build --product droidhud)" >&2; exit 2; }

tmp=$(mktemp -d)
python3 Tests/tools/mock_factory_server.py --port-file "$tmp/port" >"$tmp/server.log" 2>&1 &
server=$!
trap 'kill $server 2>/dev/null || true; rm -rf "$tmp"' EXIT
for _ in $(seq 50); do [[ -s "$tmp/port" ]] && break; sleep 0.1; done
base="http://127.0.0.1:$(cat "$tmp/port")"

export FACTORY_API_BASE_URL="$base" FACTORY_API_KEY="test-key-mock" XDG_CONFIG_HOME="$tmp/config" NO_COLOR=1
ws=00000000-0000-4000-8000-000000000004
fails=0
run() {
  if out=$("$bin" --no-color "$@" 2>&1); then
    printf '✓ %s\n' "$*"
  else
    printf '✗ %s\n%s\n' "$*" "$out"; fails=$((fails + 1))
  fi
}
run status
run status --json
run needs
run workstreams
run show "$ws"
run search hello
run automations
run computers
run stats
run export csv
run whoami
run doctor
run digest 24
run prs
run repos
run usage
run usage --json
run readiness
run wiki
run environments
run computer c-1
run automation a-1
run reply "$ws" ship it

violations=$(curl -fsS "$base/__violations")
if [[ "$violations" != '{"violations": []}' ]]; then echo "✗ undocumented requests: $violations"; fails=$((fails + 1)); fi
[[ $fails -eq 0 ]] && echo "All CLI commands passed against the mock API." || { echo "$fails failed"; exit 1; }
