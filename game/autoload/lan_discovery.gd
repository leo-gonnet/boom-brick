extends Node

signal games_changed()

const PORT := 24681
const DISCOVER_MESSAGE := "DISCOVER"
const SEND_INTERVAL := 1.0
const EXPIRY_TIME := 3.0
const TARGETS: Array[String] = ["255.255.255.255", "127.0.0.1"]

var _responder: PacketPeerUDP
var _searcher: PacketPeerUDP
var _send_cooldown: float = 0.0
var _games: Dictionary[String, Dictionary] = {}
var _host_token: String = ""


func port() -> int:
	return Net.game_port() + 1 if DevFlags.has("port") else PORT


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


func start_responding() -> Error:
	stop_responding()
	_responder = PacketPeerUDP.new()
	# Broadcast flag also makes Android keep receiving broadcast DISCOVER packets.
	_responder.set_broadcast_enabled(true)
	var error := _responder.bind(port())
	if error != OK:
		push_warning("LanDiscovery: cannot bind UDP port %d (error %d)." % [port(), error])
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
	for target: String in TARGETS + subnet_broadcasts(IP.get_local_addresses()):
		_searcher.set_dest_address(target, port())
		_searcher.put_packet(message)


# A phone sharing its hotspot sends 255.255.255.255 to mobile data, so its guests need their own
# subnet's broadcast address. Godot gives no netmask: /24 fits hotspots and home routers.
static func subnet_broadcasts(addresses: PackedStringArray) -> Array[String]:
	var broadcasts: Array[String] = []
	for address: String in addresses:
		var parts := address.split(".")
		if parts.size() != 4 or parts[0] == "127":
			continue
		parts[3] = "255"
		var broadcast := ".".join(parts)
		if not broadcasts.has(broadcast):
			broadcasts.append(broadcast)
	return broadcasts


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
		var now := Time.get_ticks_msec()
		var ip_seen_at := now
		# A host can answer from several addresses: keep the first one while it still answers.
		if not previous.is_empty() and str(previous["ip"]) != ip and str(previous["ip"]) != "127.0.0.1" \
				and (ip == "127.0.0.1" or now - int(previous["ip_seen_at"]) <= int(EXPIRY_TIME * 1000.0)):
			ip = str(previous["ip"])
			ip_seen_at = int(previous["ip_seen_at"])
		var game := {
			"ip": ip,
			"name": str(info.get("name", "Game")),
			"players": int(info.get("players", 0)),
			"max_players": int(info.get("max_players", 4)),
			"version": str(info.get("version", "?")),
			"in_match": is_same(info.get("in_match", false), true),
			"seen_at": now,
			"ip_seen_at": ip_seen_at,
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
