#!/usr/bin/env bash
# Usage: tools/match_smoke_test.sh [clients=2] [target score=2]   (env ITEM=kind; MAP=name plays only that map;
#   ROUND=seconds before sudden death, default the 20 s fast round; MAX_ROUNDS=N ends the match after round N,
#   the leader wins or it is a draw; exit code 0 = all PASS)
# Ports: a free block N (PORT=N only from tools/test.sh): game port N, discovery N+1.
# With 0 clients it is single player and runs as fast as the CPU allows (--fixed-fps, --sim-clock).
set -u

ITEM="${ITEM:-blowgun}"

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GAME="$ROOT/game"
LOGS="$(mktemp -d)"
source "$ROOT/tools/free_port.sh"
[[ -n "${PORT:-}" ]] || free_port
# Own user folder: settings and session files are not shared with other runs or the real game.
export XDG_DATA_HOME="$LOGS/user_data"
CLIENTS="${1:-2}"
TARGET="${2:-2}"
TIME_SCALE="${TIME_SCALE:-3}"
ROUND="${ROUND:-}"
MATCH_TIMEOUT=$((90 * (TARGET + 2)))  # tied rounds add rounds
FAILS=0
PIDS=()

# Several processes must share the wall clock; a single player match needs no wall clock at all.
CLOCK=(--time-scale "$TIME_SCALE")
SIM=()
if [[ "$CLIENTS" -eq 0 ]]; then
	CLOCK=(--fixed-fps 60)
	SIM=(--sim-clock)
fi
[[ -z "$ROUND" ]] || SIM+=(--sudden-death="$ROUND")
MAX_ROUNDS="${MAX_ROUNDS:-}"
[[ -z "$MAX_ROUNDS" ]] || SIM+=(--max-rounds="$MAX_ROUNDS")
MAP="${MAP:-}"
[[ -z "$MAP" ]] || SIM+=(--map="$MAP")

run_godot() {  # run_godot <log name> <user args...>
	local log="$LOGS/$1.log"
	shift
	timeout "$MATCH_TIMEOUT" godot --headless "${CLOCK[@]}" --path "$GAME" -- --port="$PORT" "$@" >"$log" 2>&1 &
	PIDS+=($!)
}

cleanup() {
	for pid in "${PIDS[@]}"; do kill "$pid" 2>/dev/null; done
	wait 2>/dev/null
}
trap cleanup EXIT
trap "exit 130" INT TERM

wait_for() {  # wait_for <log name> <fixed text> <seconds>
	local deadline=$((SECONDS + $3))
	while ((SECONDS < deadline)); do
		grep -qF -- "$2" "$LOGS/$1.log" 2>/dev/null && return 0
		sleep 0.1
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
# With no clients the host plays alone: a multiplayer match needs 2 humans, so host solo.
SOLO=()
[[ "$CLIENTS" -gt 0 ]] || SOLO=(--solo)
HOST_ARGS=(--auto-host "${SOLO[@]}" --name=Hosty --auto-start=$((CLIENTS + 1)) --bot --fast-rounds "${SIM[@]}"
	--target-score="$TARGET" --give-item="$ITEM" --quit-after-results)
run_godot host "${HOST_ARGS[@]}"
check "host is hosting" host "[Net] hosting on port $PORT"
for index in $(seq 1 "$CLIENTS"); do
	# Clients stay open and the script closes them: when several clients quit at the same instant, the
	# host's ENet can log an error while it tells one leaver about the other.
	run_godot "client$index" --auto-join=127.0.0.1 --name="Bot$index" --bot --fast-rounds
	PEERS+=("client$index")
done
for peer in "${PEERS[@]}"; do
	check "$peer enters the match" "$peer" "[Main] screen: match"
done

for peer in "${PEERS[@]}"; do
	check "$peer reaches the results" "$peer" "[Results] winner=" "$MATCH_TIMEOUT"
done
# The host quits on its own after the results; once it has, every log line it writes is there.
wait "${PIDS[0]}" 2>/dev/null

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
# With clients one bot often lives a few seconds without bombing; the single player run checks bombs.
if ((CLIENTS == 0)); then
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

host_rounds="$(grep -o 'round [0-9]* over winner=-\?[0-9]* winners=\[[^]]*\]' "$LOGS/host.log")"
seed="$(grep -oE '\[Match\] seed=[0-9]+' "$LOGS/host.log" | head -n 1 | grep -oE '[0-9]+$')"
echo "Seed: $seed"
# Every host flag changes the match: the replay needs all of them, not only the seed.
if [[ "$CLIENTS" -eq 0 && -n "$seed" ]]; then
	echo "Replay: godot --headless ${CLOCK[*]} --path game -- --port=$PORT ${HOST_ARGS[*]} --seed=$seed"
fi
echo "Rounds: $(grep -o 'round [0-9]* over winner=-\?[0-9]* .*' "$LOGS/host.log" | sed 's/scores=.*after/after/' | tr '\n' ';')"
for peer in "${PEERS[@]:1}"; do
	if [[ "$(grep -o 'round [0-9]* over winner=-\?[0-9]* winners=\[[^]]*\]' "$LOGS/$peer.log")" == "$host_rounds" ]]; then
		pass "$peer saw the same $(echo "$host_rounds" | wc -l) round results"
	else
		fail "$peer round results differ from the host's"
	fi
done
winner_id="$(grep -o 'match over winner=-\?[0-9]*' "$LOGS/host.log" | grep -o -- '-\?[0-9]*$')"
final_scores="$(grep -o 'scores={[^}]*}' "$LOGS/host.log" | tail -n 1)"
wins="$(echo "$final_scores" | grep -oE -- "[{ ]$winner_id: [0-9]+" | grep -oE '[0-9]+$')"
round_count="$(grep -c 'round [0-9]* over' "$LOGS/host.log")"
if [[ -n "$winner_id" && "$winner_id" != 0 && "${wins:-0}" -ge "$TARGET" ]]; then
	pass "winner $winner_id scored $wins points (target $TARGET)"
elif [[ -n "$MAX_ROUNDS" && -n "$winner_id" && "$round_count" -eq "$MAX_ROUNDS" ]]; then
	pass "match ended after the last allowed round $MAX_ROUNDS (winner '$winner_id', 0 = draw)"
else
	fail "no valid match winner (winner '$winner_id', $wins wins)"
fi

host_result="$(grep -o '\[Results\] winner=.*' "$LOGS/host.log")"
for peer in "${PEERS[@]}"; do
	result="$(grep -o '\[Results\] winner=.*' "$LOGS/$peer.log")"
	if [[ -n "$result" && "$result" == "$host_result" && ("$result" != "[Results] winner= "* || "$winner_id" == 0) ]]; then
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
