class_name TouchControls
extends Control
## On-screen controls for touch screens: a fixed D-pad cross at the bottom left and
## a big bomb button at the bottom right. They press and release the InputMap
## actions (move_*, drop_bomb), so the match reads them exactly like keys. While an
## item is held, the bomb button shows it and its uses (see [method set_item]).
##
## D-pad: a touch anywhere in the left part of the screen gives directions by its
## angle from the cross centre (not only on the drawn arms). Inside a
## [constant DIAGONAL_WEDGE] degree wedge between two arms, both directions are held.
## Sliding the thumb switches at once (no hysteresis). A small dead zone sits at the
## centre.
##
## Shown on touch devices, or with the dev flag --touch. Every held action is released
## when the controls are deactivated or hidden, leave the tree, or the app loses focus.
## Positions follow the display safe area (notches) and keep the screen corners free.

## Half the D-pad width (design pixels): the cross is 250 px across.
const DPAD_RADIUS := 125.0
const ARM_WIDTH := 92.0
## Arm tips are cut at 45 degrees by this much.
const ARM_CHAMFER := 14.0
## No direction closer than this to the D-pad centre.
const DEAD_ZONE := 22.0
## Width in degrees of each diagonal zone (centred between two arms).
const DIAGONAL_WEDGE := 30.0
## Touches starting left of this share of the width belong to the D-pad.
const DPAD_ZONE_SHARE := 0.45
const BOMB_RADIUS := 96.0
## The bomb button reacts well outside its circle: thumbs are not precise.
const BOMB_HIT_RADIUS := 140.0
## Distance from the safe area's left / right edges to the controls.
const SIDE_MARGIN := 40.0
const BOTTOM_MARGIN := 28.0
const INACTIVE_ALPHA := 0.35
const DIRECTION_ACTIONS: Dictionary[Vector2i, StringName] = {
	Vector2i.UP: &"move_up",
	Vector2i.DOWN: &"move_down",
	Vector2i.LEFT: &"move_left",
	Vector2i.RIGHT: &"move_right",
}
const BOMB_ACTION := &"drop_bomb"
const BOMB_TEXTURE := preload("res://assets/sprites/bomb.png")
const PAD_FILL := Color(0.03, 0.1, 0.05, 0.5)
const RING := Color(1.0, 0.97, 0.88, 0.6)
const ARROW := Color(1.0, 0.97, 0.88, 0.75)
const PRESSED_FILL := Color(0.96, 0.58, 0.13, 0.62)
const BOMB_FILL := Color(0.03, 0.1, 0.05, 0.45)
const USES_FILL := Color(0.85, 0.2, 0.1, 0.95)
const USES_RADIUS := 22.0

## False while the local player cannot play (dead, round over, leave dialog open).
var active := true:
	set = set_active

var _pad_index := -1
## Held directions: x and y each in -1..1 (both non-zero on a diagonal).
var _direction := Vector2i.ZERO
var _bomb_index := -1
## Held item icon shown on the bomb button (null: the bomb), and its uses left.
var _item_icon: Texture2D
var _item_uses := 0


## True on touch screens, or when the dev flag --touch is given.
static func is_wanted() -> bool:
	return DisplayServer.is_touchscreen_available() or DevFlags.has("touch")


## Directions held by a touch at [param offset] from the D-pad centre: one arm
## (e.g. (1, 0)), or two in a diagonal wedge (e.g. (1, -1) = right + up).
## ZERO inside the dead zone.
static func dpad_direction(offset: Vector2) -> Vector2i:
	if offset.length() < DEAD_ZONE:
		return Vector2i.ZERO
	var angle := rad_to_deg(offset.angle())
	var from_diagonal := absf(fposmod(angle, 90.0) - 45.0)
	if from_diagonal <= DIAGONAL_WEDGE / 2.0:
		return Vector2i(int(signf(offset.x)), int(signf(offset.y)))
	if absf(offset.x) > absf(offset.y):
		return Vector2i(int(signf(offset.x)), 0)
	return Vector2i(0, int(signf(offset.y)))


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


## Shows [param icon] on the bomb button with [param uses] (null: back to the bomb).
func set_item(icon: Texture2D, uses: int) -> void:
	if icon == _item_icon and uses == _item_uses:
		return
	_item_icon = icon
	_item_uses = uses
	queue_redraw()


## Releases every action held by the controls and forgets the touches.
func release_all() -> void:
	_set_direction(Vector2i.ZERO)
	if _bomb_index != -1:
		Input.action_release(BOMB_ACTION)
	_pad_index = -1
	_bomb_index = -1
	queue_redraw()


## Directions currently held by the D-pad (ZERO when none; see [method dpad_direction]).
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
	if drag.index == _pad_index:
		_set_direction(dpad_direction(drag.position - dpad_center()))
		return true
	return false


## The safe part of the controls' area (notches excluded).
func safe_rect() -> Rect2:
	return ScreenSafe.safe_rect(self, size)


func dpad_center() -> Vector2:
	var safe := safe_rect()
	return Vector2(safe.position.x + SIDE_MARGIN + DPAD_RADIUS, safe.end.y - BOTTOM_MARGIN - DPAD_RADIUS)


func bomb_center() -> Vector2:
	var safe := safe_rect()
	return Vector2(safe.end.x - SIDE_MARGIN - BOMB_RADIUS, safe.end.y - BOTTOM_MARGIN - BOMB_RADIUS)


func _on_touch_down(index: int, point: Vector2) -> bool:
	if not active:
		return false
	if _bomb_index == -1 and point.distance_to(bomb_center()) <= BOMB_HIT_RADIUS:
		_bomb_index = index
		Input.action_press(BOMB_ACTION)
		queue_redraw()
		return true
	if point.x < size.x * DPAD_ZONE_SHARE and _pad_index == -1:
		_pad_index = index
		_set_direction(dpad_direction(point - dpad_center()))
		return true
	return false


func _on_touch_up(index: int) -> bool:
	if index == _pad_index:
		_pad_index = -1
		_set_direction(Vector2i.ZERO)
		return true
	if index == _bomb_index:
		_bomb_index = -1
		Input.action_release(BOMB_ACTION)
		queue_redraw()
		return true
	return false


## Releases the actions no longer wanted, then presses the new ones. The match takes
## the most recently pressed action first, so an arm added by sliding into a
## diagonal becomes the wanted turn.
func _set_direction(direction: Vector2i) -> void:
	if direction == _direction:
		return
	var old := _held_arms(_direction)
	var new := _held_arms(direction)
	for arm: Vector2i in old:
		if not new.has(arm):
			Input.action_release(DIRECTION_ACTIONS[arm])
	for arm: Vector2i in new:
		if not old.has(arm):
			Input.action_press(DIRECTION_ACTIONS[arm])
	_direction = direction
	queue_redraw()


## The single arms of a (possibly diagonal) direction, horizontal first.
static func _held_arms(direction: Vector2i) -> Array[Vector2i]:
	var arms: Array[Vector2i] = []
	if direction.x != 0:
		arms.append(Vector2i(direction.x, 0))
	if direction.y != 0:
		arms.append(Vector2i(0, direction.y))
	return arms


func _draw() -> void:
	_draw_dpad(dpad_center())
	var bomb_pressed := _bomb_index != -1
	var centre := bomb_center()
	draw_circle(centre, BOMB_RADIUS, PRESSED_FILL if bomb_pressed else BOMB_FILL)
	draw_circle(centre, BOMB_RADIUS, RING, false, 4.0, true)
	var icon_size := BOMB_RADIUS * (1.15 if bomb_pressed else 1.3)
	var icon_rect := Rect2(centre - Vector2.ONE * icon_size / 2.0, Vector2.ONE * icon_size)
	draw_texture_rect(BOMB_TEXTURE if _item_icon == null else _item_icon, icon_rect, false, Color(1, 1, 1, 0.9))
	if _item_icon != null:
		var badge := centre + Vector2.ONE * BOMB_RADIUS * 0.62
		draw_circle(badge, USES_RADIUS, USES_FILL)
		draw_circle(badge, USES_RADIUS, RING, false, 3.0, true)
		var font := get_theme_default_font()
		var font_size := 30
		var text := str(_item_uses)
		var text_size := font.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size)
		var baseline := badge + Vector2(-text_size.x / 2.0, font.get_ascent(font_size) - text_size.y / 2.0)
		draw_string(font, baseline, text, HORIZONTAL_ALIGNMENT_LEFT, -1, font_size, Color.WHITE)


func _draw_dpad(centre: Vector2) -> void:
	# One polygon for the whole cross (no darker overlap in the middle).
	var outline := PackedVector2Array()
	for arm: Vector2i in [Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT, Vector2i.UP]:
		var arm_points := _arm_points(centre, arm)
		for index: int in range(0, arm_points.size() - 1):
			outline.append(arm_points[index])
	draw_colored_polygon(outline, PAD_FILL)
	for arm: Vector2i in _held_arms(_direction):
		draw_colored_polygon(_arm_points(centre, arm), PRESSED_FILL)
	var closed := outline.duplicate()
	closed.append(outline[0])
	draw_polyline(closed, RING, 3.0, true)
	draw_circle(centre, DEAD_ZONE, Color(RING, 0.25))
	for arm: Vector2i in DIRECTION_ACTIONS:
		var forward := Vector2(arm)
		var side := Vector2(-forward.y, forward.x)
		var base := centre + forward * DPAD_RADIUS * 0.62
		var arrow := PackedVector2Array([
			base + forward * 22.0,
			base - forward * 8.0 + side * 24.0,
			base - forward * 8.0 - side * 24.0,
		])
		draw_colored_polygon(arrow, ARROW)


## Outline of one arm, from the hub edge to the chamfered tip (6 points).
static func _arm_points(centre: Vector2, arm: Vector2i) -> PackedVector2Array:
	var forward := Vector2(arm)
	var side := Vector2(-forward.y, forward.x)
	var half := ARM_WIDTH / 2.0
	return PackedVector2Array([
		centre + forward * half - side * half,
		centre + forward * (DPAD_RADIUS - ARM_CHAMFER) - side * half,
		centre + forward * DPAD_RADIUS - side * (half - ARM_CHAMFER),
		centre + forward * DPAD_RADIUS + side * (half - ARM_CHAMFER),
		centre + forward * (DPAD_RADIUS - ARM_CHAMFER) + side * half,
		centre + forward * half + side * half,
	])
