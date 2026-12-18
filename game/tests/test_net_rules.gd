extends "res://tests/test_case.gd"

const NetScript := preload("res://autoload/net.gd")
const LanDiscoveryScript := preload("res://autoload/lan_discovery.gd")


func test_single_player_starts_alone() -> void:
	check(NetScript.has_enough_humans(true, 1), "one human is enough in single player")


func test_multiplayer_needs_two_humans() -> void:
	check(not NetScript.has_enough_humans(false, 1), "a lone host cannot start a multiplayer match")
	check(NetScript.has_enough_humans(false, 2), "two humans can start")
	check(NetScript.has_enough_humans(false, 4), "a full lobby can start")


func test_new_lobby_forgets_the_played_maps() -> void:
	var net := NetScript.new()
	net.played_kinds = [MapGen.Kind.ZOO]
	net._reset_match_settings()
	check(net.played_kinds.is_empty(), "every map can come first again")
	net.free()


func test_bot_names_are_valid_and_distinct() -> void:
	const SettingsScript := preload("res://autoload/settings.gd")
	check_eq(NetScript.BOT_NAMES.size(), NetScript.MAX_PLAYERS, "one bot name per colour slot")
	var seen: Dictionary[String, bool] = {}
	for bot_name: String in NetScript.BOT_NAMES:
		var length := bot_name.length()
		check(length >= SettingsScript.NAME_MIN_LENGTH and length <= SettingsScript.NAME_MAX_LENGTH,
				"bot name '%s' follows the player name rule" % bot_name)
		check(not seen.has(bot_name), "bot name '%s' is used once" % bot_name)
		seen[bot_name] = true


func test_every_seat_has_a_sprite_sheet() -> void:
	for color_index: int in NetScript.MAX_PLAYERS:
		var human := Player.sheet_path(color_index, NetScript.SLOT_NONE)
		check(ResourceLoader.exists(human), "human sheet %s exists" % human)
		for level: int in BotBrain.Level.values():
			var bot := Player.sheet_path(color_index, level)
			check(bot != human, "bot sheet differs from the human one")
			check(ResourceLoader.exists(bot), "bot sheet %s exists" % bot)


func test_discovery_targets_each_local_subnet_once() -> void:
	var addresses := PackedStringArray(["127.0.0.1", "fe80:0:0:0:1:2:3:4", "10.149.26.38", "192.168.1.7", "192.168.1.8"])
	var expected: Array[String] = ["10.149.26.255", "192.168.1.255"]
	check_eq(LanDiscoveryScript.subnet_broadcasts(addresses), expected, "one broadcast per IPv4 subnet")
