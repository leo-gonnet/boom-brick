extends Control

signal navigate_requested(scene_path: String)

const FADE_SECONDS := 0.25
const START_DELAY := 0.3
const LOOP_PAUSE := 1.2
const NUDGE_DELAY := 2.5
const NUDGE_SCALE := 1.1
const NUDGE_TIME := 0.35
const ACTIVE_DOT := Color(1.0, 0.82, 0.25)
const IDLE_DOT := Color(1.0, 0.97, 0.88)
const DOT_BORDER := Color(0.35, 0.15, 0.02)
const DOT_SIZE := 14
const ACTIVE_DOT_WIDTH := 34
const DOT_BORDER_WIDTH := 3
const TOUCH_CONTROLS_SCENE := preload("res://scenes/match/touch_controls.tscn")
const OPEN_MAP: PackedStringArray = [".......", ".#.#.#.", "......."]


class Card:
	var caption: String
	var hint: String
	var scene: Callable
	var hint_icon: Texture2D

	func _init(card_caption: String, card_hint: String, card_scene: Callable,
			card_hint_icon: Texture2D = null) -> void:
		caption = card_caption
		hint = card_hint
		scene = card_scene
		hint_icon = card_hint_icon


var _cards: Array[Card] = []
var _index := -1
var _stage: IntroStage
var _nudge: Tween
var _controls: TouchControls

@onready var _card_box: Control = %CardBox
@onready var _stage_slot: Control = %StageSlot
@onready var _caption: Label = %Caption
@onready var _hint: Label = %Hint
@onready var _hint_icon: TextureRect = %HintIcon
@onready var _dots: HBoxContainer = %Dots
@onready var _next_button: Button = %NextButton
@onready var _skip_button: Button = %SkipButton


func _ready() -> void:
	var touch := TouchControls.is_wanted()
	if touch:
		_controls = TOUCH_CONTROLS_SCENE.instantiate() as TouchControls
		_controls.demo = true
		add_child(_controls)
		move_child(_controls, 0)
	_cards = [
		Card.new("Move", "Hold an arrow on the pad" if touch else "Arrows or WASD", _move_scene),
		Card.new("Bomb the bricks", "Tap the bomb button" if touch else "Space", _bomb_scene),
		Card.new("More bombs", "Drop more at once with", _more_bombs_scene,
				PowerUpItem.icon(PowerUp.Kind.BOMB)),
		Card.new("Bigger blast", "Flames reach further with", _bigger_blast_scene,
				PowerUpItem.icon(PowerUp.Kind.FLAME)),
		Card.new("Survive!", "Last monkey standing wins", _survive_scene),
	]
	for i: int in _cards.size():
		var dot := Panel.new()
		dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
		dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		_dots.add_child(dot)
	_next_button.pressed.connect(_show_next)
	_next_button.resized.connect(func() -> void: _next_button.pivot_offset = _next_button.size / 2.0)
	_skip_button.pressed.connect(_finish)
	resized.connect(ScreenSafe.place_in_corner.bind(_skip_button, true, false))
	ScreenSafe.place_in_corner.call_deferred(_skip_button, true, false)
	_index = clampi(int(DevFlags.get_value("intro-card", "1")), 1, _cards.size()) - 2
	_show_next()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		_finish()


func _show_next() -> void:
	_index += 1
	if _index >= _cards.size():
		_finish()
		return
	var card := _cards[_index]
	_caption.text = card.caption
	_hint.text = card.hint
	_hint_icon.texture = card.hint_icon
	_hint_icon.visible = card.hint_icon != null
	for i: int in _dots.get_child_count():
		_style_dot(_dots.get_child(i) as Panel, i == _index)
	var last := _index == _cards.size() - 1
	_next_button.text = "Play!" if last else "Next ›"
	_skip_button.visible = not last
	_next_button.grab_focus(true)
	_play_scene()
	_card_box.modulate = Color.TRANSPARENT
	create_tween().tween_property(_card_box, "modulate", Color.WHITE, FADE_SECONDS)
	_start_nudge()


func _play_scene() -> void:
	if _stage != null:
		_stage.queue_free()
	_stage = IntroStage.new()
	if _controls != null:
		_controls.draws_pad = _index == 0
		_controls.draws_bomb = _index == 1
		_controls.visible = _controls.draws_pad or _controls.draws_bomb
		_controls.show_press(Vector2i.ZERO, false)
		if _controls.visible:
			_stage.controls = _controls
	_stage_slot.add_child(_stage)
	var length: float = _cards[_index].scene.call(_stage)
	_stage_slot.custom_minimum_size = _stage.pixel_size()
	_stage.at(length + LOOP_PAUSE, _play_scene)


## The current card's dot is a wider gold pill; every dot has a dark border to read on the bright sky.
func _style_dot(dot: Panel, active: bool) -> void:
	var style := StyleBoxFlat.new()
	style.bg_color = ACTIVE_DOT if active else IDLE_DOT
	style.border_color = DOT_BORDER
	style.set_border_width_all(DOT_BORDER_WIDTH)
	style.set_corner_radius_all(DOT_SIZE)
	dot.add_theme_stylebox_override("panel", style)
	dot.custom_minimum_size = Vector2(ACTIVE_DOT_WIDTH if active else DOT_SIZE, DOT_SIZE)


## The Next button waits a moment, then pulses to draw the eye.
func _start_nudge() -> void:
	if _nudge != null:
		_nudge.kill()
	_next_button.scale = Vector2.ONE
	_nudge = _next_button.create_tween().set_loops()
	_nudge.tween_interval(NUDGE_DELAY)
	for i: int in 2:
		_nudge.tween_property(_next_button, "scale", Vector2.ONE * NUDGE_SCALE, NUDGE_TIME) \
				.set_trans(Tween.TRANS_SINE)
		_nudge.tween_property(_next_button, "scale", Vector2.ONE, NUDGE_TIME).set_trans(Tween.TRANS_SINE)


func _finish() -> void:
	if _index > _cards.size():
		return
	_index = _cards.size() + 1
	Settings.mark_intro_seen()
	navigate_requested.emit(Main.MENU)


func _move_scene(stage: IntroStage) -> float:
	stage.build(OPEN_MAP)
	var monkey := stage.add_monkey("red", Vector2i(0, 0), Vector2i.RIGHT)
	var path: Array[Vector2i] = [Vector2i(2, 0), Vector2i(2, 2), Vector2i(0, 2), Vector2i(0, 0)]
	return stage.walk(monkey, path, START_DELAY)


func _bomb_scene(stage: IntroStage) -> float:
	stage.build(["...B...", ".#B#.#.", "......."])
	var monkey := stage.add_monkey("red", Vector2i(0, 0), Vector2i.RIGHT)
	var bomb_cell := Vector2i(2, 0)
	var time := stage.walk(monkey, [bomb_cell], START_DELAY)
	stage.at(time, stage.drop_bomb.bind(bomb_cell, Tuning.BASE_FLAME_RANGE))
	stage.walk(monkey, [Vector2i(0, 0), Vector2i(0, 2)], time)
	return time + IntroStage.FUSE_TIME


func _more_bombs_scene(stage: IntroStage) -> float:
	stage.build([".....B.", ".#B#.#.", "......."])
	stage.add_power_up(Vector2i(1, 0), PowerUp.Kind.BOMB)
	var monkey := stage.add_monkey("red", Vector2i(0, 0), Vector2i.RIGHT)
	var time := stage.walk(monkey, [Vector2i(1, 0), Vector2i(2, 0)], START_DELAY)
	stage.at(time, stage.drop_bomb.bind(Vector2i(2, 0), Tuning.BASE_FLAME_RANGE))
	time = stage.walk(monkey, [Vector2i(4, 0)], time)
	stage.at(time, stage.drop_bomb.bind(Vector2i(4, 0), Tuning.BASE_FLAME_RANGE))
	stage.walk(monkey, [Vector2i(4, 2)], time)
	return time + IntroStage.FUSE_TIME


func _bigger_blast_scene(stage: IntroStage) -> float:
	stage.build(["B......", ".#.#.#.", "..B...."])
	stage.add_power_up(Vector2i(4, 0), PowerUp.Kind.FLAME)
	var monkey := stage.add_monkey("red", Vector2i(6, 0), Vector2i.LEFT)
	var bomb_cell := Vector2i(2, 0)
	var time := stage.walk(monkey, [Vector2i(4, 0), bomb_cell], START_DELAY)
	stage.at(time, stage.drop_bomb.bind(bomb_cell, Tuning.BASE_FLAME_RANGE + 1))
	stage.walk(monkey, [Vector2i(4, 0), Vector2i(4, 2)], time)
	return time + IntroStage.FUSE_TIME


func _survive_scene(stage: IntroStage) -> float:
	stage.build(OPEN_MAP)
	var winner := stage.add_monkey("red", Vector2i(6, 2), Vector2i.UP)
	var loser := stage.add_monkey("blue", Vector2i(0, 2), Vector2i.UP)
	var bomb_cell := Vector2i(4, 0)
	var time := stage.walk(winner, [Vector2i(6, 0), bomb_cell], START_DELAY)
	stage.at(time, stage.drop_bomb.bind(bomb_cell, Tuning.BASE_FLAME_RANGE))
	stage.walk(winner, [Vector2i(6, 0), Vector2i(6, 1)], time)
	var blast := time + IntroStage.FUSE_TIME
	# The loser reaches the flame cell just before the blast.
	stage.walk(loser, [Vector2i(0, 0), Vector2i(3, 0)], blast - 5 * IntroStage.STEP_TIME - 0.1)
	stage.at(blast + IntroStage.DEATH_TIME, stage.cheer.bind(winner))
	return blast + IntroStage.DEATH_TIME + 1.0
