extends Control

signal navigate_requested(scene_path: String)

const LOGO_PATH := "res://assets/sprites/logo.png"
const VOLUME_STEP := 10

@onready var _logo: TextureRect = %Logo
@onready var _fallback_title: Label = %FallbackTitle
@onready var _name_edit: LineEdit = %NameEdit
@onready var _hint: Label = %Hint
@onready var _host_button: Button = %HostButton
@onready var _join_button: Button = %JoinButton
@onready var _quit_button: Button = %QuitButton
@onready var _version: Label = %Version
@onready var _music_value: Label = %MusicValue
@onready var _sfx_value: Label = %SfxValue


func _ready() -> void:
	var logo := Main.load_texture(LOGO_PATH)
	_logo.texture = logo
	_logo.visible = logo != null
	_fallback_title.visible = logo == null
	_version.text = Net.game_version if Net.game_version == Net.DEV_VERSION else "v%s" % Net.game_version
	_name_edit.max_length = Settings.NAME_MAX_LENGTH
	_name_edit.text = Settings.player_name
	_name_edit.text_changed.connect(_on_name_changed)
	_host_button.pressed.connect(_on_host_pressed)
	_join_button.pressed.connect(_on_join_pressed)
	_quit_button.pressed.connect(get_tree().quit)
	(%MusicDown as Button).pressed.connect(_change_volumes.bind(-VOLUME_STEP, 0))
	(%MusicUp as Button).pressed.connect(_change_volumes.bind(VOLUME_STEP, 0))
	(%SfxDown as Button).pressed.connect(_change_volumes.bind(0, -VOLUME_STEP))
	(%SfxUp as Button).pressed.connect(_change_volumes.bind(0, VOLUME_STEP))
	_show_volumes()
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
		_hint.text = "Could not host: port %d is busy (error %d)." % [Net.game_port(), error]
		Audio.play("ui_error", 0.0)


func _change_volumes(music_step: int, sfx_step: int) -> void:
	Settings.set_volumes(Settings.music_volume + music_step, Settings.sfx_volume + sfx_step)
	_show_volumes()


func _show_volumes() -> void:
	_music_value.text = str(Settings.music_volume)
	_sfx_value.text = str(Settings.sfx_volume)


func _on_join_pressed() -> void:
	Settings.set_player_name(_name_edit.text)
	navigate_requested.emit(Main.JOIN)
