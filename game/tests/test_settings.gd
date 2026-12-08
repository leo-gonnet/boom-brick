extends "res://tests/test_case.gd"

const SettingsScript := preload("res://autoload/settings.gd")
const TEST_FILE := "user://test_settings.cfg"
const TEST_SESSION := "user://test_session.cfg"


func test_saves_and_loads_every_setting() -> void:
	var saved: Node = _make_settings()
	saved.set_player_name("  Kiki  ")
	saved.set_volumes(30, 140)
	saved.set_touch_controls(false)
	saved.set_vibration(false)
	var loaded: Node = _make_settings()
	loaded.load_file()
	check_eq(loaded.player_name, "Kiki", "name, trimmed")
	check_eq(loaded.music_volume, 30, "music volume")
	check_eq(loaded.sfx_volume, 100, "sound volume, clamped")
	check_eq(loaded.touch_controls, false, "touch controls off")
	check_eq(loaded.vibration, false, "vibration off")
	saved.set_touch_controls(true)
	saved.set_vibration(true)
	loaded.load_file()
	check_eq(loaded.touch_controls, true, "touch controls back on")
	check_eq(loaded.vibration, true, "vibration back on")
	saved.free()
	loaded.free()
	DirAccess.remove_absolute(TEST_FILE)


func test_missing_file_keeps_defaults() -> void:
	DirAccess.remove_absolute(TEST_FILE)
	var settings: Node = _make_settings()
	settings.load_file()
	check_eq(settings.vibration, SettingsScript.DEFAULT_VIBRATION, "vibration default")
	check_eq(settings.touch_controls, DisplayServer.is_touchscreen_available(),
			"touch controls follow the device")
	check_eq(settings.music_volume, SettingsScript.DEFAULT_MUSIC_VOLUME, "music default")
	settings.free()


func test_token_is_made_once_and_kept() -> void:
	DirAccess.remove_absolute(TEST_SESSION)
	var first: Node = _make_settings()
	first.load_session()
	var token: String = first.player_token()
	check(token.length() >= 16, "a random token is made")
	var second: Node = _make_settings()
	second.load_session()
	check_eq(second.player_token(), token, "the same token after a restart")
	first.free()
	second.free()
	DirAccess.remove_absolute(TEST_SESSION)


func test_rejoin_is_saved_and_cleared() -> void:
	DirAccess.remove_absolute(TEST_SESSION)
	var saved: Node = _make_settings()
	saved.load_session()
	check(not saved.has_rejoin(), "nothing to rejoin at first")
	saved.save_rejoin("192.168.1.20", "Leo's game")
	var loaded: Node = _make_settings()
	loaded.load_session()
	check(loaded.has_rejoin(), "rejoin kept after a restart")
	check_eq(loaded.rejoin_address, "192.168.1.20", "rejoin address")
	check_eq(loaded.rejoin_game, "Leo's game", "rejoin game name")
	loaded.rejoin_until = int(Time.get_unix_time_from_system()) - 1
	check(not loaded.has_rejoin(), "an old rejoin is ignored")
	saved.clear_rejoin()
	loaded.load_session()
	check(not loaded.has_rejoin(), "cleared")
	saved.free()
	loaded.free()
	DirAccess.remove_absolute(TEST_SESSION)


func _make_settings() -> Node:
	var settings: Node = SettingsScript.new()
	settings.file_path = TEST_FILE
	settings.session_path = TEST_SESSION
	return settings
