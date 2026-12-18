#!/usr/bin/env bash
# Usage: tools/profile_match.sh [matches=4]   (env MAP=name plays only that map; BOT_LEVEL=0|1|2 sets the lobby bots'
#   level, default Normal)
# Runs host-only matches (host and lobby bots, all bot-driven, as fast as the CPU allows: --fixed-fps 60 --sim-clock) in parallel and prints
# match.gd's physics frame cost while a round is playing, and how the lobby bots died. Matches are random: compare the mean.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
source "$ROOT/tools/free_port.sh"
free_port
LOGS="$(mktemp -d)"
export XDG_DATA_HOME="$LOGS/user_data"
EXTRA=()
[[ -z "${MAP:-}" ]] || EXTRA+=(--map="$MAP")
[[ -z "${BOT_LEVEL:-}" ]] || EXTRA+=(--bot-level="$BOT_LEVEL")
for index in $(seq 1 "${1:-4}"); do
	timeout 600 godot --headless --fixed-fps 60 --path "$ROOT/game" -- --port=$((PORT + 2 * index)) \
		--auto-host --solo --sim-clock --auto-start=1 --bot --target-score=2 --quit-after-results --profile "${EXTRA[@]}" \
		>"$LOGS/$index.log" 2>&1 &
done
wait
if ! grep -hF "[Profile]" "$LOGS"/*.log; then
	echo "no profile output; logs in $LOGS" >&2
	exit 1
fi
grep -hF "[Profile]" "$LOGS"/*.log | awk '{sum += $5; n++} END {if (n) printf "MEAN physics frame avg %.1f us over %d matches\n", sum / n, n}'
rounds="$(cat "$LOGS"/*.log | grep -c '\[Match\] round [0-9]* over' || true)"
bombs="$(cat "$LOGS"/*.log | grep -cE '\[Match\] bomb placed .* owner=-[0-9]+$' || true)"
bots="$(cat "$LOGS"/*.log | grep -oE '\[Match\] bomb placed .* owner=-[0-9]+$' | grep -oE '[0-9]+$' | sort -u | wc -l)"
echo "lobby bot bombs: $bombs in $rounds rounds ($bots lobby bots)"
# Lobby bots have negative ids; the log gives MatchRecord.Cause values, named here in enum order.
causes="$(sed -n 's/^enum Cause { \(.*\) }$/\1/p' "$ROOT/game/rules/match_record.gd" | tr -d ',')"
cat "$LOGS"/*.log | grep -oE '\[Match\] player -[0-9]+ died .* cause=[0-9]+' | grep -oE '[0-9]+$' | sort | uniq -c \
	| awk -v bot_rounds=$((bots * rounds)) -v causes="$causes" 'BEGIN {split(causes, name, " ")}
		{printf "lobby bot deaths %s: %d (%.1f%% of %d bot rounds)\n", name[$2 + 1], $1, 100 * $1 / bot_rounds,
			bot_rounds}' \
	|| true
