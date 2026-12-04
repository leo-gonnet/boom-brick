extends Control
## Main menu: player name, Host / Join / Quit.

signal navigate_requested(scene_path: String)

const LOGO_PATH := "res://assets/sprites/logo.png"

@onready var _logo: TextureRect = %Logo
@onready var _fallback_title: Label = %FallbackTitle
@onready var _name_edit: LineEdit = %NameEdit
@onready var _hint: Label = %Hint
@onready var _host_button: Button = %HostButton
@onready var _join_button: Button = %JoinButton
@onready var _quit_button: Button = %QuitButton
@onready var _version: Label = %Version


func _ready() -> void:
	var logo := Main.load_texture(LOGO_PATH)
	_logo.texture = logo
	_logo.visible = logo != null
	_fallback_title.visible = logo == null
	_version.text = "v%s" % Net.game_version
	_name_edit.max_length = Settings.NAME_MAX_LENGTH
	_name_edit.text = Settings.player_name
	_name_edit.text_changed.connect(_on_name_changed)
	_host_button.pressed.connect(_on_host_pressed)
	_join_button.pressed.connect(_on_join_pressed)
	_quit_button.pressed.connect(get_tree().quit)
	_on_name_changed(_name_edit.text)
	_host_button.grab_focus()


func _on_name_changed(new_text: String) -> void:
	var valid := Settings.is_valid_name(new_text)
	_host_button.disabled = not valid
	_join_button.disabled = not valid
	if valid:
		_hint.text = " "
	else:
		_hint.text = "Your name needs %d to %d characters." % [
			Settings.NAME_MIN_LENGTH, Settings.NAME_MAX_LENGTH]


func _on_host_pressed() -> void:
	Settings.set_player_name(_name_edit.text)
	var error := Net.host_game(Settings.player_name)
	if error != OK:
		_hint.text = "Could not host: port %d is busy (error %d)." % [Net.PORT, error]
	# On success Net emits "joined" and the main scene opens the lobby.


func _on_join_pressed() -> void:
	Settings.set_player_name(_name_edit.text)
	navigate_requested.emit(Main.JOIN)
