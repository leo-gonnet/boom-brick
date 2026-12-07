extends Node

signal volumes_changed()

const FILE_PATH := "user://settings.cfg"
const NAME_MIN_LENGTH := 3
const NAME_MAX_LENGTH := 12
const DEFAULT_NAME := "Player"
const DEFAULT_MUSIC_VOLUME := 70
const DEFAULT_SFX_VOLUME := 85

var player_name: String = DEFAULT_NAME
var music_volume := DEFAULT_MUSIC_VOLUME
var sfx_volume := DEFAULT_SFX_VOLUME


func _ready() -> void:
	_load()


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


func _load() -> void:
	var config := ConfigFile.new()
	if config.load(FILE_PATH) != OK:
		return
	var stored: String = str(config.get_value("player", "name", DEFAULT_NAME))
	if is_valid_name(stored):
		player_name = clean_name(stored)
	music_volume = clampi(int(config.get_value("audio", "music", DEFAULT_MUSIC_VOLUME)), 0, 100)
	sfx_volume = clampi(int(config.get_value("audio", "sfx", DEFAULT_SFX_VOLUME)), 0, 100)


func _save() -> void:
	var config := ConfigFile.new()
	config.set_value("player", "name", player_name)
	config.set_value("audio", "music", music_volume)
	config.set_value("audio", "sfx", sfx_volume)
	var error := config.save(FILE_PATH)
	if error != OK:
		push_warning("Settings: could not save %s (error %d)." % [FILE_PATH, error])
