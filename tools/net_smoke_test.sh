#!/usr/bin/env bash
# Usage: tools/net_smoke_test.sh   (env PORT=N: game port N, discovery N+1; exit code 0 = all PASS)
set -u

PORT="${PORT:-24680}"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GAME="$ROOT/game"
LOGS="$(mktemp -d)"
FAILS=0
PIDS=()

run_godot() {  # [SCALE=time scale LIMIT=seconds] run_godot <log name> <user args...>
	local log="$LOGS/$1.log"
	shift
	timeout "${LIMIT:-240}" godot --headless --time-scale "${SCALE:-1}" --path "$GAME" -- --port="$PORT" "$@" >"$log" 2>&1 &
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

SCALE=3 LIMIT=360 run_godot host --auto-host --name=Hosty --no-bots --auto-start=2 --bot --target-score=1 --quit-after-results
check "host is hosting" host "[Net] hosting on port $PORT" 15

run_godot badver --auto-join=127.0.0.1 --name=Badver --fake-version=9.9.9
check "version mismatch refused" badver "[Main] message: Can't join: different game version"
check "refused client back on menu" badver "[Main] screen: menu"

SCALE=3 LIMIT=360 run_godot client --auto-discover --name=Clienty --bot
check "discovery finds the host" client "[Join] discovered 'Hosty's game'"
check "client joins the lobby" client "[Main] screen: lobby"
check "host sees the client" host "'Clienty' joined"
check "host switches to the match" host "[Main] screen: match"
check "client switches to the match" client "[Main] screen: match"

run_godot late --auto-join=127.0.0.1 --name=Latey
check "join during match refused" late "[Main] message: A match is in progress"

check "host shows results" host "rows=2" 300
check "client shows results" client "rows=2" 15

check "client told the host left" client "[Main] message: The host left the game." 15

run_godot nohost --auto-join=127.0.0.1 --name=Lonely
check "join without host times out" nohost "[Main] message: No answer from 127.0.0.1" 12

run_godot host2 --auto-host --name=Hosty
check "second host is hosting" host2 "[Net] hosting on port $PORT" 15
for name in Anna Bobby; do
	run_godot "full_$name" --auto-join=127.0.0.1 --name="$name"
	check "$name joins" "full_$name" "[Main] screen: lobby"
done
run_godot full_Cleo --auto-join=127.0.0.1 --name=Cleo --leave-after=15
check "Cleo joins" full_Cleo "[Main] screen: lobby"
run_godot full_extra --auto-join=127.0.0.1 --name=Extra
check "fifth player refused" full_extra "[Main] message: The game is full"
check "Cleo leaves" full_Cleo "[Net] leaving" 25
check "host sees Cleo leave" host2 "' left"

if grep -lE 'SCRIPT ERROR|^ERROR' "$LOGS"/*.log >/dev/null 2>&1; then
	echo "FAIL: errors in $(grep -lE 'SCRIPT ERROR|^ERROR' "$LOGS"/*.log | xargs -n1 basename)"
	FAILS=$((FAILS + 1))
else
	echo "PASS: no errors"
fi

if ((FAILS == 0)); then
	echo "ALL PASS"
	exit 0
fi
echo "$FAILS FAILED"
exit 1
