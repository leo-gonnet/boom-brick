#!/usr/bin/env bash
# Network smoke test: runs a headless host and headless clients on this machine and
# checks the lobby / discovery / match / results flow plus the join refusals.
# Usage: tools/net_smoke_test.sh   (exit code 0 = all PASS)
set -u

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GAME="$ROOT/game"
LOGS="$(mktemp -d)"
FAILS=0
PIDS=()

run_godot() {  # run_godot <log name> <user args...>
	local log="$LOGS/$1.log"
	shift
	timeout 240 godot --headless --path "$GAME" -- "$@" >"$log" 2>&1 &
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
		sleep 0.2
	done
	return 1
}

check() {  # check <description> <log name> <fixed text> [seconds]
	if wait_for "$2" "$3" "${4:-10}"; then
		echo "PASS: $1"
	else
		echo "FAIL: $1 (no '$3' in $2.log)"
		FAILS=$((FAILS + 1))
	fi
}

echo "Logs: $LOGS"

# Host: starts the match at 2 players; both play as bots until one scores a point,
# then the host quits 1 s after results.
run_godot host --auto-host --name=Hosty --no-bots --auto-start=2 --bot --target-score=1 --quit-after-results
check "host is hosting" host "[Net] hosting on port 24680" 15

# Wrong version: must be refused with a readable reason and be back on the menu.
run_godot badver --auto-join=127.0.0.1 --name=Badver --fake-version=9.9.9
check "version mismatch refused" badver "[Main] message: Version mismatch"
check "refused client back on menu" badver "[Main] screen: menu"

# Real client: finds the host through LAN discovery, then joins.
run_godot client --auto-discover --name=Clienty --bot
check "discovery finds the host" client "[Join] discovered 'Hosty's game'"
check "client joins the lobby" client "[Main] screen: lobby"
check "host sees the client" host "'Clienty' joined"
check "host switches to the match" host "[Main] screen: match"
check "client switches to the match" client "[Main] screen: match"

# Late joiner while the match runs: refused.
run_godot late --auto-join=127.0.0.1 --name=Latey
check "join during match refused" late "[Main] message: A match is in progress"

check "host shows results" host "rows=2" 200
check "client shows results" client "rows=2" 15

# Host quits after results: the client must be sent back to the menu.
check "client told the host left" client "[Main] message: The host left the game." 15

# No host any more: a join must time out with a readable message.
run_godot nohost --auto-join=127.0.0.1 --name=Lonely
check "join without host times out" nohost "[Main] message: No answer from 127.0.0.1" 12

# Full game: a second host takes 3 clients, the 5th player is refused.
run_godot host2 --auto-host --name=Hosty
check "second host is hosting" host2 "[Net] hosting on port 24680" 15
for name in Anna Bobby; do
	run_godot "full_$name" --auto-join=127.0.0.1 --name="$name"
	check "$name joins" "full_$name" "[Main] screen: lobby"
done
run_godot full_Cleo --auto-join=127.0.0.1 --name=Cleo --leave-after=4
check "Cleo joins" full_Cleo "[Main] screen: lobby"
run_godot full_extra --auto-join=127.0.0.1 --name=Extra
check "fifth player refused" full_extra "[Main] message: The game is full"
check "Cleo leaves" full_Cleo "[Net] leaving"
check "host sees Cleo leave" host2 "' left"

if grep -l "SCRIPT ERROR" "$LOGS"/*.log >/dev/null 2>&1; then
	echo "FAIL: script errors in $(grep -l "SCRIPT ERROR" "$LOGS"/*.log | xargs -n1 basename)"
	FAILS=$((FAILS + 1))
else
	echo "PASS: no script errors"
fi

if ((FAILS == 0)); then
	echo "ALL PASS"
	exit 0
fi
echo "$FAILS FAILED"
exit 1
