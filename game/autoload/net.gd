extends Node

signal joined()
signal join_failed(reason: String)
signal left()
signal host_left()
signal players_changed()
signal player_joined(peer_id: int)
signal player_left(peer_id: int)
signal match_started()
signal match_ended()
## The host holds this join until the next round (or until the match ends).
signal join_waiting()
## The host went silent during a match: this client tries to join again (see RECONNECT_WINDOW_MS).
signal reconnecting()
signal player_away_changed(peer_id: int, away: bool)
## Host only: a phone came back to its seat under a new peer id.
signal player_rekeyed(old_id: int, new_id: int)
## Clients: the host's app was paused (away) or came back after paused_ms.
signal host_away_changed(away: bool, paused_ms: int)
signal app_paused()
signal app_resumed(paused_ms: int)

enum State { OFFLINE, CONNECTING, ONLINE }

const PORT := 24680
const MAX_PLAYERS := 4
const SLOT_NONE := -1
const SLOT_CYCLE: Array[int] = [BotBrain.Level.EASY, BotBrain.Level.NORMAL,
		BotBrain.Level.HARD, SLOT_NONE]
const HOST_ID := 1
const CONNECT_TIMEOUT := 5.0
const ENET_MAX_CLIENTS := MAX_PLAYERS + 4
## A silent peer is dropped after this long; a peer that said it is away (app paused) after AWAY_TIMEOUT_MS.
const PEER_TIMEOUT_MS := 10000
const AWAY_TIMEOUT_MS := 120000
const AUTH_OK := "OK"
## Let in while a match runs: the client goes straight to the match screen.
const AUTH_OK_MATCH := "OK_MATCH"
## Held until the next round; the client waits.
const AUTH_WAIT := "WAIT"
## How long a held join may wait: the rest of a round, plus a host away for AWAY_TIMEOUT_MS.
const HELD_JOIN_TIMEOUT := 600.0
const RECONNECT_WINDOW_MS := 120000
const RECONNECT_RETRY := 2.0
## A client that leaves keeps its old connection this long at most, until the host has seen _rpc_leaving.
const LEAVE_LINGER_MS := 1000
const AUTH_REFUSED_PREFIX := "REFUSED:"
const MATCH_STARTED_REFUSAL := "A match is in progress. Try again when it ends."
const MATCH_FULL_REFUSAL := "A match is in progress and every seat is taken."
const SOLO_REFUSAL := "This is a single player game."
## A multiplayer match needs this many humans; bots fill the other slots.
const MIN_MULTIPLAYER_HUMANS := 2
const LOOPBACK := "127.0.0.1"
const PLAYER_COLORS: Array[Color] = [
	Color(0.91, 0.26, 0.22),
	Color(0.22, 0.52, 0.93),
	Color(0.30, 0.78, 0.31),
	Color(0.98, 0.82, 0.18),
]
## A bot's name, by colour slot.
const BOT_NAMES: Array[String] = ["Chili", "Splash", "Kiwi", "Banana"]
## Written by tools/build.sh from git; absent when running from the editor or tests.
const VERSION_PATH := "res://version.txt"
const DEV_VERSION := "dev"

var players: Dictionary[int, Dictionary] = {}
var match_running: bool = false
var discoverable: bool = false
## Single player: hidden from the network, refuses joins, starts with one human.
var solo: bool = false
var last_results: Dictionary = {}
var game_version: String = _read_version()
## Clients: the host's app is paused.
var host_away := false
## Host, set by the match between two rounds: a join during the match is let in at once, not held.
var admit_now := false
## Lobby match settings: the host picks them, clients get them with the player list. Never saved:
## each new game starts with the defaults.
var target_score: int = Tuning.DEFAULT_TARGET_SCORE
var map_kinds: Array[int] = MapGen.all_kinds()

var _state: State = State.OFFLINE
var _refusal := ""
var _local_name: String = ""
var _join_address: String = ""
## Host: joins not connected yet. peer id -> {name, token, seat (peer id or 0), held, late}.
var _pending_joins: Dictionary[int, Dictionary] = {}
## Host only, never sent: each human's seat token (Settings.player_token on their phone).
var _tokens: Dictionary[int, String] = {}
var _host_closing := false
var _late_join := false
var _held := false
## Clients: Time.get_ticks_msec() until which a lost connection is retried; 0 = not reconnecting.
var _reconnect_until := 0
var _app_paused_at := 0
var _connect_timer: Timer
## The connection of a leave, off the multiplayer API, polled until the other side closes it.
var _leaving_peer: ENetMultiplayerPeer
## Host leaving: its clients, until each has taken the goodbye and disconnected.
var _leaving_goodbyes: Array[ENetPacketPeer] = []
var _leaving_until := 0
var _slot_mode: Array[int] = [BotBrain.Level.NORMAL, BotBrain.Level.NORMAL,
		BotBrain.Level.NORMAL, BotBrain.Level.NORMAL]


func _ready() -> void:
	# Keeps networking timers running while a match is paused.
	process_mode = Node.PROCESS_MODE_ALWAYS
	set_process(false)
	_connect_timer = Timer.new()
	_connect_timer.one_shot = true
	_connect_timer.timeout.connect(_on_connect_timeout)
	add_child(_connect_timer)
	var scene_multiplayer := _scene_multiplayer()
	scene_multiplayer.auth_callback = _on_auth_data
	# The client's connect timer catches a host that never answers; a held join waits much longer.
	scene_multiplayer.auth_timeout = HELD_JOIN_TIMEOUT
	scene_multiplayer.peer_authenticating.connect(_on_peer_authenticating)
	scene_multiplayer.peer_authentication_failed.connect(_on_peer_authentication_failed)
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)


func _exit_tree() -> void:
	var goodbyes := _goodbye_peers()
	_announce_closing()
	_await_goodbyes(goodbyes)
	_close()
	_end_linger()


# The app is closing: no frame is left to linger in, so wait here (up to LEAVE_LINGER_MS) until the
# clients have the goodbye, or they would try to reconnect (see leave).
func _await_goodbyes(goodbyes: Array[ENetPacketPeer]) -> void:
	var enet := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if goodbyes.is_empty() or enet == null:
		return
	for peer: ENetPacketPeer in goodbyes:
		peer.peer_disconnect_later()
	var until := Time.get_ticks_msec() + LEAVE_LINGER_MS
	# Serve the connection itself, not the multiplayer peer: its events would run the game's
	# disconnect handlers (and their RPCs) while the app closes.
	while not _all_disconnected(goodbyes) and Time.get_ticks_msec() < until:
		enet.host.service(5)


# Polls a left connection until the other side closes it (it saw the goodbye) or LEAVE_LINGER_MS passes.
func _process(_delta: float) -> void:
	if _leaving_peer == null:
		set_process(false)
		return
	_leaving_peer.poll()
	var closed := _leaving_peer.get_connection_status() == MultiplayerPeer.CONNECTION_DISCONNECTED \
			or not _leaving_goodbyes.is_empty() and _goodbyes_done()
	if closed or Time.get_ticks_msec() >= _leaving_until:
		_end_linger()


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_PAUSED:
		on_app_paused()
	elif what == NOTIFICATION_APPLICATION_RESUMED:
		on_app_resumed()


## Android pauses the app (a call, the power button, another app): it sends nothing until it resumes.
## Tell the other side first, so it waits AWAY_TIMEOUT_MS instead of dropping this phone.
func on_app_paused() -> void:
	if _app_paused_at != 0:
		return
	_app_paused_at = Time.get_ticks_msec()
	_log("app paused")
	if _state == State.ONLINE and not solo:
		if is_host():
			for peer_id: int in multiplayer.get_peers():
				_set_peer_timeout(peer_id, AWAY_TIMEOUT_MS)
			_rpc_host_away.rpc(true, 0)
		else:
			_set_peer_timeout(HOST_ID, AWAY_TIMEOUT_MS)
			_rpc_set_away.rpc_id(HOST_ID, true)
		_flush()
	app_paused.emit()


func on_app_resumed() -> void:
	if _app_paused_at == 0:
		return
	var paused_ms := Time.get_ticks_msec() - _app_paused_at
	_app_paused_at = 0
	_log("app resumed after %d ms" % paused_ms)
	if _state == State.ONLINE and not solo:
		# Read the acks that arrived while paused, still under AWAY_TIMEOUT_MS: ENet checks timeouts
		# before it reads, so a packet sent before a long pause would look lost and drop the peer.
		multiplayer.multiplayer_peer.poll()
		if is_host():
			for peer_id: int in multiplayer.get_peers():
				_set_peer_timeout(peer_id, AWAY_TIMEOUT_MS if is_away(peer_id) else PEER_TIMEOUT_MS)
			_rpc_host_away.rpc(false, paused_ms)
		else:
			_set_peer_timeout(HOST_ID, AWAY_TIMEOUT_MS if host_away else PEER_TIMEOUT_MS)
			_rpc_set_away.rpc_id(HOST_ID, false)
	app_resumed.emit(paused_ms)


## Tests (--fake-pause, see Match): acts like Android pausing the app for `seconds` of wall clock.
## The process sleeps, so it sends and answers nothing.
func fake_pause(seconds: float) -> void:
	on_app_paused()
	OS.delay_msec(int(seconds * 1000.0))
	on_app_resumed()


## --connect-timeout=SECONDS shortens the wait for a host that never answers (tests).
func _connect_timeout() -> float:
	return float(DevFlags.get_value("connect-timeout", str(CONNECT_TIMEOUT)))


func game_port() -> int:
	return int(DevFlags.get_value("port", str(PORT)))


func host_game(player_name: String, as_solo: bool = false) -> Error:
	_close()
	_end_linger()  # a host that just left still holds the port
	var peer := ENetMultiplayerPeer.new()
	if as_solo:
		peer.set_bind_ip(LOOPBACK)
	var error := peer.create_server(game_port(), ENET_MAX_CLIENTS)
	if error != OK:
		_log("cannot host on port %d (error %d)" % [game_port(), error])
		return error
	multiplayer.multiplayer_peer = peer
	_state = State.ONLINE
	solo = as_solo
	_local_name = Settings.clean_name(player_name)
	# A random color (the bots take the others' names); --seed picks the same one for a replay.
	var color := posmod(int(DevFlags.get_value("seed", str(randi()))), MAX_PLAYERS)
	players = {HOST_ID: {"name": _local_name, "color": color, "is_bot": false}}
	_slot_mode.fill(SLOT_NONE if DevFlags.has("no-bots") else BotBrain.Level.NORMAL)
	_reset_match_settings()
	discoverable = not solo and LanDiscovery.start_responding() == OK
	_log("hosting on port %d as '%s'%s" % [game_port(), _local_name, " (solo)" if solo else ""])
	_sync_bots()
	joined.emit()
	player_joined.emit(HOST_ID)
	players_changed.emit()
	return OK


func join_game(address: String, player_name: String) -> Error:
	_close()
	_join_address = address.strip_edges()
	var peer := ENetMultiplayerPeer.new()
	var error := peer.create_client(_join_address, game_port())
	if error != OK:
		_log("cannot connect to '%s' (error %d)" % [_join_address, error])
		return error
	multiplayer.multiplayer_peer = peer
	_state = State.CONNECTING
	_local_name = Settings.clean_name(player_name)
	_connect_timer.start(_connect_timeout())
	_log("joining %s as '%s'" % [_join_address, _local_name])
	return OK


## Launch after Android killed the app mid-match: join the saved game again, retrying for a while.
func rejoin_saved() -> Error:
	_log("rejoining '%s' at %s" % [Settings.rejoin_game, Settings.rejoin_address])
	_reconnect_until = Time.get_ticks_msec() + RECONNECT_WINDOW_MS
	var error := join_game(Settings.rejoin_address, Settings.player_name)
	if error != OK:
		_reconnect_until = 0
		Settings.clear_rejoin()
		return error
	reconnecting.emit()
	return OK


func leave() -> void:
	Settings.clear_rejoin()
	var was_reconnecting := _reconnect_until != 0
	_reconnect_until = 0
	if _state == State.OFFLINE:
		if was_reconnecting:
			_log("stopped reconnecting")
			left.emit()
		return
	_log("leaving")
	var goodbyes := _goodbye_peers()
	_announce_closing()
	if not goodbyes.is_empty():
		# Closing at once would drop the goodbye on the clients: ENet resets a peer's incoming queue
		# on disconnect, and they would try to reconnect. Disconnect once it is delivered instead.
		for peer: ENetPacketPeer in goodbyes:
			peer.peer_disconnect_later()
		_linger(goodbyes)
	elif not is_host() and _state == State.ONLINE:
		_rpc_leaving.rpc_id(HOST_ID)
		_flush()
		_linger()
	_close()
	left.emit()


# Closing at once would race _rpc_leaving: the host could see the disconnect first and keep the seat
# as a drop. The connection leaves the multiplayer API (this phone is offline now) and waits for the
# host to close it. A leaving host waits for its clients (`goodbyes`) to take its goodbye.
func _linger(goodbyes: Array[ENetPacketPeer] = []) -> void:
	_end_linger()
	_leaving_peer = multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if _leaving_peer == null:
		return
	_leaving_goodbyes = goodbyes
	multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	_leaving_until = Time.get_ticks_msec() + LEAVE_LINGER_MS
	set_process(true)


func _end_linger() -> void:
	if _leaving_peer != null:
		_leaving_peer.close()
		_leaving_peer = null
	_leaving_goodbyes.clear()
	set_process(false)


# Host leaving on purpose: the connections to its clients, to close once they have its goodbye.
func _goodbye_peers() -> Array[ENetPacketPeer]:
	var goodbyes: Array[ENetPacketPeer] = []
	var enet := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if not is_host() or solo or _state != State.ONLINE or enet == null:
		return goodbyes
	for peer_id: int in multiplayer.get_peers():
		var peer := enet.get_peer(peer_id)
		# Only a connected peer can take a packet (one closing or half open has no channel).
		if peer != null and peer.get_state() == ENetPacketPeer.STATE_CONNECTED:
			goodbyes.append(peer)
	return goodbyes


func _goodbyes_done() -> bool:
	return _all_disconnected(_leaving_goodbyes)


static func _all_disconnected(peers: Array[ENetPacketPeer]) -> bool:
	for peer: ENetPacketPeer in peers:
		if peer.get_state() != ENetPacketPeer.STATE_DISCONNECTED:
			return false
	return true


func is_online() -> bool:
	return _state == State.ONLINE


func is_connecting() -> bool:
	return _state == State.CONNECTING


func is_reconnecting() -> bool:
	return _reconnect_until != 0


## The host holds this client's join until the next round.
func is_held() -> bool:
	return _held


func join_address() -> String:
	return _join_address


func is_host() -> bool:
	return _state == State.ONLINE and multiplayer.is_server()


func my_id() -> int:
	return multiplayer.get_unique_id()


func get_player_ids() -> Array[int]:
	var ids: Array[int] = []
	ids.assign(players.keys())
	ids.sort_custom(func(a: int, b: int) -> bool: return get_color_index(a) < get_color_index(b))
	return ids


func get_player_name(peer_id: int) -> String:
	if not players.has(peer_id):
		return ""
	return str(players[peer_id].get("name", ""))


func get_color_index(peer_id: int) -> int:
	if not players.has(peer_id):
		return -1
	return int(players[peer_id].get("color", -1))


func is_bot(peer_id: int) -> bool:
	return Seats.is_bot(players, peer_id)


## A human whose app is paused or who dropped during the match: the host's autopilot plays the seat.
func is_away(peer_id: int) -> bool:
	return Seats.is_away(players, peer_id)


## Host: lets in every join held until the round break. Called by the match between two rounds.
func admit_held() -> void:
	if not is_host():
		return
	if _replace_seated_bots():
		_broadcast_players()
		players_changed.emit()
	var scene_multiplayer := _scene_multiplayer()
	for peer_id: int in _pending_joins:
		if bool(_pending_joins[peer_id].get("held", false)):
			_admit(scene_multiplayer, peer_id)


func has_pending_joins() -> bool:
	return not _pending_joins.is_empty()


## The build version (see tools/version.sh); joining needs the exact same string.
static func _read_version() -> String:
	if not FileAccess.file_exists(VERSION_PATH):
		return DEV_VERSION
	var text := FileAccess.get_file_as_string(VERSION_PATH).strip_edges()
	return text if not text.is_empty() else DEV_VERSION


static func bot_id(slot: int) -> int:
	return -(slot + 1)


func human_count() -> int:
	var count := 0
	for peer_id: int in players:
		if not is_bot(peer_id):
			count += 1
	return count


func get_slot_player(slot: int) -> int:
	for peer_id: int in players:
		if get_color_index(peer_id) == slot:
			return peer_id
	return 0


func can_cycle_bot_slot(slot: int) -> bool:
	if not is_host() or match_running or slot < 0 or slot >= MAX_PLAYERS:
		return false
	var occupant := get_slot_player(slot)
	return occupant == 0 or is_bot(occupant)


func cycle_bot_slot(slot: int) -> void:
	if not can_cycle_bot_slot(slot):
		push_warning("Net.cycle_bot_slot: only the host, in the lobby, on a slot without a human.")
		return
	_slot_mode[slot] = SLOT_CYCLE[(SLOT_CYCLE.find(_slot_mode[slot]) + 1) % SLOT_CYCLE.size()]
	_log("slot %d: %s" % [slot, level_name(_slot_mode[slot])])
	_sync_bots()
	_broadcast_players()
	players_changed.emit()


func can_change_match_settings() -> bool:
	return is_host() and not match_running


func cycle_target_score() -> void:
	if not can_change_match_settings():
		push_warning("Net.cycle_target_score: only the host, in the lobby.")
		return
	target_score = Scoring.next_target_score(target_score)
	_log("points to win: %d" % target_score)
	_broadcast_players()
	players_changed.emit()


func toggle_map(kind: int) -> void:
	if not can_change_match_settings():
		push_warning("Net.toggle_map: only the host, in the lobby.")
		return
	map_kinds = MapGen.toggle_kind(map_kinds, kind)
	_log("maps: %s" % ", ".join(map_kinds.map(func(k: int) -> String: return MapGen.NAMES[k])))
	_broadcast_players()
	players_changed.emit()


func _reset_match_settings() -> void:
	target_score = Tuning.DEFAULT_TARGET_SCORE
	map_kinds = MapGen.all_kinds()


func _match_settings() -> Dictionary:
	return {"target_score": target_score, "maps": map_kinds}


func get_bot_level(peer_id: int) -> int:
	if not is_bot(peer_id):
		return SLOT_NONE
	return int(players[peer_id].get("bot_level", BotBrain.Level.NORMAL))


## The level whose robot look a seat shows during a match: a bot's own level, the autopilot's for
## an away player, SLOT_NONE (the human look) otherwise.
func get_look_level(peer_id: int) -> int:
	if is_away(peer_id):
		return Tuning.AUTOPILOT_LEVEL
	return get_bot_level(peer_id)


static func level_name(level: int) -> String:
	match level:
		BotBrain.Level.EASY:
			return "Easy"
		BotBrain.Level.NORMAL:
			return "Normal"
		BotBrain.Level.HARD:
			return "Hard"
	return "None"


func get_color(peer_id: int) -> Color:
	var index := get_color_index(peer_id)
	if index < 0 or index >= PLAYER_COLORS.size():
		return Color.WHITE
	return PLAYER_COLORS[index]


func can_start_match() -> bool:
	return is_host() and not match_running and players.size() >= 1 \
			and _pending_joins.is_empty() and has_enough_humans(solo, human_count())


## Single player starts alone; multiplayer needs MIN_MULTIPLAYER_HUMANS (bots fill the rest).
static func has_enough_humans(is_solo: bool, humans: int) -> bool:
	return humans >= (1 if is_solo else MIN_MULTIPLAYER_HUMANS)


func start_match() -> void:
	if not can_start_match():
		push_warning("Net.start_match: only the host can start, outside a match, with enough players.")
		return
	_rpc_start_match.rpc()


## record: the match stats for the results screen (MatchRecord.summary).
func end_match(scores: Dictionary, winner_id: int, record: Dictionary = {}) -> void:
	if not is_host() or not match_running:
		push_warning("Net.end_match: only the host can end a running match.")
		return
	var rows: Array[Dictionary] = []
	for peer_id: int in get_player_ids():
		rows.append({
			"peer_id": peer_id,
			"name": get_player_name(peer_id),
			"color": get_color_index(peer_id),
			"score": int(scores.get(peer_id, 0)),
			"is_bot": is_bot(peer_id),
			"bot_level": get_bot_level(peer_id),
		})
	rows.sort_custom(_compare_rows)
	var results := {
		"winner_id": winner_id,
		"winner_name": get_player_name(winner_id),
		"rows": rows,
		"record": record,
	}
	_rpc_end_match.rpc(results)


func get_announce_info() -> Dictionary:
	return {
		"name": "%s's game" % _local_name,
		"players": human_count(),
		"max_players": MAX_PLAYERS,
		"version": game_version,
		"in_match": match_running,
	}


@rpc("authority", "call_local", "reliable")
func _rpc_start_match() -> void:
	match_running = true
	_log("match started")
	match_started.emit()


@rpc("authority", "call_local", "reliable")
func _rpc_end_match(results: Dictionary) -> void:
	last_results = results
	match_running = false
	admit_now = false
	_log("match ended, winner %d" % int(results.get("winner_id", 0)))
	Settings.clear_rejoin()
	match_ended.emit()
	if is_host():
		# A dropped player's seat lasts until the match ends; an away player who is still connected stays.
		for peer_id: int in players.keys():
			if bool(players[peer_id].get("dropped", false)):
				_log("seat of '%s' freed" % get_player_name(peer_id))
				players.erase(peer_id)
				_tokens.erase(peer_id)
				player_left.emit(peer_id)
		_sync_bots()
		_broadcast_players()
		players_changed.emit()
		admit_held()


## A client saves the game to rejoin at each round start (see Settings.save_rejoin).
func mark_rejoin_point() -> void:
	if not is_host() and _state == State.ONLINE:
		Settings.save_rejoin(_join_address, "%s's game" % get_player_name(HOST_ID))


func _broadcast_players() -> void:
	var enet := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	for peer_id: int in multiplayer.get_peers():
		if not players.has(peer_id):
			continue
		if enet != null and enet.get_peer(peer_id).get_state() != ENetPacketPeer.STATE_CONNECTED:
			continue
		_rpc_sync_players.rpc_id(peer_id, players, match_running, _match_settings())


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_players(new_players: Dictionary, running: bool, settings: Dictionary) -> void:
	match_running = running
	target_score = maxi(1, int(settings.get("target_score", Tuning.DEFAULT_TARGET_SCORE)))
	var maps: Array[int] = []
	for kind: Variant in settings.get("maps", []):
		if typeof(kind) == TYPE_INT and MapGen.Kind.values().has(kind):
			maps.append(kind)
	map_kinds = maps if not maps.is_empty() else MapGen.all_kinds()
	if not running:
		Settings.clear_rejoin()
	var old_away: Dictionary[int, bool] = {}
	for peer_id: int in players:
		old_away[peer_id] = is_away(peer_id)
	players.assign(new_players)
	for peer_id: int in old_away:
		if not players.has(peer_id):
			player_left.emit(peer_id)
	for peer_id: int in players:
		if not old_away.has(peer_id):
			player_joined.emit(peer_id)
		elif old_away[peer_id] != is_away(peer_id):
			player_away_changed.emit(peer_id, is_away(peer_id))
	players_changed.emit()


## A client's app is paused (away) or back. Host only.
@rpc("any_peer", "call_remote", "reliable")
func _rpc_set_away(away: bool) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if not is_host() or not players.has(sender) or is_bot(sender):
		return
	_set_peer_timeout(sender, AWAY_TIMEOUT_MS if away else PEER_TIMEOUT_MS)
	_set_away(sender, away)


@rpc("authority", "call_remote", "reliable")
func _rpc_host_away(away: bool, paused_ms: int) -> void:
	_set_peer_timeout(HOST_ID, AWAY_TIMEOUT_MS if away else PEER_TIMEOUT_MS)
	host_away = away
	_log("host away" if away else "host back after %d ms" % paused_ms)
	host_away_changed.emit(away, maxi(paused_ms, 0))


## A client leaves on purpose (Leave button): its seat is freed, not kept like after a drop. Host only.
@rpc("any_peer", "call_remote", "reliable")
func _rpc_leaving() -> void:
	var sender := multiplayer.get_remote_sender_id()
	if is_host() and players.has(sender) and not is_bot(sender):
		players[sender]["leaving"] = true
		# The leaving phone waits for this before it closes (see _linger).
		multiplayer.multiplayer_peer.disconnect_peer(sender)


## Sent by a host that leaves on purpose, so its clients do not try to reconnect.
@rpc("authority", "call_remote", "reliable")
func _rpc_host_closing() -> void:
	_host_closing = true


func _set_away(peer_id: int, away: bool) -> void:
	if is_away(peer_id) == away:
		return
	if away:
		players[peer_id]["away"] = true
	else:
		players[peer_id].erase("away")
	_log("player %d '%s' %s" % [peer_id, get_player_name(peer_id), "is away" if away else "is back"])
	_broadcast_players()
	player_away_changed.emit(peer_id, away)
	players_changed.emit()


## Sent just before the host drops a peer that was admitted but arrived as a match started.
@rpc("authority", "call_remote", "reliable")
func _rpc_refused(reason: String) -> void:
	_refusal = reason


func _on_peer_authenticating(peer_id: int) -> void:
	if multiplayer.is_server():
		return
	var hello := {"name": _local_name, "version": game_version, "token": Settings.player_token()}
	_scene_multiplayer().send_auth(peer_id, JSON.stringify(hello).to_utf8_buffer())


func _on_auth_data(peer_id: int, data: PackedByteArray) -> void:
	var text := data.get_string_from_utf8()
	if multiplayer.is_server():
		_check_join_request(peer_id, text)
	elif text == AUTH_OK or text == AUTH_OK_MATCH:
		_late_join = text == AUTH_OK_MATCH
		_held = false
		_scene_multiplayer().complete_auth(peer_id)
	elif text == AUTH_WAIT:
		_connect_timer.stop()
		# A held join may wait a whole round, and the host may be away meanwhile.
		_set_peer_timeout(HOST_ID, AWAY_TIMEOUT_MS)
		_reconnect_until = 0
		_held = true
		_log("waiting for the next round")
		join_waiting.emit()
	else:
		_fail(text.trim_prefix(AUTH_REFUSED_PREFIX), false)


func _check_join_request(peer_id: int, text: String) -> void:
	var scene_multiplayer := _scene_multiplayer()
	var parsed: Variant = JSON.parse_string(text)
	var hello: Dictionary = parsed if parsed is Dictionary else {}
	var player_name := Settings.clean_name(str(hello.get("name", "")))
	var version := str(hello.get("version", "?"))
	var token := str(hello.get("token", "")).left(64)
	var reason := ""
	if version != game_version:
		reason = "Can't join: different game version.\nHost: %s. You: %s.\nEveryone needs the same version." \
				% [game_version, version]
	elif solo:
		reason = SOLO_REFUSAL
	elif not Settings.is_valid_name(player_name):
		reason = "Invalid player name."
	elif match_running:
		_hold_join(peer_id, player_name, token)
		return
	elif human_count() + _pending_joins.size() >= MAX_PLAYERS:
		reason = "The game is full (%d players)." % MAX_PLAYERS
	if reason.is_empty():
		_pending_joins[peer_id] = {"name": player_name, "token": token, "seat": 0, "held": false, "late": false}
		players_changed.emit()
		_admit(scene_multiplayer, peer_id)
		return
	_log("refusing peer %d: %s" % [peer_id, reason])
	scene_multiplayer.send_auth(peer_id, (AUTH_REFUSED_PREFIX + reason).to_utf8_buffer())
	# The client disconnects itself; this is a safety net.
	get_tree().create_timer(1.0).timeout.connect(_kick_pending.bind(peer_id))


# A join during a match: back to the phone's own seat, or into a free seat (a bot's or an empty slot).
# Held until the round break, so the phone never sees half a round.
func _hold_join(peer_id: int, player_name: String, token: String) -> void:
	var scene_multiplayer := _scene_multiplayer()
	var seat := Seats.seat_for_token(players, _tokens, token, HOST_ID)
	if seat != 0:
		# The same phone (same token) trying again: the newest attempt gets the seat.
		for other_id: int in _pending_joins.keys():
			if int(_pending_joins[other_id]["seat"]) == seat:
				_log("peer %d replaces the pending join %d for seat %d" % [peer_id, other_id, seat])
				_pending_joins.erase(other_id)
				scene_multiplayer.disconnect_peer(other_id)
	if seat == 0:
		var newcomers := 0
		for other: Dictionary in _pending_joins.values():
			if int(other["seat"]) == 0:
				newcomers += 1
		if Seats.free_seats(players, MAX_PLAYERS) <= newcomers:
			_log("refusing peer %d: %s" % [peer_id, MATCH_FULL_REFUSAL])
			scene_multiplayer.send_auth(peer_id, (AUTH_REFUSED_PREFIX + MATCH_FULL_REFUSAL).to_utf8_buffer())
			get_tree().create_timer(1.0).timeout.connect(_kick_pending.bind(peer_id))
			return
	elif multiplayer.get_peers().has(seat):
		# The same phone, back before its old connection timed out (the app was killed): drop the old one.
		_log("peer %d replaces the old connection of seat %d" % [peer_id, seat])
		# SceneMultiplayer also takes it off the peer list at once, so nothing more is sent to it.
		scene_multiplayer.disconnect_peer(seat)
		_on_peer_disconnected(seat)
	_pending_joins[peer_id] = {"name": player_name, "token": token, "seat": seat, "held": true, "late": true}
	# Held for the rest of the round, maybe longer if the host is away: wait like for an away phone.
	_set_peer_timeout(peer_id, AWAY_TIMEOUT_MS)
	_log("holding peer %d '%s' for %s" % [peer_id, player_name,
			"seat %d" % seat if seat != 0 else "a free seat"])
	if admit_now:
		_admit(scene_multiplayer, peer_id)
	else:
		scene_multiplayer.send_auth(peer_id, AUTH_WAIT.to_utf8_buffer())


func _admit(scene_multiplayer: SceneMultiplayer, peer_id: int) -> void:
	var join := _pending_joins[peer_id]
	join["held"] = false
	join["late"] = match_running
	scene_multiplayer.send_auth(peer_id, (AUTH_OK_MATCH if match_running else AUTH_OK).to_utf8_buffer())
	scene_multiplayer.complete_auth(peer_id)


func _kick_pending(peer_id: int) -> void:
	var scene_multiplayer := _scene_multiplayer()
	if is_host() and scene_multiplayer.get_authenticating_peers().has(peer_id):
		scene_multiplayer.disconnect_peer(peer_id)


func _on_peer_authentication_failed(peer_id: int) -> void:
	if _pending_joins.erase(peer_id):
		players_changed.emit()
	if not multiplayer.is_server():
		# Deferred: closing the peer inside SceneMultiplayer's own signal crashes the engine.
		_fail.call_deferred("The host did not answer.")


func _on_peer_connected(peer_id: int) -> void:
	if not is_host():
		if peer_id == HOST_ID:
			_set_peer_timeout(peer_id)
		return
	if not _pending_joins.has(peer_id):
		return
	var join := _pending_joins[peer_id]
	_pending_joins.erase(peer_id)
	var player_name := str(join["name"])
	if match_running and not bool(join["late"]):
		_log("refusing peer %d: a match started meanwhile" % peer_id)
		_rpc_refused.rpc_id(peer_id, MATCH_STARTED_REFUSAL)
		multiplayer.multiplayer_peer.disconnect_peer(peer_id)
		players_changed.emit()
		return
	_set_peer_timeout(peer_id)
	var seat := int(join["seat"])
	if match_running and seat != 0 and players.has(seat):
		_return_to_seat(peer_id, seat, player_name, str(join["token"]))
		return
	# Mid-round, a bot keeps its seat until the break: take an empty slot over a bot's if there is one.
	var slot := _random_free_slot(match_running and not admit_now)
	players[peer_id] = {"name": player_name, "color": slot, "is_bot": false}
	_tokens[peer_id] = str(join["token"])
	_log("player %d '%s' joined%s" % [peer_id, player_name, " during the match" if match_running else ""])
	if not match_running:
		_sync_bots()
	elif admit_now:
		_replace_seated_bots()
	_broadcast_players()
	player_joined.emit(peer_id)
	players_changed.emit()


func _return_to_seat(peer_id: int, seat: int, player_name: String, token: String) -> void:
	var entry := players[seat]
	players.erase(seat)
	_tokens.erase(seat)
	entry.erase("away")
	entry.erase("dropped")
	entry["name"] = player_name
	players[peer_id] = entry
	_tokens[peer_id] = token
	_log("player %d '%s' is back in seat %d" % [peer_id, player_name, seat])
	_broadcast_players()
	player_rekeyed.emit(seat, peer_id)
	players_changed.emit()


func _on_peer_disconnected(peer_id: int) -> void:
	if not is_host():
		return
	var was_pending := _pending_joins.erase(peer_id)
	if not players.has(peer_id) or bool(players[peer_id].get("dropped", false)):
		if was_pending:
			players_changed.emit()
		return
	if match_running and not solo and not is_bot(peer_id) and not bool(players[peer_id].get("leaving", false)):
		# The seat and its score stay for the rest of the match; the autopilot plays it.
		_log("player %d '%s' dropped, seat kept" % [peer_id, get_player_name(peer_id)])
		players[peer_id]["dropped"] = true
		if is_away(peer_id):
			_broadcast_players()
			players_changed.emit()
		else:
			_set_away(peer_id, true)
		return
	_log("player %d '%s' left" % [peer_id, get_player_name(peer_id)])
	players.erase(peer_id)
	_tokens.erase(peer_id)
	if not match_running:
		_sync_bots()
	_broadcast_players()
	player_left.emit(peer_id)
	players_changed.emit()


# Detect dead peers in PEER_TIMEOUT_MS instead of ENet's default 30 s.
func _set_peer_timeout(peer_id: int, timeout_ms: int = PEER_TIMEOUT_MS) -> void:
	var enet := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	var packet_peer := enet.get_peer(peer_id) if enet != null else null
	if packet_peer != null:
		packet_peer.set_timeout(0, timeout_ms, timeout_ms)


# Sends what is queued now: the app may stop right after (paused, or closing).
func _flush() -> void:
	var enet := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	if enet != null and enet.host != null:
		enet.host.flush()


func _announce_closing() -> void:
	if is_host() and not solo and not multiplayer.get_peers().is_empty():
		_rpc_host_closing.rpc()
		_flush()


func _on_connected_to_server() -> void:
	_connect_timer.stop()
	_state = State.ONLINE
	_reconnect_until = 0
	_held = false
	if _late_join:
		match_running = true
	_log("joined as peer %d%s" % [my_id(), " during the match" if _late_join else ""])
	joined.emit()


func _on_connection_failed() -> void:
	_fail("Could not connect to %s." % _join_address)


func _on_server_disconnected() -> void:
	if _state == State.CONNECTING:
		_fail("The host closed the connection.")
		return
	var refusal := _refusal
	# A host that said it was away and never came back is gone: no reconnect then.
	if refusal.is_empty() and not _host_closing and not host_away and match_running and not solo:
		# Silence, not a goodbye: this phone or the host was paused or lost the network. Join again.
		_log("lost the host, reconnecting")
		_close()
		_reconnect_until = Time.get_ticks_msec() + RECONNECT_WINDOW_MS
		reconnecting.emit()
		_retry_join()
		return
	_log("host left" if refusal.is_empty() else "refused: " + refusal)
	Settings.clear_rejoin()
	_close()
	if refusal.is_empty():
		host_left.emit()
	else:
		join_failed.emit(refusal)


func _on_connect_timeout() -> void:
	_fail("No answer from %s after %d seconds." % [_join_address, int(_connect_timeout())])


func _fail(reason: String, can_retry: bool = true) -> void:
	if _state != State.CONNECTING:
		return
	_log("join failed: %s" % reason)
	_close()
	if can_retry and Time.get_ticks_msec() < _reconnect_until:
		get_tree().create_timer(RECONNECT_RETRY).timeout.connect(_retry_join)
		return
	_reconnect_until = 0
	Settings.clear_rejoin()
	join_failed.emit(reason)


func _retry_join() -> void:
	if _reconnect_until == 0 or _state != State.OFFLINE:
		return
	if join_game(_join_address, _local_name) != OK:
		_reconnect_until = 0
		Settings.clear_rejoin()
		join_failed.emit("Could not reconnect to %s." % _join_address)


func _close() -> void:
	_connect_timer.stop()
	LanDiscovery.stop_responding()
	if not multiplayer.multiplayer_peer is OfflineMultiplayerPeer:
		multiplayer.multiplayer_peer.close()
		multiplayer.multiplayer_peer = OfflineMultiplayerPeer.new()
	_state = State.OFFLINE
	solo = false
	_refusal = ""
	_pending_joins.clear()
	_tokens.clear()
	players.clear()
	match_running = false
	host_away = false
	admit_now = false
	_host_closing = false
	_late_join = false
	_held = false
	_reset_match_settings()


## A newcomer's color: any slot without a human (empty or a bot's), at random.
func _random_free_slot(avoid_bots: bool = false) -> int:
	var free := Seats.free_slots(players, MAX_PLAYERS)
	if avoid_bots:
		var empty: Array[int] = []
		for slot: int in free:
			if not _bot_in_slot(slot):
				empty.append(slot)
		if not empty.is_empty():
			free = empty
	return free[randi() % free.size()] if not free.is_empty() else 0


func _bot_in_slot(slot: int) -> bool:
	for peer_id: int in players:
		if is_bot(peer_id) and get_color_index(peer_id) == slot:
			return true
	return false


# During a match: a newcomer took a bot's slot; the bot goes, but only at a round break (admit_now),
# never from a live round. Slots freed by a Leave stay empty until the match ends.
func _replace_seated_bots() -> bool:
	var replaced := false
	for peer_id: int in players.keys():
		if not is_bot(peer_id):
			continue
		for other: int in players:
			if other != peer_id and not is_bot(other) and get_color_index(other) == get_color_index(peer_id):
				_log("bot '%s' makes way for '%s'" % [get_player_name(peer_id), get_player_name(other)])
				players.erase(peer_id)
				player_left.emit(peer_id)
				replaced = true
				break
	return replaced


func _sync_bots() -> void:
	for slot: int in MAX_PLAYERS:
		var bot := bot_id(slot)
		var has_human := false
		for peer_id: int in players:
			if peer_id != bot and get_color_index(peer_id) == slot:
				has_human = true
		var wanted := not has_human and _slot_mode[slot] != SLOT_NONE
		if wanted and not players.has(bot):
			players[bot] = {"name": BOT_NAMES[slot], "color": slot, "is_bot": true,
					"bot_level": _slot_mode[slot]}
			player_joined.emit(bot)
		elif wanted:
			players[bot]["bot_level"] = _slot_mode[slot]
		elif not wanted and players.has(bot):
			players.erase(bot)
			player_left.emit(bot)


func _compare_rows(a: Dictionary, b: Dictionary) -> bool:
	if int(a["score"]) != int(b["score"]):
		return int(a["score"]) > int(b["score"])
	return int(a["color"]) < int(b["color"])


func _scene_multiplayer() -> SceneMultiplayer:
	return multiplayer as SceneMultiplayer


func _log(message: String) -> void:
	print("[Net] %s" % message)
