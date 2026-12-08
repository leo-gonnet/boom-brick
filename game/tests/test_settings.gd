extends "res://tests/test_case.gd"

const SettingsScript := preload("res://autoload/settings.gd")
const TEST_FILE := "user://test_settings.cfg"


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


func _make_settings() -> Node:
	var settings: Node = SettingsScript.new()
	settings.file_path = TEST_FILE
	return settings
