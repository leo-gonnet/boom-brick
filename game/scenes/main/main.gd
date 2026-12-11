class_name Main
extends Control

const MENU := "res://scenes/menu/menu.tscn"
const JOIN := "res://scenes/join/join.tscn"
const SETTINGS := "res://scenes/settings/settings_screen.tscn"
const LOBBY := "res://scenes/lobby/lobby.tscn"
const RESULTS := "res://scenes/results/results.tscn"
const MATCH := "res://scenes/match/match.tscn"
const REJOIN := "res://scenes/rejoin/rejoin.tscn"
const INTRO := "res://scenes/intro/intro.tscn"
const BACKGROUND_PATH := "res://assets/sprites/menu_background.png"
const HOVER_TYPES: Array[StringName] = [&"Button", &"SecondaryButton"]
const STARTUP_FADE_TIME := 0.3

var _current_screen: Node
var _current_path := ""

@onready var _background: TextureRect = $Background
@onready var _screen_slot: Control = $Screen
@onready var _message_layer: Control = $MessageLayer
@onready var _message_label: Label = %MessageLabel
@onready var _message_ok: Button = %MessageOk


func _ready() -> void:
	get_tree().set_quit_on_go_back(false)
	if OS.has_feature("mobile") or DevFlags.has("touch"):
		_drop_hover_on_touch(ThemeDB.get_project_theme())
	_background.texture = load_texture(BACKGROUND_PATH)
	_message_ok.pressed.connect(_hide_message)
	Net.joined.connect(_on_joined)
	Net.reconnecting.connect(show_screen.bind(REJOIN))
	Net.join_waiting.connect(show_screen.bind(REJOIN))
	Net.left.connect(show_screen.bind(MENU))
	Net.join_failed.connect(_on_join_failed)
	Net.host_left.connect(_on_host_left)
	Net.hosting_lost.connect(_on_hosting_lost)
	Net.match_started.connect(show_screen.bind(MATCH))
	Net.match_ended.connect(show_screen.bind(RESULTS))
	_apply_dev_flags()
	_fade_in_from_splash()


func _fade_in_from_splash() -> void:
	modulate = Color.TRANSPARENT
	create_tween().tween_property(self, "modulate", Color.WHITE, STARTUP_FADE_TIME)


func _input(event: InputEvent) -> void:
	if not _message_layer.visible:
		return
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("ui_accept"):
		_hide_message()
		get_viewport().set_input_as_handled()


## Phones: a tap leaves the emulated mouse where the finger lifted, so a button that stays on screen
## kept its hover look until the next tap. Hover means nothing on touch: it looks like normal there.
static func _drop_hover_on_touch(theme: Theme) -> void:
	if theme == null:
		return
	for type: StringName in HOVER_TYPES:
		if theme.has_stylebox(&"normal", type):
			theme.set_stylebox(&"hover", type, theme.get_stylebox(&"normal", type))


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_on_go_back()


static func load_texture(path: String) -> Texture2D:
	if not ResourceLoader.exists(path):
		return null
	return load(path) as Texture2D


func show_screen(scene_path: String) -> void:
	get_tree().paused = false
	if _current_screen != null:
		_screen_slot.remove_child(_current_screen)
		_current_screen.queue_free()
	var scene := load(scene_path) as PackedScene
	_current_screen = scene.instantiate()
	if _current_screen.has_signal("navigate_requested"):
		_current_screen.connect("navigate_requested", show_screen)
	_current_path = scene_path
	_screen_slot.add_child(_current_screen)
	_background.visible = scene_path != MATCH
	# A sleeping phone stops answering and drops out: stay awake on every screen of an online game.
	DisplayServer.screen_set_keep_on(scene_path in [MATCH, LOBBY, RESULTS, REJOIN])
	Audio.set_music_speed(1.0)
	if scene_path == RESULTS:
		Audio.play_music("results")
	elif scene_path != MATCH:
		Audio.play_music("menu")
	print("[Main] screen: %s" % scene_path.get_file().get_basename())


func show_message(text: String) -> void:
	print("[Main] message: %s" % text)
	_message_label.text = text
	Audio.play("ui_error", 0.0)
	_message_layer.show()
	_message_ok.grab_focus(true)


func _hide_message() -> void:
	_message_layer.hide()


func _on_go_back() -> void:
	if _current_path == MENU and not _message_layer.visible:
		if not _current_screen.call("go_back"):
			get_tree().quit()
		return
	for pressed: bool in [true, false]:
		var event := InputEventAction.new()
		event.action = &"ui_cancel"
		event.pressed = pressed
		Input.parse_input_event(event)


func _on_joined() -> void:
	show_screen(MATCH if Net.match_running else LOBBY)


func _on_join_failed(reason: String) -> void:
	show_screen(MENU)
	show_message(reason)


func _on_host_left() -> void:
	show_screen(MENU)
	show_message("The host left the game.")


func _on_hosting_lost() -> void:
	show_screen(MENU)
	show_message("The network connection was lost. The game was closed.")


func _apply_dev_flags() -> void:
	var dev_name := DevFlags.get_value("name")
	if Settings.is_valid_name(dev_name):
		Settings.player_name = Settings.clean_name(dev_name)
	if DevFlags.has("touch"):
		Input.emulate_touch_from_mouse = true
	if DevFlags.has("fake-version"):
		Net.game_version = DevFlags.get_value("fake-version")

	var screenshot := DevFlags.get_value("screenshot")
	if not screenshot.is_empty():
		get_tree().create_timer(float(screenshot.get_slice(":", 0))).timeout.connect(
				_save_screenshot.bind(screenshot.get_slice(":", 1)))

	var leave_after := float(DevFlags.get_value("leave-after", "0"))
	if leave_after > 0.0:
		get_tree().create_timer(leave_after).timeout.connect(Net.leave)
	var lose_network_after := float(DevFlags.get_value("lose-network-after", "0"))
	if lose_network_after > 0.0:
		get_tree().create_timer(lose_network_after).timeout.connect(Net.fake_network_loss)

	if DevFlags.has("auto-discover"):
		show_screen(JOIN)
		return
	if shows_intro():
		show_screen(INTRO)
		return
	show_screen(MENU)
	if DevFlags.has("auto-host"):
		var error := Net.host_game(Settings.player_name, DevFlags.has("solo"))
		if error != OK:
			show_message("Could not host a game (error %d)." % error)
			get_tree().quit(1)
	elif DevFlags.has("auto-join"):
		var error := Net.join_game(DevFlags.get_value("auto-join"), Settings.player_name)
		if error != OK:
			show_message("Invalid address.")
	elif Settings.has_rejoin():
		Net.rejoin_saved()


static func shows_intro() -> bool:
	if DevFlags.has("intro") or DevFlags.has("intro-card"):
		return true
	return not Settings.intro_seen and not DevFlags.has("auto-host") and not DevFlags.has("auto-join")


func _save_screenshot(path: String) -> void:
	await RenderingServer.frame_post_draw
	var error := get_viewport().get_texture().get_image().save_png(path)
	print("[Main] screenshot %s (error %d)" % [path, error])
	get_tree().quit()
