extends Node
## Net autoload: hosting, joining, the player registry and the match start/end hand-off.
##
## [b]Session[/b][br]
## - [method host_game] opens an ENet server on [constant PORT] and starts the LAN
##   discovery responder. The host is always peer id 1 ([constant HOST_ID]).[br]
## - [method join_game] connects to a host. The join is checked during the ENet
##   authentication step (version, game full, match running, name). On success
##   [signal joined] is emitted; on any failure [signal join_failed] gives a readable
##   reason. No answer within [constant CONNECT_TIMEOUT] seconds is a failure too.[br]
## - [method leave] closes the session and emits [signal left]. When the host leaves,
##   every client gets [signal host_left]. The main scene routes all of these
##   signals to the right screen; screens and the match never switch screens on their own.
##
## [b]Player registry[/b] (same content on every peer, the host is the source of truth)[br]
## [code]players: Dictionary[int, Dictionary][/code] maps a player id to
## [code]{"name": String, "color": int, "is_bot": bool}[/code] (bots also carry
## [code]"bot_level"[/code], a [enum BotBrain.Level]). [code]color[/code] is
## 0..3 (red, blue, green, yellow) and is the player's [b]slot[/b]: use it as the spawn
## slot too (0 top-left, 1 bottom-right, 2 top-right, 3 bottom-left).
## [method get_player_ids] returns the ids sorted by colour. [signal players_changed]
## fires after every change, together with [signal player_joined] or
## [signal player_left].
##
## [b]Slots and bots[/b] (computer players, simulated by the host during a match)[br]
## There are [constant MAX_PLAYERS] slots. A human takes the lowest slot without a
## human at join time (replacing the bot there, if any). Every slot without a human
## holds a Normal bot by default; in the lobby the host cycles such a slot through
## Easy, Normal, Hard and "none" with [method cycle_bot_slot]. A bot's id is
## [method bot_id] (-1..-4 for slots 0..3), so it never clashes with ENet peer ids
## (always positive), and its name is "Bot <colour>". Use [method is_bot].
## Bots never leave during a match; a slot a human left gets its bot back when the
## match ends. Dev flag [code]--no-bots[/code] (host) starts with every free slot on "none".
##
## [b]Match hand-off[/b][br]
## - Lobby (host): [method start_match] sets [member match_running] on every peer and
##   emits [signal match_started]; the main scene then shows
##   [code]res://scenes/match/match.tscn[/code] on every peer. The match root node is
##   always at [code]/root/Main/Screen/Match[/code], so RPC node paths match on all peers.
##   Joins are refused while [member match_running] is true.[br]
## - During the match, read [member players] (fixed except for leavers) and listen to
##   [signal player_left] (a leaver counts as dead) and [signal host_left] (the main
##   scene frees the match and shows the menu; nothing to do in the match).
##   To quit the match locally (Escape + confirmation), call [method leave].[br]
## - End (host only): [method end_match] with the final scores. Every peer stores
##   [member last_results], clears [member match_running] and emits
##   [signal match_ended]; the main scene shows the Results screen, whose
##   [i]Back to lobby[/i] button returns to the Lobby. The session stays open.[br]
## [code]last_results = {"winner_id": int, "winner_name": String, "rows": Array}[/code],
## winner_id 0 means no winner (bot ids are negative, never 0). Each row is
## [code]{"peer_id": int, "name": String, "color": int, "score": int, "is_bot": bool}[/code],
## sorted by score (highest first), then colour.

## Emitted when the local session is ready: right after hosting, or when a join is accepted.
signal joined()
## Emitted when a join attempt fails. [param reason] is shown to the player.
signal join_failed(reason: String)
## Emitted after the local player called [method leave].
signal left()
## Emitted on clients when the host closed the game or the connection dropped.
signal host_left()
## Emitted after any change to [member players].
signal players_changed()
signal player_joined(peer_id: int)
signal player_left(peer_id: int)
## Emitted on every peer when the host starts a match.
signal match_started()
## Emitted on every peer when the host ends the match. Results are in [member last_results].
signal match_ended()

enum State { OFFLINE, CONNECTING, ONLINE }

const PORT := 24680
const MAX_PLAYERS := 4
## Slot mode without a bot.
const SLOT_NONE := -1
## Order of one tap on a free slot.
const SLOT_CYCLE: Array[int] = [BotBrain.Level.EASY, BotBrain.Level.NORMAL,
		BotBrain.Level.HARD, SLOT_NONE]
const HOST_ID := 1
const CONNECT_TIMEOUT := 5.0
## ENet accepts a few more clients than MAX_PLAYERS, so extra ones get a readable refusal.
const ENET_MAX_CLIENTS := MAX_PLAYERS + 4
const AUTH_OK := "OK"
const AUTH_REFUSED_PREFIX := "REFUSED:"
const PLAYER_COLORS: Array[Color] = [
	Color(0.91, 0.26, 0.22),
	Color(0.22, 0.52, 0.93),
	Color(0.30, 0.78, 0.31),
	Color(0.98, 0.82, 0.18),
]
const COLOR_NAMES: Array[String] = ["Red", "Blue", "Green", "Yellow"]

## player id -> {"name": String, "color": int, "is_bot": bool}. Read-only outside Net.
var players: Dictionary[int, Dictionary] = {}
## True on every peer between match_started and match_ended.
var match_running: bool = false
## Results of the last finished match. See the class description for the format.
var last_results: Dictionary = {}
## Version sent to the host. Defaults to application/config/version.
var game_version: String = str(ProjectSettings.get_setting("application/config/version", "0"))

var _state: State = State.OFFLINE
var _local_name: String = ""
var _join_address: String = ""
## Host only: peers that passed the join check but are not connected yet (id -> name).
var _pending_joins: Dictionary[int, String] = {}
var _connect_timer: Timer
## Host only: slots switched to "none" by the host (no bot there while free).
## Per slot: a [enum BotBrain.Level], or [constant SLOT_NONE] for no bot.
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


# --- Public API -------------------------------------------------------------

## Opens a game on this machine. Returns OK, or an error (e.g. the port is in use).
func host_game(player_name: String) -> Error:
	_close()
	var peer := ENetMultiplayerPeer.new()
	var error := peer.create_server(PORT, ENET_MAX_CLIENTS)
	if error != OK:
		_log("cannot host on port %d (error %d)" % [PORT, error])
		return error
	multiplayer.multiplayer_peer = peer
	_state = State.ONLINE
	_local_name = Settings.clean_name(player_name)
	players = {HOST_ID: {"name": _local_name, "color": 0, "is_bot": false}}
	_slot_mode.fill(SLOT_NONE if DevFlags.has("no-bots") else BotBrain.Level.NORMAL)
	LanDiscovery.start_responding()
	_log("hosting on port %d as '%s'" % [PORT, _local_name])
	_sync_bots()
	joined.emit()
	player_joined.emit(HOST_ID)
	players_changed.emit()
	return OK


## Starts joining the host at [param address]. The result comes later through
## [signal joined] or [signal join_failed]. Returns an error only for a bad address.
func join_game(address: String, player_name: String) -> Error:
	_close()
	_join_address = address.strip_edges()
	var peer := ENetMultiplayerPeer.new()
	var error := peer.create_client(_join_address, PORT)
	if error != OK:
		_log("cannot connect to '%s' (error %d)" % [_join_address, error])
		return error
	multiplayer.multiplayer_peer = peer
	_state = State.CONNECTING
	_local_name = Settings.clean_name(player_name)
	_connect_timer.start(CONNECT_TIMEOUT)
	_log("joining %s as '%s'" % [_join_address, _local_name])
	return OK


## Closes the session (host or client) and emits [signal left].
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


## True when this peer hosts the current session.
func is_host() -> bool:
	return _state == State.ONLINE and multiplayer.is_server()


## Peer id of the local player (1 on the host).
func my_id() -> int:
	return multiplayer.get_unique_id()


## Player ids sorted by colour index (= spawn slot).
func get_player_ids() -> Array[int]:
	var ids: Array[int] = []
	ids.assign(players.keys())
	ids.sort_custom(func(a: int, b: int) -> bool: return get_color_index(a) < get_color_index(b))
	return ids


func get_player_name(peer_id: int) -> String:
	if not players.has(peer_id):
		return ""
	return str(players[peer_id].get("name", ""))


## Colour index 0..3 of the player, or -1 when unknown.
func get_color_index(peer_id: int) -> int:
	if not players.has(peer_id):
		return -1
	return int(players[peer_id].get("color", -1))


## True when [param peer_id] is a computer player (see "Slots and bots").
func is_bot(peer_id: int) -> bool:
	return players.has(peer_id) and bool(players[peer_id].get("is_bot", false))


## Id of the bot playing in [param slot] (0..3): -1..-4. Never a valid ENet peer id.
static func bot_id(slot: int) -> int:
	return -(slot + 1)


## Number of human players in the session (bots excluded).
func human_count() -> int:
	var count := 0
	for peer_id: int in players:
		if not is_bot(peer_id):
			count += 1
	return count


## Id of the player in [param slot] (0..3), or 0 when the slot is empty ("none").
func get_slot_player(slot: int) -> int:
	for peer_id: int in players:
		if get_color_index(peer_id) == slot:
			return peer_id
	return 0


## True when the host may change the bot mode of [param slot] now (lobby only,
## no human in the slot).
func can_cycle_bot_slot(slot: int) -> bool:
	if not is_host() or match_running or slot < 0 or slot >= MAX_PLAYERS:
		return false
	var occupant := get_slot_player(slot)
	return occupant == 0 or is_bot(occupant)


## Host, lobby only: cycles a slot without a human through Easy, Normal, Hard, none.
func cycle_bot_slot(slot: int) -> void:
	if not can_cycle_bot_slot(slot):
		push_warning("Net.cycle_bot_slot: only the host, in the lobby, on a slot without a human.")
		return
	_slot_mode[slot] = SLOT_CYCLE[(SLOT_CYCLE.find(_slot_mode[slot]) + 1) % SLOT_CYCLE.size()]
	_log("slot %d: %s" % [slot, level_name(_slot_mode[slot])])
	_sync_bots()
	_broadcast_players()
	players_changed.emit()


## Difficulty ([enum BotBrain.Level]) of a bot, or [constant SLOT_NONE] for a human.
func get_bot_level(peer_id: int) -> int:
	if not is_bot(peer_id):
		return SLOT_NONE
	return int(players[peer_id].get("bot_level", BotBrain.Level.NORMAL))


## "Easy", "Normal", "Hard" or "None" for a slot mode / bot level.
static func level_name(level: int) -> String:
	match level:
		BotBrain.Level.EASY:
			return "Easy"
		BotBrain.Level.NORMAL:
			return "Normal"
		BotBrain.Level.HARD:
			return "Hard"
	return "None"


## Display colour of the player (white when unknown).
func get_color(peer_id: int) -> Color:
	var index := get_color_index(peer_id)
	if index < 0 or index >= PLAYER_COLORS.size():
		return Color.WHITE
	return PLAYER_COLORS[index]


## True when the local peer may start a match now.
func can_start_match() -> bool:
	return is_host() and not match_running and players.size() >= 1


## Host only: switches every peer to the match scene.
func start_match() -> void:
	if not can_start_match():
		push_warning("Net.start_match: only the host can start, outside a match.")
		return
	_rpc_start_match.rpc()


## Host only: ends the match on every peer and sends everyone to the Results screen.
## [param scores] maps peer id -> points. [param winner_id] is 0 for no winner.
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


## Data the LAN discovery responder sends to clients.
func get_announce_info() -> Dictionary:
	return {
		"name": "%s's game" % _local_name,
		"players": human_count(),
		"max_players": MAX_PLAYERS,
		"version": game_version,
		"in_match": match_running,
	}


# --- RPCs (sent by the host) -------------------------------------------------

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
		# Slots that humans left during the match get their bot back.
		_sync_bots()
		_broadcast_players()
		players_changed.emit()


## Host only: sends the player list to every registered client that is still connected.
## A plain .rpc() would also hit peers that are mid-disconnect and log ENet errors.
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


# --- Join check (ENet authentication step) -----------------------------------

func _on_peer_authenticating(peer_id: int) -> void:
	if multiplayer.is_server():
		return
	# Client: introduce ourselves to the host.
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
		reason = "Version mismatch: the host runs %s, you run %s." % [game_version, version]
	elif match_running:
		reason = "A match is in progress. Try again when it ends."
	elif human_count() + _pending_joins.size() >= MAX_PLAYERS:
		reason = "The game is full (%d players)." % MAX_PLAYERS
	elif not Settings.is_valid_name(player_name):
		reason = "Invalid player name."
	if reason.is_empty():
		_pending_joins[peer_id] = player_name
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
	_pending_joins.erase(peer_id)
	if not multiplayer.is_server():
		_fail("The host did not answer.")


# --- Connection events -------------------------------------------------------

func _on_peer_connected(peer_id: int) -> void:
	if not is_host() or not _pending_joins.has(peer_id):
		return
	var player_name: String = _pending_joins[peer_id]
	_pending_joins.erase(peer_id)
	var slot := _first_free_slot()
	if _slot_mode[slot] == SLOT_NONE:
		_slot_mode[slot] = BotBrain.Level.NORMAL
	players[peer_id] = {"name": player_name, "color": slot, "is_bot": false}
	_log("player %d '%s' joined" % [peer_id, player_name])
	_sync_bots()
	_broadcast_players()
	player_joined.emit(peer_id)
	players_changed.emit()


func _on_peer_disconnected(peer_id: int) -> void:
	if not is_host():
		return
	_pending_joins.erase(peer_id)
	if not players.has(peer_id):
		return
	_log("player %d '%s' left" % [peer_id, get_player_name(peer_id)])
	players.erase(peer_id)
	if not match_running:
		_sync_bots()
	_broadcast_players()
	player_left.emit(peer_id)
	players_changed.emit()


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
	_log("host left")
	_close()
	host_left.emit()


func _on_connect_timeout() -> void:
	_fail("No answer from %s after %d seconds." % [_join_address, int(CONNECT_TIMEOUT)])


# --- Helpers -----------------------------------------------------------------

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
	_pending_joins.clear()
	players.clear()
	match_running = false


## Lowest slot without a human (a bot there is replaced).
func _first_free_slot() -> int:
	for slot: int in MAX_PLAYERS:
		var occupant := get_slot_player(slot)
		if occupant == 0 or is_bot(occupant):
			return slot
	return 0


## Host: puts a bot of the slot's level in every slot without a human, unless it is "none",
## and removes bots elsewhere. Emits player_joined / player_left for each change;
## the caller broadcasts and emits players_changed.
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
