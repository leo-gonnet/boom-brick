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

enum State { OFFLINE, CONNECTING, ONLINE }

const PORT := 24680
const MAX_PLAYERS := 4
const SLOT_NONE := -1
const SLOT_CYCLE: Array[int] = [BotBrain.Level.EASY, BotBrain.Level.NORMAL,
		BotBrain.Level.HARD, SLOT_NONE]
const HOST_ID := 1
const CONNECT_TIMEOUT := 5.0
const ENET_MAX_CLIENTS := MAX_PLAYERS + 4
const PEER_TIMEOUT_MIN_MS := 3000
const PEER_TIMEOUT_MAX_MS := 6000
const AUTH_OK := "OK"
const AUTH_REFUSED_PREFIX := "REFUSED:"
const MATCH_STARTED_REFUSAL := "A match is in progress. Try again when it ends."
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
const COLOR_NAMES: Array[String] = ["Red", "Blue", "Green", "Yellow"]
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

var _state: State = State.OFFLINE
var _refusal := ""
var _local_name: String = ""
var _join_address: String = ""
var _pending_joins: Dictionary[int, String] = {}
var _connect_timer: Timer
var _slot_mode: Array[int] = [BotBrain.Level.NORMAL, BotBrain.Level.NORMAL,
		BotBrain.Level.NORMAL, BotBrain.Level.NORMAL]


func _ready() -> void:
	_connect_timer = Timer.new()
	_connect_timer.one_shot = true
	_connect_timer.timeout.connect(_on_connect_timeout)
	add_child(_connect_timer)
	var scene_multiplayer := _scene_multiplayer()
	scene_multiplayer.auth_callback = _on_auth_data
	scene_multiplayer.auth_timeout = CONNECT_TIMEOUT
	scene_multiplayer.peer_authenticating.connect(_on_peer_authenticating)
	scene_multiplayer.peer_authentication_failed.connect(_on_peer_authentication_failed)
	multiplayer.peer_connected.connect(_on_peer_connected)
	multiplayer.peer_disconnected.connect(_on_peer_disconnected)
	multiplayer.connected_to_server.connect(_on_connected_to_server)
	multiplayer.connection_failed.connect(_on_connection_failed)
	multiplayer.server_disconnected.connect(_on_server_disconnected)


func _exit_tree() -> void:
	_close()


## --connect-timeout=SECONDS shortens the wait for a host that never answers (tests).
func _connect_timeout() -> float:
	return float(DevFlags.get_value("connect-timeout", str(CONNECT_TIMEOUT)))


func game_port() -> int:
	return int(DevFlags.get_value("port", str(PORT)))


func host_game(player_name: String, as_solo: bool = false) -> Error:
	_close()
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
	players = {HOST_ID: {"name": _local_name, "color": 0, "is_bot": false}}
	_slot_mode.fill(SLOT_NONE if DevFlags.has("no-bots") else BotBrain.Level.NORMAL)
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


func leave() -> void:
	if _state == State.OFFLINE:
		return
	_log("leaving")
	_close()
	left.emit()


func is_online() -> bool:
	return _state == State.ONLINE


func is_connecting() -> bool:
	return _state == State.CONNECTING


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
	return players.has(peer_id) and bool(players[peer_id].get("is_bot", false))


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


func get_bot_level(peer_id: int) -> int:
	if not is_bot(peer_id):
		return SLOT_NONE
	return int(players[peer_id].get("bot_level", BotBrain.Level.NORMAL))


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


func end_match(scores: Dictionary, winner_id: int) -> void:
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
		})
	rows.sort_custom(_compare_rows)
	var results := {
		"winner_id": winner_id,
		"winner_name": get_player_name(winner_id),
		"rows": rows,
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
	_log("match ended, winner %d" % int(results.get("winner_id", 0)))
	match_ended.emit()
	if is_host():
		_sync_bots()
		_broadcast_players()
		players_changed.emit()


func _broadcast_players() -> void:
	var enet := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	for peer_id: int in multiplayer.get_peers():
		if not players.has(peer_id):
			continue
		if enet != null and enet.get_peer(peer_id).get_state() != ENetPacketPeer.STATE_CONNECTED:
			continue
		_rpc_sync_players.rpc_id(peer_id, players, match_running)


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_players(new_players: Dictionary, running: bool) -> void:
	match_running = running
	var old_ids: Array[int] = []
	old_ids.assign(players.keys())
	players.assign(new_players)
	for peer_id: int in old_ids:
		if not players.has(peer_id):
			player_left.emit(peer_id)
	for peer_id: int in players:
		if not old_ids.has(peer_id):
			player_joined.emit(peer_id)
	players_changed.emit()


## Sent just before the host drops a peer that was admitted but arrived as a match started.
@rpc("authority", "call_remote", "reliable")
func _rpc_refused(reason: String) -> void:
	_refusal = reason


func _on_peer_authenticating(peer_id: int) -> void:
	if multiplayer.is_server():
		return
	var hello := {"name": _local_name, "version": game_version}
	_scene_multiplayer().send_auth(peer_id, JSON.stringify(hello).to_utf8_buffer())


func _on_auth_data(peer_id: int, data: PackedByteArray) -> void:
	var text := data.get_string_from_utf8()
	if multiplayer.is_server():
		_check_join_request(peer_id, text)
	elif text == AUTH_OK:
		_scene_multiplayer().complete_auth(peer_id)
	else:
		_fail(text.trim_prefix(AUTH_REFUSED_PREFIX))


func _check_join_request(peer_id: int, text: String) -> void:
	var scene_multiplayer := _scene_multiplayer()
	var parsed: Variant = JSON.parse_string(text)
	var hello: Dictionary = parsed if parsed is Dictionary else {}
	var player_name := Settings.clean_name(str(hello.get("name", "")))
	var version := str(hello.get("version", "?"))
	var reason := ""
	if version != game_version:
		reason = "Can't join: different game version.\nHost: %s. You: %s.\nEveryone needs the same version." \
				% [game_version, version]
	elif solo:
		reason = SOLO_REFUSAL
	elif match_running:
		reason = MATCH_STARTED_REFUSAL
	elif human_count() + _pending_joins.size() >= MAX_PLAYERS:
		reason = "The game is full (%d players)." % MAX_PLAYERS
	elif not Settings.is_valid_name(player_name):
		reason = "Invalid player name."
	if reason.is_empty():
		_pending_joins[peer_id] = player_name
		players_changed.emit()
		scene_multiplayer.send_auth(peer_id, AUTH_OK.to_utf8_buffer())
		scene_multiplayer.complete_auth(peer_id)
		return
	_log("refusing peer %d: %s" % [peer_id, reason])
	scene_multiplayer.send_auth(peer_id, (AUTH_REFUSED_PREFIX + reason).to_utf8_buffer())
	# The client disconnects itself; this is a safety net.
	get_tree().create_timer(1.0).timeout.connect(_kick_pending.bind(peer_id))


func _kick_pending(peer_id: int) -> void:
	var scene_multiplayer := _scene_multiplayer()
	if is_host() and scene_multiplayer.get_authenticating_peers().has(peer_id):
		scene_multiplayer.disconnect_peer(peer_id)


func _on_peer_authentication_failed(peer_id: int) -> void:
	if _pending_joins.erase(peer_id):
		players_changed.emit()
	if not multiplayer.is_server():
		_fail("The host did not answer.")


func _on_peer_connected(peer_id: int) -> void:
	if not is_host():
		if peer_id == HOST_ID:
			_set_peer_timeout(peer_id)
		return
	if not _pending_joins.has(peer_id):
		return
	var player_name: String = _pending_joins[peer_id]
	_pending_joins.erase(peer_id)
	if match_running:
		_log("refusing peer %d: a match started meanwhile" % peer_id)
		_rpc_refused.rpc_id(peer_id, MATCH_STARTED_REFUSAL)
		multiplayer.multiplayer_peer.disconnect_peer(peer_id)
		players_changed.emit()
		return
	_set_peer_timeout(peer_id)
	var slot := _first_free_slot()
	players[peer_id] = {"name": player_name, "color": slot, "is_bot": false}
	_log("player %d '%s' joined" % [peer_id, player_name])
	_sync_bots()
	_broadcast_players()
	player_joined.emit(peer_id)
	players_changed.emit()


func _on_peer_disconnected(peer_id: int) -> void:
	if not is_host():
		return
	var was_pending := _pending_joins.erase(peer_id)
	if not players.has(peer_id):
		if was_pending:
			players_changed.emit()
		return
	_log("player %d '%s' left" % [peer_id, get_player_name(peer_id)])
	players.erase(peer_id)
	if not match_running:
		_sync_bots()
	_broadcast_players()
	player_left.emit(peer_id)
	players_changed.emit()


# Detect dead peers in 3-6 s instead of ENet's default 30 s.
func _set_peer_timeout(peer_id: int) -> void:
	var enet := multiplayer.multiplayer_peer as ENetMultiplayerPeer
	var packet_peer := enet.get_peer(peer_id) if enet != null else null
	if packet_peer != null:
		packet_peer.set_timeout(0, PEER_TIMEOUT_MIN_MS, PEER_TIMEOUT_MAX_MS)


func _on_connected_to_server() -> void:
	_connect_timer.stop()
	_state = State.ONLINE
	_log("joined as peer %d" % my_id())
	joined.emit()


func _on_connection_failed() -> void:
	_fail("Could not connect to %s." % _join_address)


func _on_server_disconnected() -> void:
	if _state == State.CONNECTING:
		_fail("The host closed the connection.")
		return
	var refusal := _refusal
	_log("host left" if refusal.is_empty() else "refused: " + refusal)
	_close()
	if refusal.is_empty():
		host_left.emit()
	else:
		join_failed.emit(refusal)


func _on_connect_timeout() -> void:
	_fail("No answer from %s after %d seconds." % [_join_address, int(_connect_timeout())])


func _fail(reason: String) -> void:
	if _state != State.CONNECTING:
		return
	_log("join failed: %s" % reason)
	_close()
	join_failed.emit(reason)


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
	players.clear()
	match_running = false


func _first_free_slot() -> int:
	for slot: int in MAX_PLAYERS:
		var occupant := get_slot_player(slot)
		if occupant == 0 or is_bot(occupant):
			return slot
	return 0


func _sync_bots() -> void:
	for slot: int in MAX_PLAYERS:
		var bot := bot_id(slot)
		var has_human := false
		for peer_id: int in players:
			if peer_id != bot and get_color_index(peer_id) == slot:
				has_human = true
		var wanted := not has_human and _slot_mode[slot] != SLOT_NONE
		if wanted and not players.has(bot):
			players[bot] = {"name": "Bot %s" % COLOR_NAMES[slot], "color": slot, "is_bot": true,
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
