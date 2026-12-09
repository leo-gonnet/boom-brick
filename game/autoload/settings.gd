extends Node

signal volumes_changed()

const FILE_PATH := "user://settings.cfg"
## This phone's seat token and the game to rejoin; kept apart so dev and test runs never rewrite settings.
const SESSION_PATH := "user://session.cfg"
## After a match round starts, a killed app rejoins that game on launch for this long.
const REJOIN_WINDOW_SECONDS := 300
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
var session_path := SESSION_PATH
## The game to rejoin on launch (see save_rejoin); empty when there is none.
var rejoin_address := ""
var rejoin_game := ""
var rejoin_until := 0

var _token := ""


func _ready() -> void:
	load_file()
	load_session()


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


## Identifies this phone to a host, so it gets its seat back after a drop. --token=X overrides it;
## test copies share one settings folder, so --name=X alone gives each copy its own token.
func player_token() -> String:
	var dev_name := DevFlags.get_value("name")
	return DevFlags.get_value("token", "name:" + dev_name if not dev_name.is_empty() else _token)


## Remembers the game this client plays in, so the app can rejoin it after Android kills it.
## Not for test copies started with --auto-join or --auto-discover.
func save_rejoin(address: String, game_name: String) -> void:
	if DevFlags.has("auto-join") or DevFlags.has("auto-discover"):
		return
	rejoin_address = address
	rejoin_game = game_name
	rejoin_until = int(Time.get_unix_time_from_system()) + REJOIN_WINDOW_SECONDS
	_save_session()


func clear_rejoin() -> void:
	if rejoin_address.is_empty():
		return
	rejoin_address = ""
	rejoin_game = ""
	rejoin_until = 0
	_save_session()


func has_rejoin() -> bool:
	return not rejoin_address.is_empty() and Time.get_unix_time_from_system() < rejoin_until


func load_session() -> void:
	var config := ConfigFile.new()
	config.load(session_path)
	_token = str(config.get_value("device", "token", ""))
	rejoin_address = str(config.get_value("rejoin", "address", ""))
	rejoin_game = str(config.get_value("rejoin", "game", ""))
	rejoin_until = int(config.get_value("rejoin", "until", 0))
	if _token.is_empty():
		_token = Crypto.new().generate_random_bytes(12).hex_encode()
		_save_session()


func _save_session() -> void:
	var config := ConfigFile.new()
	config.set_value("device", "token", _token)
	config.set_value("rejoin", "address", rejoin_address)
	config.set_value("rejoin", "game", rejoin_game)
	config.set_value("rejoin", "until", rejoin_until)
	var error := config.save(session_path)
	if error != OK:
		push_warning("Settings: could not save %s (error %d)." % [session_path, error])


func load_file() -> void:
	var config := ConfigFile.new()
	if config.load(file_path) != OK:
		return
	var stored: String = str(config.get_value("player", "name", DEFAULT_NAME))
	if is_valid_name(stored):
		player_name = clean_name(stored)
	music_volume = clampi(int(config.get_value("audio", "music", DEFAULT_MUSIC_VOLUME)), 0, 100)
	sfx_volume = clampi(int(config.get_value("audio", "sfx", DEFAULT_SFX_VOLUME)), 0, 100)
	# `== true`, not bool(): a damaged value (a string) must not stop the load halfway.
	touch_controls = config.get_value("controls", "touch", touch_controls) == true
	vibration = config.get_value("controls", "vibration", DEFAULT_VIBRATION) == true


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
