class_name TouchControls
extends Control
## On-screen controls for touch screens: a floating joystick on the left half of the
## screen and a bomb button at the bottom right. They press and release the InputMap
## actions (move_*, drop_bomb), so the match reads them exactly like keys.
##
## Shown on touch devices, or with the dev flag --touch. Every held action is released
## when the controls are deactivated or hidden, leave the tree, or the app loses focus.

const JOYSTICK_RADIUS := 90.0
const KNOB_RADIUS := 38.0
const BOMB_RADIUS := 70.0
## The bomb button reacts a bit outside its circle: thumbs are not precise.
const BOMB_HIT_SCALE := 1.35
const EDGE_MARGIN := 24.0
## Below this share of the joystick radius, the stick gives no direction.
const DEAD_ZONE := 0.2
## To switch to the other axis, it must beat the current one by this factor
## (so the direction does not flicker on diagonals).
const HYSTERESIS := 1.3
const INACTIVE_ALPHA := 0.35
const DIRECTION_ACTIONS: Dictionary[Vector2i, StringName] = {
	Vector2i.UP: &"move_up",
	Vector2i.DOWN: &"move_down",
	Vector2i.LEFT: &"move_left",
	Vector2i.RIGHT: &"move_right",
}
const BOMB_ACTION := &"drop_bomb"
const BOMB_TEXTURE := preload("res://assets/sprites/bomb.png")
const BASE_FILL := Color(0.03, 0.1, 0.05, 0.35)
const RING := Color(1.0, 0.97, 0.88, 0.55)
const KNOB_FILL := Color(1.0, 0.97, 0.88, 0.6)
const BOMB_FILL := Color(0.03, 0.1, 0.05, 0.45)
const BOMB_PRESSED_FILL := Color(0.96, 0.58, 0.13, 0.6)

## False while the local player cannot play (dead, round over, leave dialog open).
var active := true:
	set = set_active

var _stick_index := -1
var _stick_center := Vector2.ZERO
## Knob position relative to the stick centre, clamped to the radius.
var _knob_offset := Vector2.ZERO
var _direction := Vector2i.ZERO
var _bomb_index := -1


## True on touch screens, or when the dev flag --touch is given.
static func is_wanted() -> bool:
	return DisplayServer.is_touchscreen_available() or DevFlags.has("touch")


## One of the 4 directions for a stick pushed by [param offset] (joystick of
## [param radius]). [param current] is the direction given so far: it is kept until
## the other axis clearly wins (hysteresis). ZERO inside the dead zone.
static func pick_direction(offset: Vector2, radius: float, current: Vector2i) -> Vector2i:
	if offset.length() < radius * DEAD_ZONE:
		return Vector2i.ZERO
	var dominant := Vector2i(int(signf(offset.x)), 0)
	if absf(offset.y) > absf(offset.x):
		dominant = Vector2i(0, int(signf(offset.y)))
	if current != Vector2i.ZERO and current != dominant:
		var along := offset.dot(Vector2(current))
		var across := absf(offset.y) if current.y == 0 else absf(offset.x)
		if along > 0.0 and along * HYSTERESIS >= across:
			return current
	return dominant


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = is_wanted()
	resized.connect(queue_redraw)


func _notification(what: int) -> void:
	match what:
		NOTIFICATION_EXIT_TREE, NOTIFICATION_APPLICATION_FOCUS_OUT, NOTIFICATION_APPLICATION_PAUSED, \
				NOTIFICATION_WM_WINDOW_FOCUS_OUT:
			release_all()
		NOTIFICATION_VISIBILITY_CHANGED:
			if not is_visible_in_tree():
				release_all()


func _input(event: InputEvent) -> void:
	handle_event(event)


func set_active(value: bool) -> void:
	active = value
	if not active:
		release_all()
	modulate.a = 1.0 if active else INACTIVE_ALPHA


## Releases every action held by the controls and forgets the touches.
func release_all() -> void:
	_set_direction(Vector2i.ZERO)
	if _bomb_index != -1:
		Input.action_release(BOMB_ACTION)
	_stick_index = -1
	_bomb_index = -1
	_knob_offset = Vector2.ZERO
	queue_redraw()


## Direction currently pressed by the joystick (ZERO when none).
func get_direction() -> Vector2i:
	return _direction


## Handles a touch or drag event (viewport coordinates). Returns true if it was used.
func handle_event(event: InputEvent) -> bool:
	if not is_visible_in_tree() or not (event is InputEventScreenTouch or event is InputEventScreenDrag):
		return false
	var local := make_input_local(event)
	if local is InputEventScreenTouch:
		var touch := local as InputEventScreenTouch
		if touch.pressed:
			return _on_touch_down(touch.index, touch.position)
		return _on_touch_up(touch.index)
	var drag := local as InputEventScreenDrag
	if drag.index == _stick_index:
		_move_stick(drag.position)
		return true
	return false


## Centre of the joystick when nobody touches it (bottom left).
func idle_stick_center() -> Vector2:
	return Vector2(EDGE_MARGIN + JOYSTICK_RADIUS, size.y - EDGE_MARGIN - JOYSTICK_RADIUS)


func bomb_center() -> Vector2:
	return Vector2(size.x - EDGE_MARGIN - BOMB_RADIUS, size.y - EDGE_MARGIN - BOMB_RADIUS)


func _on_touch_down(index: int, point: Vector2) -> bool:
	if not active:
		return false
	if point.x < size.x / 2.0:
		if _stick_index != -1:
			return false
		_stick_index = index
		_stick_center = point
		_move_stick(point)
		return true
	if _bomb_index == -1 and point.distance_to(bomb_center()) <= BOMB_RADIUS * BOMB_HIT_SCALE:
		_bomb_index = index
		Input.action_press(BOMB_ACTION)
		queue_redraw()
		return true
	return false


func _on_touch_up(index: int) -> bool:
	if index == _stick_index:
		_stick_index = -1
		_knob_offset = Vector2.ZERO
		_set_direction(Vector2i.ZERO)
		queue_redraw()
		return true
	if index == _bomb_index:
		_bomb_index = -1
		Input.action_release(BOMB_ACTION)
		queue_redraw()
		return true
	return false


func _move_stick(point: Vector2) -> void:
	_knob_offset = (point - _stick_center).limit_length(JOYSTICK_RADIUS)
	_set_direction(pick_direction(point - _stick_center, JOYSTICK_RADIUS, _direction))
	queue_redraw()


## Swaps the pressed move action. Release first, then press: the match takes the
## most recently pressed action, so the new one wins either way.
func _set_direction(direction: Vector2i) -> void:
	if direction == _direction:
		return
	if _direction != Vector2i.ZERO:
		Input.action_release(DIRECTION_ACTIONS[_direction])
	_direction = direction
	if _direction != Vector2i.ZERO:
		Input.action_press(DIRECTION_ACTIONS[_direction])


func _draw() -> void:
	var held := _stick_index != -1
	var stick_center := _stick_center if held else idle_stick_center()
	var stick_alpha := 1.0 if held else 0.6
	draw_circle(stick_center, JOYSTICK_RADIUS, _faded(BASE_FILL, stick_alpha))
	draw_circle(stick_center, JOYSTICK_RADIUS, _faded(RING, stick_alpha), false, 3.0, true)
	draw_circle(stick_center + _knob_offset, KNOB_RADIUS, _faded(KNOB_FILL, stick_alpha))
	draw_circle(stick_center + _knob_offset, KNOB_RADIUS, _faded(RING, stick_alpha), false, 2.0, true)

	var bomb_pressed := _bomb_index != -1
	var centre := bomb_center()
	draw_circle(centre, BOMB_RADIUS, BOMB_PRESSED_FILL if bomb_pressed else BOMB_FILL)
	draw_circle(centre, BOMB_RADIUS, RING, false, 3.0, true)
	var icon_size := BOMB_RADIUS * (1.15 if bomb_pressed else 1.25)
	var icon_rect := Rect2(centre - Vector2.ONE * icon_size / 2.0, Vector2.ONE * icon_size)
	draw_texture_rect(BOMB_TEXTURE, icon_rect, false, Color(1, 1, 1, 0.9))


static func _faded(colour: Color, alpha: float) -> Color:
	return Color(colour, colour.a * alpha)
