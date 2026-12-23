#!/usr/bin/env bash
# Usage: tools/net_smoke_test.sh   (exit code 0 = all PASS)
# Ports: a free block N (PORT=N only from tools/test.sh); the groups use N, N+10, N+20, N+30, N+60 (discovery +1).
# Five independent groups run at the same time, each with its own host and port.
set -u

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GAME="$ROOT/game"
LOGS="$(mktemp -d)"
source "$ROOT/tools/free_port.sh"
[[ -n "${PORT:-}" ]] || free_port
BASE_PORT="$PORT"
# Own user folder: settings and session files are not shared with other runs or the real game.
export XDG_DATA_HOME="$LOGS/user_data"

run_godot() {  # [SCALE=time scale LIMIT=seconds] run_godot <log name> <user args...>
	local log="$LOGS/$1.log"
	shift
	timeout "${LIMIT:-120}" godot --headless --time-scale "${SCALE:-1}" --path "$GAME" -- --port="$PORT" "$@" >"$log" 2>&1 &
	PIDS+=($!)
}

cleanup() {
	for pid in "${PIDS[@]}"; do kill "$pid" 2>/dev/null; done
	wait 2>/dev/null
}

wait_for() {  # wait_for <log name> <fixed text> <seconds>
	local deadline=$((SECONDS + $3))
	while ((SECONDS < deadline)); do
		grep -qF -- "$2" "$LOGS/$1.log" 2>/dev/null && return 0
		sleep 0.1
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

# A full 1v1 match over the network: discovery, join, the host away, a late join held, results, host leaving.
# On Reef, with sudden death late enough that the first vents open: both phones must see them open.
group_match() {
	# One round is enough to reach the results (--max-rounds=1: ties and draws would add rounds).
	SCALE=3 LIMIT=120 run_godot host --auto-host --name=Hosty --auto-start=2 --bot --fast-rounds \
		--map=Reef --sudden-death=24 --max-rounds=1 --quit-after-results --fake-pause=0.3:2
	check "host is hosting" host "[Net] hosting on port $PORT" 15

	SCALE=3 LIMIT=120 run_godot client --auto-discover --name=Clienty --bot --fast-rounds
	check "discovery finds the host" client "[Join] discovered 'Hosty's game'"
	check "client joins the lobby" client "[Main] screen: lobby"
	check "host sees the client" host "'Clienty' joined"
	check "host switches to the match" host "[Main] screen: match"
	check "client switches to the match" client "[Main] screen: match"

	check "client freezes while the host is away" client "[Match] paused" 15
	check "client goes on when the host is back" client "[Match] resumed after" 15

	run_godot late --auto-join=127.0.0.1 --name=Latey
	check "join during the match is held" late "[Rejoin] Waiting for the next round"

	check "vents open on the host" host "[Match] vents open pair=0" 30
	check "vents open on the client" client "[Match] vents open pair=0"
	check "host shows results" host "rows=4" 90
	check "client shows results" client "rows=4" 15
	check "held join enters the lobby after the match" late "[Main] screen: lobby" 15
	check "client told the host left" client "[Main] message: The host left the game." 15
}

# A 3-player match: one phone is paused (autopilot plays its seat), another is killed and comes back
# during a held round break.
group_rejoin() {
	SCALE=3 LIMIT=120 run_godot rhost --auto-host --name=Hosty --auto-start=3 --bot --fast-rounds \
		--sudden-death=3 --max-rounds=2 --quit-after-results
	check "rejoin host is hosting" rhost "[Net] hosting on port $PORT" 15
	# Ally also holds the first round break for 2 s (any player may hold it).
	SCALE=3 LIMIT=120 run_godot ally --auto-join=127.0.0.1 --name=Ally --bot --fast-rounds --fake-pause=0.3:2 \
		--hold-break=2
	SCALE=3 LIMIT=120 run_godot bobby --auto-join=127.0.0.1 --name=Bobby --bot --fast-rounds
	local bobby_pid=${PIDS[-1]}
	check "Bobby plays round 1" bobby "[Match] round 1 grid"

	# Right away, so Bobby comes back while round 1 still runs, even on a busy machine.
	# Like Android killing the app: no goodbye (the game process, not its timeout wrapper).
	pkill -9 -P "$bobby_pid" 2>/dev/null
	# Same name, so the same test token: the host knows this phone.
	SCALE=3 LIMIT=120 run_godot bobby2 --auto-join=127.0.0.1 --name=Bobby --bot --fast-rounds
	check "host keeps Bobby's seat" rhost "'Bobby' dropped, seat kept"
	check "Bobby waits for the next round" bobby2 "[Net] waiting for the next round"

	check "host sees Ally away" rhost "'Ally' is away"
	check "autopilot plays Ally's seat" rhost "[Match] autopilot on for"
	check "host sees Ally back" rhost "'Ally' is back"
	check "Ally's phone takes over again" rhost "[Match] autopilot off for"
	check "host gives Bobby his seat back" rhost "'Bobby' is back in seat" 30
	check "Ally holds the round break" rhost "[Match] round break held by" 30
	check "Bobby sees the round break, not an empty screen" bobby2 "[Match] joined at the round break" 30
	check "Ally lets the next round start" rhost "[Match] round break released by" 30
	check "Bobby plays again" bobby2 "grid hash=" 30
	check "rejoin host shows results" rhost "rows=4" 60
	check "Bobby shows results" bobby2 "rows=4" 15
}

# Lobby rules: wrong version refused, four players fill the game, a fifth is refused, a leaver is seen.
group_lobby() {
	run_godot host2 --auto-host --name=Hosty
	check "second host is hosting" host2 "[Net] hosting on port $PORT" 15

	run_godot badver --auto-join=127.0.0.1 --name=Badver --fake-version=9.9.9
	check "version mismatch refused" badver "[Main] message: Can't join: different game version"
	check "refused client back on menu" badver "[Main] screen: menu"

	for name in Anna Bobby; do
		run_godot "full_$name" --auto-join=127.0.0.1 --name="$name"
		check "$name joins" "full_$name" "[Main] screen: lobby"
	done
	run_godot full_Cleo --auto-join=127.0.0.1 --name=Cleo --leave-after=5
	check "Cleo joins" full_Cleo "[Main] screen: lobby"
	run_godot full_extra --auto-join=127.0.0.1 --name=Extra
	check "fifth player refused" full_extra "[Main] message: The game is full"
	check "Cleo leaves" full_Cleo "[Net] leaving" 15
	check "host sees Cleo leave" host2 "' left"
}

# Nobody answers: the client gives up and says so.
group_no_host() {
	run_godot nohost --auto-join=127.0.0.1 --name=Lonely --connect-timeout=1
	check "join without host times out" nohost "[Main] message: No answer from 127.0.0.1" 10
}

# The host's own network fails (ENet closes its server): it ends the game, it does not try to reconnect.
group_host_lost() {
	run_godot lost --auto-host --name=Hosty --lose-network-after=2
	check "host loses its network" lost "[Net] lost the network, game closed" 10
	check "host told the game closed" lost "[Main] message: The network connection was lost" 5
}

run_group() {  # run_group <name> <port offset>: prints its checks, exit code = its failures
	PORT=$((BASE_PORT + $2))
	FAILS=0
	PIDS=()
	trap cleanup EXIT
	trap "exit 130" TERM
	"group_$1"
	exit "$FAILS"
}

GROUP_PIDS=()
# Ctrl-C or a kill stops every group and its game copies (background jobs ignore Ctrl-C on their own).
stop_groups() {
	for pid in "${GROUP_PIDS[@]}"; do pkill -TERM -P "$pid" 2>/dev/null; kill "$pid" 2>/dev/null; done
}
trap 'stop_groups; exit 130' INT TERM

echo "Logs: $LOGS"
GROUPS_RUN=(match:0 lobby:10 no_host:20 rejoin:30 host_lost:60)
for entry in "${GROUPS_RUN[@]}"; do
	(run_group "${entry%%:*}" "${entry##*:}") >"$LOGS/group_${entry%%:*}.out" 2>&1 &
	GROUP_PIDS+=($!)
done
FAILS=0
for index in "${!GROUP_PIDS[@]}"; do
	wait "${GROUP_PIDS[$index]}"
	FAILS=$((FAILS + $?))
	cat "$LOGS/group_${GROUPS_RUN[$index]%%:*}.out"
done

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
