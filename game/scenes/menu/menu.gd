extends Control

signal navigate_requested(scene_path: String)

const LOGO_PATH := "res://assets/sprites/logo.png"

static var _multiplayer_open: bool = false

@onready var _logo: TextureRect = %Logo
@onready var _fallback_title: Label = %FallbackTitle
@onready var _name_edit: LineEdit = %NameEdit
@onready var _hint: Label = %Hint
@onready var _mode_buttons: Control = %ModeButtons
@onready var _solo_button: Button = %SoloButton
@onready var _multi_button: Button = %MultiButton
@onready var _multi_buttons: Control = %MultiButtons
@onready var _host_button: Button = %HostButton
@onready var _join_button: Button = %JoinButton
@onready var _back_button: Button = %BackButton
@onready var _settings_button: Button = %SettingsButton
@onready var _corner_buttons: Control = %CornerButtons
@onready var _how_to_play_button: Button = %HowToPlayButton
@onready var _quit_button: Button = %QuitButton
@onready var _version: Label = %Version


func _ready() -> void:
	var logo := Main.load_texture(LOGO_PATH)
	_logo.texture = logo
	_logo.visible = logo != null
	_fallback_title.visible = logo == null
	_version.text = Net.game_version if Net.game_version == Net.DEV_VERSION else "v%s" % Net.game_version
	_name_edit.max_length = Settings.NAME_MAX_LENGTH
	_name_edit.text = Settings.player_name
	_name_edit.text_changed.connect(_on_name_changed)
	_solo_button.pressed.connect(_on_solo_pressed)
	_multi_button.pressed.connect(_show_multiplayer.bind(true))
	_host_button.pressed.connect(_on_host_pressed)
	_join_button.pressed.connect(_on_join_pressed)
	_back_button.pressed.connect(_show_multiplayer.bind(false))
	_settings_button.pressed.connect(_on_settings_pressed)
	_how_to_play_button.pressed.connect(_on_how_to_play_pressed)
	_quit_button.pressed.connect(get_tree().quit)
	_quit_button.visible = not OS.has_feature("mobile")
	resized.connect(_place_corner_buttons)
	_place_corner_buttons.call_deferred()
	_on_name_changed(_name_edit.text)
	_show_multiplayer(_multiplayer_open)


func go_back() -> bool:
	if not _multiplayer_open:
		return false
	_show_multiplayer(false)
	return true


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and go_back():
		get_viewport().set_input_as_handled()


func _show_multiplayer(open: bool) -> void:
	_multiplayer_open = open
	_mode_buttons.visible = not open
	_multi_buttons.visible = open
	_back_button.visible = open
	if open:
		_host_button.grab_focus(true)
	else:
		_solo_button.grab_focus(true)


func _place_corner_buttons() -> void:
	ScreenSafe.place_in_corner(_back_button, false, false)
	ScreenSafe.place_in_corner(_corner_buttons, true, false)
	ScreenSafe.place_in_corner(_quit_button, false, true)


func _on_name_changed(new_text: String) -> void:
	var valid := Settings.is_valid_name(new_text)
	for button: Button in [_solo_button, _multi_button, _host_button, _join_button]:
		button.disabled = not valid
	if valid:
		_hint.text = " "
	else:
		_hint.text = "Your name needs %d to %d characters." % [
			Settings.NAME_MIN_LENGTH, Settings.NAME_MAX_LENGTH]


func _on_solo_pressed() -> void:
	_host(true)


func _on_host_pressed() -> void:
	_host(false)


func _host(solo: bool) -> void:
	Settings.set_player_name(_name_edit.text)
	var error := Net.host_game(Settings.player_name, solo)
	if error != OK:
		_hint.text = "Could not start: port %d is busy (error %d)." % [Net.game_port(), error]
		Audio.play("ui_error", 0.0)


func _on_settings_pressed() -> void:
	Settings.set_player_name(_name_edit.text)
	navigate_requested.emit(Main.SETTINGS)


func _on_how_to_play_pressed() -> void:
	Settings.set_player_name(_name_edit.text)
	navigate_requested.emit(Main.INTRO)


func _on_join_pressed() -> void:
	Settings.set_player_name(_name_edit.text)
	navigate_requested.emit(Main.JOIN)
