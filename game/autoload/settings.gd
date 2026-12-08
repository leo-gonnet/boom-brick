extends Node

signal volumes_changed()

const FILE_PATH := "user://settings.cfg"
const NAME_MIN_LENGTH := 3
const NAME_MAX_LENGTH := 12
const DEFAULT_NAME := "Player"
const DEFAULT_MUSIC_VOLUME := 70
const DEFAULT_SFX_VOLUME := 85
const DEFAULT_VIBRATION := true
const VIBRATION_BOMB_MS := 30
const VIBRATION_DEATH_MS := 250
const VIBRATION_WIN_MS := 120

var player_name: String = DEFAULT_NAME
var music_volume := DEFAULT_MUSIC_VOLUME
var sfx_volume := DEFAULT_SFX_VOLUME
## Until the player picks, touch controls follow the device: on when it has a touchscreen.
var touch_controls := DisplayServer.is_touchscreen_available()
var vibration := DEFAULT_VIBRATION
## Tests point this at their own file so they never touch the player's settings.
var file_path := FILE_PATH


func _ready() -> void:
	load_file()


func clean_name(raw_name: String) -> String:
	return raw_name.strip_edges()


func is_valid_name(raw_name: String) -> bool:
	var length := clean_name(raw_name).length()
	return length >= NAME_MIN_LENGTH and length <= NAME_MAX_LENGTH


func set_player_name(new_name: String) -> void:
	if not is_valid_name(new_name):
		return
	player_name = clean_name(new_name)
	_save()


func set_volumes(music: int, sfx: int) -> void:
	music = clampi(music, 0, 100)
	sfx = clampi(sfx, 0, 100)
	if music == music_volume and sfx == sfx_volume:
		return
	music_volume = music
	sfx_volume = sfx
	volumes_changed.emit()
	_save()


func set_touch_controls(enabled: bool) -> void:
	touch_controls = enabled
	_save()


func set_vibration(enabled: bool) -> void:
	vibration = enabled
	_save()


## Buzzes the phone for `duration_ms`, unless vibration is off. Does nothing on PC.
func vibrate(duration_ms: int) -> void:
	if vibration and OS.has_feature("mobile"):
		Input.vibrate_handheld(duration_ms)


func load_file() -> void:
	var config := ConfigFile.new()
	if config.load(file_path) != OK:
		return
	var stored: String = str(config.get_value("player", "name", DEFAULT_NAME))
	if is_valid_name(stored):
		player_name = clean_name(stored)
	music_volume = clampi(int(config.get_value("audio", "music", DEFAULT_MUSIC_VOLUME)), 0, 100)
	sfx_volume = clampi(int(config.get_value("audio", "sfx", DEFAULT_SFX_VOLUME)), 0, 100)
	touch_controls = bool(config.get_value("controls", "touch", touch_controls))
	vibration = bool(config.get_value("controls", "vibration", DEFAULT_VIBRATION))


func _save() -> void:
	var config := ConfigFile.new()
	config.set_value("player", "name", player_name)
	config.set_value("audio", "music", music_volume)
	config.set_value("audio", "sfx", sfx_volume)
	config.set_value("controls", "touch", touch_controls)
	config.set_value("controls", "vibration", vibration)
	var error := config.save(file_path)
	if error != OK:
		push_warning("Settings: could not save %s (error %d)." % [file_path, error])
