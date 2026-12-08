#!/usr/bin/env bash
# Usage: tools/test.sh   (env PORT=N is passed to the smoke tests; exit code 0 = everything passed)
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
export PORT="${PORT:-24680}"

import_log="$(mktemp)"
if ! godot --headless --path "$root/game" --import >"$import_log" 2>&1; then
	echo "Godot import failed (log: $import_log); last lines:" >&2
	tail -n 20 "$import_log" >&2
	exit 1
fi
(cd "$root/game" && godot --headless -s tests/run_tests.gd)
"$root/tools/net_smoke_test.sh"
"$root/tools/match_smoke_test.sh" 2 2
echo "ALL TESTS PASSED"
