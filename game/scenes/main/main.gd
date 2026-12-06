class_name Main
extends Control
## Entry scene and screen router.
##
## Main stays loaded for the whole run. It shows one screen at a time as a child of
## its [code]Screen[/code] node, so the match root is always at
## [code]/root/Main/Screen/Match[/code] on every peer (stable RPC paths).[br]
## - Net signals decide the network-driven moves: joined -> Lobby, left / join failed /
##   host left -> Menu (with a message), match started -> Match, match ended -> Results.[br]
## - A screen asks for a local move (Menu -> Join, Results -> Lobby...) by emitting
##   [code]navigate_requested(scene_path: String)[/code] with one of the constants below.[br]
## - [method show_message] shows a modal message over any screen.[br]
## - The Android back button acts like Escape (ui_cancel) on every screen; on the
##   menu it quits. The screen stays on during a match.

const MENU := "res://scenes/menu/menu.tscn"
const JOIN := "res://scenes/join/join.tscn"
const LOBBY := "res://scenes/lobby/lobby.tscn"
const RESULTS := "res://scenes/results/results.tscn"
const MATCH := "res://scenes/match/match.tscn"
const BACKGROUND_PATH := "res://assets/sprites/menu_background.png"

var _current_screen: Node
var _current_path := ""

@onready var _background: TextureRect = $Background
@onready var _screen_slot: Control = $Screen
@onready var _message_layer: Control = $MessageLayer
@onready var _message_label: Label = %MessageLabel
@onready var _message_ok: Button = %MessageOk


func _ready() -> void:
	get_tree().set_quit_on_go_back(false)
	_background.texture = load_texture(BACKGROUND_PATH)
	_message_ok.pressed.connect(_hide_message)
	Net.joined.connect(show_screen.bind(LOBBY))
	Net.left.connect(show_screen.bind(MENU))
	Net.join_failed.connect(_on_join_failed)
	Net.host_left.connect(_on_host_left)
	Net.match_started.connect(show_screen.bind(MATCH))
	Net.match_ended.connect(show_screen.bind(RESULTS))
	_apply_dev_flags()


func _input(event: InputEvent) -> void:
	if not _message_layer.visible:
		return
	if event.is_action_pressed("ui_cancel") or event.is_action_pressed("ui_accept"):
		_hide_message()
		get_viewport().set_input_as_handled()


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_GO_BACK_REQUEST:
		_on_go_back()


## Loads a texture if the file exists, else returns null (art may be missing).
static func load_texture(path: String) -> Texture2D:
	if not ResourceLoader.exists(path):
		return null
	return load(path) as Texture2D


## Replaces the current screen with the scene at [param scene_path].
func show_screen(scene_path: String) -> void:
	if _current_screen != null:
		# Remove first, so the new screen gets the same node name.
		_screen_slot.remove_child(_current_screen)
		_current_screen.queue_free()
	var scene := load(scene_path) as PackedScene
	_current_screen = scene.instantiate()
	if _current_screen.has_signal("navigate_requested"):
		_current_screen.connect("navigate_requested", show_screen)
	_current_path = scene_path
	_screen_slot.add_child(_current_screen)
	_background.visible = scene_path != MATCH
	DisplayServer.screen_set_keep_on(scene_path == MATCH)
	print("[Main] screen: %s" % scene_path.get_file().get_basename())


## Shows a modal message with an OK button.
func show_message(text: String) -> void:
	print("[Main] message: %s" % text)
	_message_label.text = text
	_message_layer.show()
	_message_ok.grab_focus()


func _hide_message() -> void:
	_message_layer.hide()


## Android back button: quits from the menu, else behaves like Escape, so each screen
## reacts as usual (close the message, go back, leave dialog in the match).
func _on_go_back() -> void:
	if _current_path == MENU and not _message_layer.visible:
		get_tree().quit()
		return
	for pressed: bool in [true, false]:
		var event := InputEventAction.new()
		event.action = &"ui_cancel"
		event.pressed = pressed
		Input.parse_input_event(event)


func _on_join_failed(reason: String) -> void:
	show_screen(MENU)
	show_message(reason)


func _on_host_left() -> void:
	show_screen(MENU)
	show_message("The host left the game.")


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

	if DevFlags.has("auto-discover"):
		show_screen(JOIN)
		return
	show_screen(MENU)
	if DevFlags.has("auto-host"):
		var error := Net.host_game(Settings.player_name)
		if error != OK:
			show_message("Could not host a game (error %d)." % error)
	elif DevFlags.has("auto-join"):
		var error := Net.join_game(DevFlags.get_value("auto-join"), Settings.player_name)
		if error != OK:
			show_message("Invalid address.")


## Dev flag --screenshot: saves the screen to [param path], then quits.
func _save_screenshot(path: String) -> void:
	await RenderingServer.frame_post_draw
	var error := get_viewport().get_texture().get_image().save_png(path)
	print("[Main] screenshot %s (error %d)" % [path, error])
	get_tree().quit()
