#!/usr/bin/env bash
# Match smoke test: a headless host and 0-3 headless clients, all driven by --bot,
# play a full match to the Results screen; every free slot is a lobby bot (simulated
# by the host). Checks the arena sync, bombs, explosions, deaths, round count and the
# final winner on every peer.
# With 0 clients: the host plays alone against 3 lobby bots.
# --fast-rounds only shortens the countdown, banners and scoreboard; gameplay timing is
# unchanged, except that the match runs TIME_SCALE times faster (default 3).
# Usage: tools/match_smoke_test.sh [clients=2] [target score=2]   (exit code 0 = all PASS)
set -u

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GAME="$ROOT/game"
LOGS="$(mktemp -d)"
CLIENTS="${1:-2}"
TARGET="${2:-2}"
TIME_SCALE="${TIME_SCALE:-3}"
MATCH_TIMEOUT=$((90 + 90 * TARGET))
FAILS=0
PIDS=()

run_godot() {  # run_godot <log name> <user args...>
	local log="$LOGS/$1.log"
	shift
	timeout "$MATCH_TIMEOUT" godot --headless --time-scale "$TIME_SCALE" --path "$GAME" -- "$@" >"$log" 2>&1 &
	PIDS+=($!)
}

cleanup() {
	for pid in "${PIDS[@]}"; do kill "$pid" 2>/dev/null; done
	wait 2>/dev/null
}
trap cleanup EXIT

wait_for() {  # wait_for <log name> <fixed text> <seconds>
	local deadline=$((SECONDS + $3))
	while ((SECONDS < deadline)); do
		grep -qF -- "$2" "$LOGS/$1.log" 2>/dev/null && return 0
		sleep 0.5
	done
	return 1
}

pass() { echo "PASS: $1"; }
fail() { echo "FAIL: $1"; FAILS=$((FAILS + 1)); }

check() {  # check <description> <log name> <fixed text> [seconds]
	if wait_for "$2" "$3" "${4:-15}"; then pass "$1"; else fail "$1 (no '$3' in $2.log)"; fi
}

echo "Logs: $LOGS ($CLIENTS clients, target score $TARGET)"
PEERS=(host)
run_godot host --auto-host --name=Hosty --auto-start=$((CLIENTS + 1)) --bot --fast-rounds \
	--target-score="$TARGET" --quit-after-results
check "host is hosting" host "[Net] hosting on port 24680"
for index in $(seq 1 "$CLIENTS"); do
	run_godot "client$index" --auto-join=127.0.0.1 --name="Bot$index" --bot --fast-rounds --quit-after-results
	PEERS+=("client$index")
done
for peer in "${PEERS[@]}"; do
	check "$peer enters the match" "$peer" "[Main] screen: match"
done

# The whole match: every peer must reach the Results screen.
for peer in "${PEERS[@]}"; do
	check "$peer reaches the results" "$peer" "[Results] winner=" "$MATCH_TIMEOUT"
done
sleep 2

# Same arena on every peer, every round.
host_grids="$(grep -o 'round [0-9]* grid hash=[0-9a-f]*' "$LOGS/host.log")"
if [[ -z "$host_grids" ]]; then
	fail "host generated arenas"
fi
for peer in "${PEERS[@]:1}"; do
	if [[ "$(grep -o 'round [0-9]* grid hash=[0-9a-f]*' "$LOGS/$peer.log")" == "$host_grids" ]]; then
		pass "$peer received the same arenas ($(echo "$host_grids" | wc -l) rounds)"
	else
		fail "$peer arenas differ from the host's"
	fi
done

if ((CLIENTS > 0)); then
	if grep -E '\[Match\] bomb placed .* owner=[0-9]+$' "$LOGS/host.log" | grep -qv 'owner=1$'; then
		pass "client bombs placed on the host"
	else
		fail "no client bomb placed on the host"
	fi
fi
BOTS=$((3 - CLIENTS))
if ((BOTS > 0)); then
	if grep -qE '\[Match\] bomb placed .* owner=-[1-4]$' "$LOGS/host.log"; then
		pass "lobby bots drop bombs ($BOTS bots)"
	else
		fail "no lobby bot bomb"
	fi
fi
if ((BOTS > 0)); then
	if grep -qE '\[Match\] item used kind=[0-9]+ owner=-[1-4]$' "$LOGS/host.log"; then
		pass "lobby bots use items ($(grep -cE '\[Match\] item used .* owner=-' "$LOGS/host.log") uses)"
	else
		fail "no lobby bot used an item"
	fi
fi
if grep -qE '\[Match\] explosion .* bricks=[1-9]' "$LOGS/host.log"; then
	pass "explosions destroy bricks ($(grep -c '\[Match\] explosion' "$LOGS/host.log") explosions)"
else
	fail "no explosion destroyed a brick"
fi
if grep -q '\[Match\] player -\?[0-9]* died' "$LOGS/host.log"; then
	pass "players die ($(grep -c '\[Match\] player -\?[0-9]* died' "$LOGS/host.log") deaths)"
else
	fail "nobody died"
fi

# Rounds: each peer saw the same round results, and the winner reached the target.
host_rounds="$(grep -o 'round [0-9]* over winner=-\?[0-9]*' "$LOGS/host.log")"
echo "Rounds: $(grep -o 'round [0-9]* over winner=-\?[0-9]* .*' "$LOGS/host.log" | sed 's/scores=.*after/after/' | tr '\n' ';')"
for peer in "${PEERS[@]:1}"; do
	if [[ "$(grep -o 'round [0-9]* over winner=-\?[0-9]*' "$LOGS/$peer.log")" == "$host_rounds" ]]; then
		pass "$peer saw the same $(echo "$host_rounds" | wc -l) round results"
	else
		fail "$peer round results differ from the host's"
	fi
done
winner_id="$(grep -o 'match over winner=-\?[0-9]*' "$LOGS/host.log" | grep -o -- '-\?[0-9]*$')"
wins="$(echo "$host_rounds" | grep -c "winner=$winner_id$")"
if [[ -n "$winner_id" && "$winner_id" != 0 && "$wins" -ge "$TARGET" ]]; then
	pass "winner $winner_id won $wins rounds (target $TARGET)"
else
	fail "no valid match winner (winner '$winner_id', $wins wins)"
fi

host_result="$(grep -o '\[Results\] winner=.*' "$LOGS/host.log")"
for peer in "${PEERS[@]}"; do
	result="$(grep -o '\[Results\] winner=.*' "$LOGS/$peer.log")"
	if [[ -n "$result" && "$result" == "$host_result" && "$result" != "[Results] winner= "* ]]; then
		pass "$peer shows the winner: ${result#\[Results\] }"
	else
		fail "$peer results '$result' differ from the host's '$host_result'"
	fi
done

if grep -lE 'SCRIPT ERROR|^ERROR|^WARNING' "$LOGS"/*.log >/dev/null 2>&1; then
	fail "errors or warnings in $(grep -lE 'SCRIPT ERROR|^ERROR|^WARNING' "$LOGS"/*.log | xargs -n1 basename)"
else
	pass "no script errors or warnings"
fi

if ((FAILS == 0)); then
	echo "ALL PASS"
	exit 0
fi
echo "$FAILS FAILED"
exit 1
