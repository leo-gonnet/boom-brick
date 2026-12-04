extends Node
## Settings autoload: local preferences saved in user://settings.cfg.
##
## V1 only stores the player name. Call [method set_player_name] to change and save it.

const FILE_PATH := "user://settings.cfg"
const NAME_MIN_LENGTH := 3
const NAME_MAX_LENGTH := 12
const DEFAULT_NAME := "Player"

var player_name: String = DEFAULT_NAME


func _ready() -> void:
	_load()


## Returns [param raw_name] without surrounding spaces.
func clean_name(raw_name: String) -> String:
	return raw_name.strip_edges()


## True when the cleaned name has 3 to 12 characters.
func is_valid_name(raw_name: String) -> bool:
	var length := clean_name(raw_name).length()
	return length >= NAME_MIN_LENGTH and length <= NAME_MAX_LENGTH


## Stores and saves the name. Invalid names are ignored.
func set_player_name(new_name: String) -> void:
	if not is_valid_name(new_name):
		return
	player_name = clean_name(new_name)
	_save()


func _load() -> void:
	var config := ConfigFile.new()
	if config.load(FILE_PATH) != OK:
		return
	var stored: String = str(config.get_value("player", "name", DEFAULT_NAME))
	if is_valid_name(stored):
		player_name = clean_name(stored)


func _save() -> void:
	var config := ConfigFile.new()
	config.set_value("player", "name", player_name)
	var error := config.save(FILE_PATH)
	if error != OK:
		push_warning("Settings: could not save %s (error %d)." % [FILE_PATH, error])
