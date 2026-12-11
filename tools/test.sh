#!/usr/bin/env bash
# Usage: tools/test.sh   (env PORT=N: base port for the smoke tests; exit code 0 = everything passed)
# Import, then unit tests and smoke tests all at the same time on separate ports (what CI runs).
set -euo pipefail
root="$(cd "$(dirname "$0")/.." && pwd)"
port="${PORT:-24680}"
# Time budget (AGENTS.md): over BUDGET seconds prints a warning, over LIMIT seconds fails the run.
BUDGET=30
LIMIT=60
SECONDS=0

check_time() {  # prints the run time; returns 1 when over LIMIT
	echo "Test time: ${SECONDS} s (budget ${BUDGET} s, limit ${LIMIT} s)"
	if ((SECONDS > LIMIT)); then
		echo "########################################################################"
		echo "FAIL: tests took ${SECONDS} s, over the ${LIMIT} s limit."
		echo "Find what got slower and fix it before merging (see AGENTS.md)."
		echo "########################################################################"
		return 1
	elif ((SECONDS > BUDGET)); then
		echo "########################################################################"
		echo "WARNING: tests took ${SECONDS} s, over the ${BUDGET} s budget."
		echo "Find what got slower and fix it, or ask a human (see AGENTS.md)."
		echo "########################################################################"
	fi
}

import_log="$(mktemp)"
if ! godot --headless --path "$root/game" --import >"$import_log" 2>&1; then
	echo "Godot import failed (log: $import_log); last lines:" >&2
	tail -n 20 "$import_log" >&2
	exit 1
fi
# Unit tests and smoke tests all run at the same time; each smoke test has its own ports
# (the network test uses its port +0, +10, +20, +30 and +60).
out="$(mktemp -d)"
# Ctrl-C or a kill stops every running test (background jobs ignore Ctrl-C on their own).
stop_tests() {
	for pid in $(jobs -p); do pkill -TERM -P "$pid" 2>/dev/null; kill -TERM "$pid" 2>/dev/null; done
	wait 2>/dev/null
	rm -rf "$out"
}
trap 'stop_tests; exit 130' INT TERM
(cd "$root/game" && godot --headless -s tests/run_tests.gd) >"$out/unit.txt" 2>&1 & unit_pid=$!
PORT=$port "$root/tools/net_smoke_test.sh" >"$out/net.txt" 2>&1 & net_pid=$!
PORT=$((port + 40)) ROUND=5 MAX_ROUNDS=2 "$root/tools/match_smoke_test.sh" 2 2 >"$out/match.txt" 2>&1 & match_pid=$!
PORT=$((port + 50)) MAX_ROUNDS=6 "$root/tools/match_smoke_test.sh" 0 2 >"$out/solo.txt" 2>&1 & solo_pid=$!
failed=0
for test in unit:$unit_pid net:$net_pid match:$match_pid solo:$solo_pid; do
	name="${test%%:*}"
	if wait "${test##*:}"; then status="passed"; else status="FAILED"; failed=1; fi
	echo "== $name tests $status"
	if [[ "$name" == unit && "$status" == passed ]]; then
		tail -n 1 "$out/$name.txt"
	else
		cat "$out/$name.txt"
	fi
done
if ((failed)); then
	check_time || true
	echo "SOME TESTS FAILED"
	exit 1
fi
rm -rf "$out" "$import_log"
if ! check_time; then
	echo "SOME TESTS FAILED"
	exit 1
fi
echo "ALL TESTS PASSED"
