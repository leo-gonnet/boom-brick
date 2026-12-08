extends "res://tests/test_case.gd"

const NetScript := preload("res://autoload/net.gd")


func test_single_player_starts_alone() -> void:
	check(NetScript.has_enough_humans(true, 1), "one human is enough in single player")


func test_multiplayer_needs_two_humans() -> void:
	check(not NetScript.has_enough_humans(false, 1), "a lone host cannot start a multiplayer match")
	check(NetScript.has_enough_humans(false, 2), "two humans can start")
	check(NetScript.has_enough_humans(false, 4), "a full lobby can start")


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
