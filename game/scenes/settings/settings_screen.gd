extends Control

signal navigate_requested(scene_path: String)

const VOLUME_STEP := 10

@onready var _music_value: Label = %MusicValue
@onready var _sfx_value: Label = %SfxValue
@onready var _touch_button: Button = %TouchButton
@onready var _vibration_row: Control = %VibrationRow
@onready var _vibration_button: Button = %VibrationButton
@onready var _back_button: Button = %BackButton


func _ready() -> void:
	(%MusicDown as Button).pressed.connect(_change_volumes.bind(-VOLUME_STEP, 0))
	(%MusicUp as Button).pressed.connect(_change_volumes.bind(VOLUME_STEP, 0))
	(%SfxDown as Button).pressed.connect(_change_volumes.bind(0, -VOLUME_STEP))
	(%SfxUp as Button).pressed.connect(_change_volumes.bind(0, VOLUME_STEP))
	_touch_button.button_pressed = Settings.touch_controls
	_touch_button.toggled.connect(_on_touch_toggled)
	_vibration_button.button_pressed = Settings.vibration
	_vibration_button.toggled.connect(_on_vibration_toggled)
	# Only phones vibrate.
	_vibration_row.visible = OS.has_feature("mobile")
	_back_button.pressed.connect(_go_back)
	resized.connect(ScreenSafe.place_in_corner.bind(_back_button, false, false))
	ScreenSafe.place_in_corner.call_deferred(_back_button, false, false)
	_show_values()
	_back_button.grab_focus(true)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_go_back()


func _change_volumes(music_step: int, sfx_step: int) -> void:
	Settings.set_volumes(Settings.music_volume + music_step, Settings.sfx_volume + sfx_step)
	_show_values()


func _on_touch_toggled(enabled: bool) -> void:
	Settings.set_touch_controls(enabled)
	_show_values()


func _on_vibration_toggled(enabled: bool) -> void:
	Settings.set_vibration(enabled)
	# A short buzz confirms it is on.
	Settings.vibrate(Settings.VIBRATION_WIN_MS)
	_show_values()


func _show_values() -> void:
	_music_value.text = str(Settings.music_volume)
	_sfx_value.text = str(Settings.sfx_volume)
	_touch_button.text = "On" if Settings.touch_controls else "Off"
	_vibration_button.text = "On" if Settings.vibration else "Off"


func _go_back() -> void:
	navigate_requested.emit(Main.MENU)
