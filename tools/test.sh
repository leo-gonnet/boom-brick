#!/usr/bin/env bash
# Usage: tools/test.sh   (env PORT=N is passed to the smoke tests; exit code 0 = everything passed)
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
export PORT="${PORT:-24680}"

godot --headless --path "$root/game" --import >/dev/null 2>&1
(cd "$root/game" && godot --headless -s tests/run_tests.gd)
"$root/tools/net_smoke_test.sh"
"$root/tools/match_smoke_test.sh" 2 2
echo "ALL TESTS PASSED"
