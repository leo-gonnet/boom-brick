#!/usr/bin/env bash
# Usage: tools/profile_match.sh [matches=4]
# Runs host-only matches (host + 3 bots, all bot-driven, as fast as the CPU allows: --fixed-fps 60 --sim-clock) in parallel and prints
# match.gd's physics frame cost while a round is playing. Matches are random: compare the mean.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/tools/free_port.sh"
free_port
LOGS="$(mktemp -d)"
export XDG_DATA_HOME="$LOGS/user_data"
for index in $(seq 1 "${1:-4}"); do
	timeout 600 godot --headless --fixed-fps 60 --path "$ROOT/game" -- --port=$((PORT + 2 * index)) \
		--auto-host --solo --sim-clock --auto-start=1 --bot --target-score=2 --quit-after-results --profile \
		>"$LOGS/$index.log" 2>&1 &
done
wait
if ! grep -hF "[Profile]" "$LOGS"/*.log; then
	echo "no profile output; logs in $LOGS" >&2
	exit 1
fi
grep -hF "[Profile]" "$LOGS"/*.log | awk '{sum += $5; n++} END {if (n) printf "MEAN physics frame avg %.1f us over %d matches\n", sum / n, n}'
