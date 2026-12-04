extends Node
## LanDiscovery autoload: finds games on the local network over UDP.
##
## - Host side: [method start_responding] binds [constant PORT]. Each "DISCOVER" packet
##   gets a JSON answer built from [method Net.get_announce_info]. Net starts and stops
##   the responder itself.[br]
## - Client side: [method start_searching] sends "DISCOVER" every second to the
##   broadcast address and to 127.0.0.1, from a random port. Answers are kept for
##   [constant EXPIRY_TIME] seconds. Read them with [method get_games]; listen to
##   [signal games_changed].

## Emitted when the list returned by [method get_games] changes.
signal games_changed()

const PORT := 24681
const DISCOVER_MESSAGE := "DISCOVER"
const SEND_INTERVAL := 1.0
const EXPIRY_TIME := 3.0
const TARGETS: Array[String] = ["255.255.255.255", "127.0.0.1"]

var _responder: PacketPeerUDP
var _searcher: PacketPeerUDP
var _send_cooldown: float = 0.0
## host id -> game Dictionary (see get_games).
var _games: Dictionary[String, Dictionary] = {}
## Random id sent in each answer, so one host reached by two addresses is listed once.
var _host_token: String = ""


func _ready() -> void:
	set_process(false)


func _process(delta: float) -> void:
	if _responder != null:
		_poll_responder()
	if _searcher != null:
		_send_cooldown -= delta
		if _send_cooldown <= 0.0:
			_send_cooldown = SEND_INTERVAL
			_send_discover()
		_poll_searcher()
		_expire_games()


## Host: starts answering discovery requests. Returns an error if the port is taken.
func start_responding() -> Error:
	stop_responding()
	_responder = PacketPeerUDP.new()
	var error := _responder.bind(PORT)
	if error != OK:
		push_warning("LanDiscovery: cannot bind UDP port %d (error %d)." % [PORT, error])
		_responder = null
		return error
	_host_token = "%d-%d" % [Time.get_ticks_usec(), randi()]
	set_process(true)
	return OK


func stop_responding() -> void:
	if _responder != null:
		_responder.close()
		_responder = null
	_update_processing()


func is_responding() -> bool:
	return _responder != null


## Client: starts looking for games. Safe to call twice.
func start_searching() -> void:
	if _searcher != null:
		return
	_searcher = PacketPeerUDP.new()
	_searcher.set_broadcast_enabled(true)
	var error := _searcher.bind(0)
	if error != OK:
		push_warning("LanDiscovery: cannot open a UDP socket (error %d)." % error)
		_searcher = null
		return
	_send_cooldown = 0.0
	set_process(true)


func stop_searching() -> void:
	if _searcher != null:
		_searcher.close()
		_searcher = null
	if not _games.is_empty():
		_games.clear()
		games_changed.emit()
	_update_processing()


## Games found, sorted by name. Each entry: {"ip": String, "name": String,
## "players": int, "max_players": int, "version": String, "in_match": bool}.
func get_games() -> Array[Dictionary]:
	var list: Array[Dictionary] = []
	list.assign(_games.values())
	list.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return str(a["name"]) < str(b["name"]))
	return list


func _poll_responder() -> void:
	while _responder.get_available_packet_count() > 0:
		var packet := _responder.get_packet()
		var sender_ip := _responder.get_packet_ip()
		var sender_port := _responder.get_packet_port()
		if packet.get_string_from_utf8() != DISCOVER_MESSAGE or sender_ip.is_empty():
			continue
		var info := Net.get_announce_info()
		info["id"] = _host_token
		_responder.set_dest_address(sender_ip, sender_port)
		_responder.put_packet(JSON.stringify(info).to_utf8_buffer())


func _send_discover() -> void:
	var message := DISCOVER_MESSAGE.to_utf8_buffer()
	for target: String in TARGETS:
		_searcher.set_dest_address(target, PORT)
		# Errors are expected without a network (no broadcast route): ignore them.
		_searcher.put_packet(message)


func _poll_searcher() -> void:
	var changed := false
	while _searcher.get_available_packet_count() > 0:
		var packet := _searcher.get_packet()
		var ip := _searcher.get_packet_ip()
		var parsed: Variant = JSON.parse_string(packet.get_string_from_utf8())
		if not parsed is Dictionary:
			continue
		var info: Dictionary = parsed
		var key := str(info.get("id", ip))
		var previous: Dictionary = _games.get(key, {})
		# Prefer a LAN address over loopback when the same host answers on both.
		if ip == "127.0.0.1" and not previous.is_empty() and str(previous["ip"]) != ip:
			ip = str(previous["ip"])
		var game := {
			"ip": ip,
			"name": str(info.get("name", "Game")),
			"players": int(info.get("players", 0)),
			"max_players": int(info.get("max_players", 4)),
			"version": str(info.get("version", "?")),
			"in_match": bool(info.get("in_match", false)),
			"seen_at": Time.get_ticks_msec(),
		}
		if not _same_game(previous, game):
			changed = true
		_games[key] = game
	if changed:
		games_changed.emit()


func _expire_games() -> void:
	var now := Time.get_ticks_msec()
	var expired: Array[String] = []
	for key: String in _games:
		if now - int(_games[key]["seen_at"]) > int(EXPIRY_TIME * 1000.0):
			expired.append(key)
	for key: String in expired:
		_games.erase(key)
	if not expired.is_empty():
		games_changed.emit()


func _same_game(a: Dictionary, b: Dictionary) -> bool:
	for field: String in ["ip", "name", "players", "max_players", "version", "in_match"]:
		if a.get(field) != b.get(field):
			return false
	return true


func _update_processing() -> void:
	set_process(_responder != null or _searcher != null)
