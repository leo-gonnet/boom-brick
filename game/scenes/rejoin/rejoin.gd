extends Control
## Shown while this phone reconnects to a match, or waits for the next round to join it.

signal navigate_requested(scene_path: String)

@onready var _title: Label = %Title
@onready var _status: Label = %Status
@onready var _back_button: Button = %BackButton


func _ready() -> void:
	_back_button.pressed.connect(_cancel)
	resized.connect(ScreenSafe.place_in_corner.bind(_back_button, false, false))
	ScreenSafe.place_in_corner.call_deferred(_back_button, false, false)
	Net.join_waiting.connect(_refresh)
	_refresh()
	_back_button.grab_focus(true)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_cancel()


func _refresh() -> void:
	if Net.is_held():
		_title.text = "Waiting for the next round"
		_status.text = "The match is running. You join it when this round ends."
	else:
		_title.text = "Reconnecting..."
		_status.text = "Trying to reach the game at %s.\nYour seat and score are kept." % Net.join_address()
	print("[Rejoin] %s" % _title.text)


func _cancel() -> void:
	if Net.is_connecting() or Net.is_reconnecting():
		Net.leave()  # Main shows the menu
		return
	navigate_requested.emit(Main.MENU)
