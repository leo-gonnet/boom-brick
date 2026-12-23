class_name Player
extends Node2D

enum Facing { DOWN, UP, LEFT, RIGHT }
enum Action { NONE, BLOW, WIND_UP, SMASH, THROW }

const COLOR_FILES: Array[String] = ["red", "blue", "green", "yellow"]
const BOT_LEVEL_FILES: Array[String] = ["easy", "normal", "hard"]
const INTERPOLATION_DELAY_MS := 100.0
const SNAP_DISTANCE := 1.5 * ArenaGrid.CELL_SIZE
const MAX_SNAPSHOTS := 30
const DEATH_PUFF_TIME := 0.8
const CHEER_HEIGHT := 14.0
const CHEER_HOPS := 3
const CHEER_HOP_TIME := 0.36
const SKATE_PATH := "res://assets/sprites/skateboard_ride.png"
const SKATE_OFFSET := Vector2(0.0, 29.0)
const SKATE_ROLL_FPS := 12.0
const RIDE_LIFT := 5.0
const DIRECTIONS: Array[Vector2i] = [Vector2i.DOWN, Vector2i.UP, Vector2i.LEFT, Vector2i.RIGHT]
const STARS_TEXTURE := preload("res://assets/sprites/confused_stars.png")
const BLOWGUN_TEXTURE := preload("res://assets/sprites/blowgun_held.png")
const HAMMER_TEXTURE := preload("res://assets/sprites/hammer_swing.png")
const STARS_FRAMES := 4
const ZZZ_TEXTURE := preload("res://assets/sprites/sleep_zzz.png")
const ZZZ_FRAMES := 4
const ZZZ_FPS := 5.0
const ZZZ_OFFSET := Vector2(14.0, -40.0)
const SLEEP_TILT := 0.22
const SLEEP_BREATH := 0.04
const STARS_FPS := 10.0
const STARS_OFFSET := Vector2(0.0, -38.0)
const BADGE_OFFSET := Vector2(27.0, -20.0)
const CROWN_OFFSET := Vector2(0.0, -31.0)
const BADGE_SIZE := 24.0
const MOUTH_OFFSETS: Array[Vector2] = [Vector2(0.0, 6.0), Vector2(0.0, -4.0), Vector2(-16.0, 4.0),
		Vector2(16.0, 4.0)]
const BLOWGUN_REACH := 18.0
const BLOWGUN_KICK := 5.0
const HAMMER_FRAMES := 3
const HAMMER_REACH := 30.0
const SMASH_SHOW_TIME := 0.25
const THROW_LEAN := 6.0
# Keeps the walk cycle steady across frames without a physics step.
const WALK_HOLD := 0.15
const WALKING_FLAG := 4
const BUBBLE_FLAG := 8
const FACING_BITS := 3

var peer_id := 0
var is_local := false
var alive := true
var facing := Facing.DOWN
var latest_position := Vector2.ZERO
var color_index := 0
var in_bubble := false
## `in_bubble` is what this screen shows, a little late for remote monkeys; this is the last word heard.
var latest_in_bubble := false

var _snapshot_times: Array[float] = []
var _snapshot_positions: Array[Vector2] = []
var _snapshot_facings: Array[int] = []
var _clock_offset := INF
var _walk_time := 0.0
var _roll_time := 0.0
var _ride_bob := 0.0
var _walk_hold := 0.0
var _skate: Node2D
var _action := Action.NONE
var _action_time := 0.0
var _action_length := 0.0
var _action_facing := Facing.DOWN
var _stars_time := 0.0
var _badge: Node2D
var _badge_icon: Sprite2D
var _badge_uses: Label
var _stars: Sprite2D
var _zzz: Sprite2D
var _zzz_time := 0.0
var _blowgun: Sprite2D
var _hammer: Sprite2D
var _you_marker: YouMarker
var _crown: Crown
var _cheer_time := 0.0
var _cheer_length := 0.0

@onready var _body: Sprite2D = $Body
@onready var _dead: Sprite2D = $Dead


func _ready() -> void:
	_make_item_nodes()


static func sheet_path(seat_color: int, bot_level: int) -> String:
	var color := COLOR_FILES[clampi(seat_color, 0, COLOR_FILES.size() - 1)]
	if bot_level < 0 or bot_level >= BOT_LEVEL_FILES.size():
		return "res://assets/sprites/player_%s.png" % color
	return "res://assets/sprites/player_%s_bot_%s.png" % [color, BOT_LEVEL_FILES[bot_level]]


func setup(id: int, seat_color: int, bot_level: int, spawn: Vector2, local: bool) -> void:
	peer_id = id
	color_index = seat_color
	is_local = local
	position = spawn
	latest_position = spawn
	set_bot_level(bot_level)
	# Remote players are placed every frame (_interpolate); the others move in the physics step.
	physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_INHERIT if local \
			else PHYSICS_INTERPOLATION_MODE_OFF
	reset_physics_interpolation()


func show_you_marker(color: Color) -> void:
	_you_marker = YouMarker.new()
	add_child(_you_marker)
	_you_marker.start(color, position.y >= ArenaGrid.HEIGHT * ArenaGrid.CELL_SIZE / 2.0)


func fade_you_marker() -> void:
	if is_instance_valid(_you_marker):
		_you_marker.finish()


func set_bot_level(bot_level: int) -> void:
	_body.texture = load(sheet_path(color_index, bot_level)) as Texture2D


func set_skate(on: bool) -> void:
	if on and _skate == null:
		_skate = _make_skate()
		_skate.position = SKATE_OFFSET
		add_child(_skate)
		move_child(_skate, 0)
	if _skate != null:
		_skate.visible = on and alive


func set_held_item(kind: PowerUp.Kind, uses: int) -> void:
	_badge.visible = kind != PowerUp.Kind.NONE and alive
	if kind != PowerUp.Kind.NONE:
		var icon := PowerUpItem.icon(kind)
		_badge_icon.texture = icon
		_badge_icon.scale = Vector2.ONE * BADGE_SIZE / maxf(icon.get_width(), 1.0)
	_badge_uses.text = str(uses) if uses > 1 else ""


func set_confused(on: bool) -> void:
	if on and not _stars.visible:
		_stars_time = 0.0
	_stars.visible = on and alive
	# The confused stars spin where the crown sits.
	if _crown != null:
		_crown.visible = alive and not _stars.visible


func set_asleep(on: bool) -> void:
	if on and not _zzz.visible:
		_zzz_time = 0.0
	_zzz.visible = on and alive
	if not _zzz.visible:
		_body.rotation = 0.0


func set_crown(on: bool) -> void:
	if on and _crown == null:
		_crown = Crown.new()
		_crown.position = CROWN_OFFSET
		# On the body, so the crown hops, leans and tilts with the monkey's head.
		_body.add_child(_crown)
	if _crown != null:
		_crown.visible = on and alive


func start_item_action(kind: PowerUp.Kind, direction: Vector2i, duration: float) -> void:
	if not alive:
		return
	stop_item_action()
	_action_facing = maxi(DIRECTIONS.find(direction), 0) as Facing
	_action_time = 0.0
	_action_length = duration
	if kind == PowerUp.Kind.BLOWGUN:
		_action = Action.BLOW
		_place_blowgun()
		_blowgun.show()
	elif kind == PowerUp.Kind.HAMMER:
		_action = Action.WIND_UP
		_place_hammer()
		_hammer.show()
	elif kind == PowerUp.Kind.PINEAPPLE:
		_action = Action.THROW


func smash() -> void:
	if not alive:
		return
	if _action != Action.WIND_UP:
		stop_item_action()
		_place_hammer()
	_action = Action.SMASH
	_action_time = 0.0
	_action_length = SMASH_SHOW_TIME
	_hammer.frame = HAMMER_FRAMES - 1
	_hammer.show()


func stop_item_action() -> void:
	_action = Action.NONE
	_blowgun.hide()
	_hammer.hide()
	_body.rotation = 0.0
	_body.position.x = 0.0


func set_driven_here(local: bool) -> void:
	is_local = local
	position = latest_position
	physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_INHERIT if local \
			else PHYSICS_INTERPOLATION_MODE_OFF
	reset_snapshots()
	reset_physics_interpolation()


## Forgets the received positions: the next ones come from another sender, with another clock.
func reset_snapshots() -> void:
	_snapshot_times.clear()
	_snapshot_positions.clear()
	_snapshot_facings.clear()
	_clock_offset = INF
	set_in_bubble(false)


func set_local_state(new_position: Vector2, new_facing: Facing) -> void:
	if new_position != position and is_instance_valid(_you_marker):
		_you_marker.fade_now()
	position = new_position
	latest_position = new_position
	facing = new_facing


func mark_walking() -> void:
	_walk_hold = WALK_HOLD


func sync_facing() -> int:
	return facing | (WALKING_FLAG if _walk_hold > 0.0 else 0) | (BUBBLE_FLAG if in_bubble else 0)


func set_in_bubble(on: bool) -> void:
	in_bubble = on
	latest_in_bubble = on


func clock_offset() -> float:
	return _clock_offset


func push_snapshot(snapshot_position: Vector2, snapshot_facing: int, sender_time_ms: float) -> void:
	_clock_offset = minf(_clock_offset, Time.get_ticks_msec() - sender_time_ms)
	if not _snapshot_times.is_empty() and sender_time_ms <= _snapshot_times.back():
		return
	_snapshot_times.append(sender_time_ms)
	_snapshot_positions.append(snapshot_position)
	_snapshot_facings.append(snapshot_facing & (FACING_BITS | WALKING_FLAG | BUBBLE_FLAG))
	if _snapshot_times.size() > MAX_SNAPSHOTS:
		_snapshot_times.pop_front()
		_snapshot_positions.pop_front()
		_snapshot_facings.pop_front()
	latest_position = snapshot_position
	latest_in_bubble = snapshot_facing & BUBBLE_FLAG != 0


## Out of a tunnel, the drawn position is still at the other end for a moment.
func skip_to_latest_jump() -> void:
	if position.distance_to(latest_position) > SNAP_DISTANCE:
		position = latest_position


func cheer(seconds: float) -> void:
	_cheer_time = 0.0
	_cheer_length = maxi(1, roundi(seconds / CHEER_HOP_TIME)) * CHEER_HOP_TIME


func die() -> void:
	if not alive:
		return
	alive = false
	set_in_bubble(false)
	_body.hide()
	if _skate != null:
		_skate.hide()
	stop_item_action()
	_badge.hide()
	_stars.hide()
	_zzz.hide()
	if _crown != null:
		_crown.hide()
	if is_instance_valid(_you_marker):
		_you_marker.queue_free()
	_dead.show()
	_dead.scale = Vector2.ONE * 0.5
	var tween := create_tween()
	tween.tween_property(_dead, "scale", Vector2.ONE * 1.15, 0.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(_dead, "modulate:a", 0.0, DEATH_PUFF_TIME - 0.2)
	tween.tween_callback(hide)


func _process(delta: float) -> void:
	if not alive:
		return
	if not is_local:
		_interpolate()
	var moved := _walk_hold > 0.0
	_walk_hold -= delta
	_body.frame = facing
	if _cheer_time < _cheer_length:
		_cheer_time += delta
		_body.frame = Facing.DOWN
		_body.position.y = -CHEER_HEIGHT * absf(sin(_cheer_time / CHEER_HOP_TIME * PI))
		_body.scale = Vector2.ONE
		return
	if _stars.visible:
		_stars_time += delta
		_stars.frame = int(_stars_time * STARS_FPS) % STARS_FRAMES
	if _zzz.visible:
		_zzz_time += delta
		_zzz.frame = int(_zzz_time * ZZZ_FPS) % ZZZ_FRAMES
		# A hammer wound up before falling asleep still lands on the host, so show the swing.
		if _action == Action.NONE:
			var breath := sin(_zzz_time * 3.0)
			_body.rotation = SLEEP_TILT
			_body.position.y = 0.0
			_body.scale = Vector2(1.0 + SLEEP_BREATH * breath, 1.0 - SLEEP_BREATH * breath)
			return
	if _action != Action.NONE:
		_animate_item_action(delta)
		return
	var riding := _skate != null and _skate.visible
	if riding:
		_animate_skate(moved, delta)
	var lift := RIDE_LIFT if riding else 0.0
	if moved and not riding:
		_walk_time += delta
		var hop := absf(sin(_walk_time * 14.0))
		_body.position.y = -hop * 4.0
		_body.scale = Vector2(1.0 - 0.04 * hop, 1.0 + 0.04 * hop)
	else:
		_walk_time = 0.0
		_body.position.y = -lift + _ride_bob
		_body.scale = Vector2.ONE


func _animate_skate(moving: bool, delta: float) -> void:
	var sprite := _skate as Sprite2D
	if sprite == null:
		return
	_roll_time = _roll_time + delta if moving else 0.0
	var phase := int(_roll_time * SKATE_ROLL_FPS) % 2
	sprite.frame_coords = Vector2i(facing, phase)
	_ride_bob = float(phase) if moving else 0.0
	sprite.position.y = SKATE_OFFSET.y + _ride_bob


func _animate_item_action(delta: float) -> void:
	_action_time += delta
	var progress := clampf(_action_time / maxf(_action_length, 0.001), 0.0, 1.0)
	_body.position.y = -RIDE_LIFT if _skate != null and _skate.visible else 0.0
	match _action:
		Action.BLOW:
			_body.frame = _action_facing
			var puff := 1.0 - progress
			_body.scale = Vector2(1.0 + 0.08 * puff, 1.0 - 0.05 * puff)
			var direction := Vector2(DIRECTIONS[_action_facing])
			_blowgun.position = MOUTH_OFFSETS[_action_facing] + direction * (BLOWGUN_REACH - BLOWGUN_KICK * puff)
			if progress >= 1.0:
				stop_item_action()
		Action.WIND_UP:
			_body.frame = _action_facing
			_body.scale = Vector2(1.0 - 0.04 * progress, 1.0 + 0.04 * progress)
			_hammer.frame = 0 if progress < 0.5 else 1
		Action.SMASH:
			_body.scale = Vector2(1.06, 0.94)
			if progress >= 1.0:
				stop_item_action()
		Action.THROW:
			_body.frame = _action_facing
			var swing := sin(progress * PI)
			var lean := Vector2(DIRECTIONS[_action_facing]) * THROW_LEAN * swing
			_body.position.x = lean.x
			_body.position.y += lean.y
			_body.scale = Vector2(1.0 + 0.08 * swing, 1.0 - 0.08 * swing) if progress < 0.35 \
					else Vector2(1.0 - 0.05 * swing, 1.0 + 0.07 * swing)
			if progress >= 1.0:
				stop_item_action()


func _place_blowgun() -> void:
	var direction := Vector2(DIRECTIONS[_action_facing])
	_blowgun.position = MOUTH_OFFSETS[_action_facing] + direction * BLOWGUN_REACH
	_blowgun.rotation = direction.angle()
	move_child(_blowgun, _body.get_index() if _action_facing == Facing.UP else get_child_count() - 1)


func _place_hammer() -> void:
	var direction := Vector2(DIRECTIONS[_action_facing])
	_hammer.position = direction * HAMMER_REACH + Vector2(0.0, -6.0)
	_hammer.flip_h = _action_facing == Facing.LEFT
	_hammer.rotation = 0.0 if direction.x != 0.0 else direction.angle()
	_hammer.frame = 0


func _make_item_nodes() -> void:
	_badge = Node2D.new()
	_badge_icon = Sprite2D.new()
	_badge_uses = Label.new()
	_stars = Sprite2D.new()
	_zzz = Sprite2D.new()
	_zzz.texture = ZZZ_TEXTURE
	_zzz.hframes = ZZZ_FRAMES
	_zzz.position = ZZZ_OFFSET
	_blowgun = Sprite2D.new()
	_hammer = Sprite2D.new()
	_stars.texture = STARS_TEXTURE
	_stars.hframes = STARS_FRAMES
	_stars.position = STARS_OFFSET
	_blowgun.texture = BLOWGUN_TEXTURE
	_hammer.texture = HAMMER_TEXTURE
	_hammer.hframes = HAMMER_FRAMES
	_badge.position = BADGE_OFFSET
	_badge_uses.position = Vector2(2.0, -4.0)
	_badge_uses.add_theme_font_size_override("font_size", 16)
	_badge_uses.add_theme_color_override("font_outline_color", Color.BLACK)
	_badge_uses.add_theme_constant_override("outline_size", 5)
	_badge.add_child(_badge_icon)
	_badge.add_child(_badge_uses)
	for node: CanvasItem in [_stars, _zzz, _blowgun, _hammer, _badge]:
		node.hide()
		add_child(node)


func _interpolate() -> void:
	var count := _snapshot_times.size()
	if count == 0:
		return
	var render_time := Time.get_ticks_msec() - _clock_offset - INTERPOLATION_DELAY_MS
	var index := count - 1
	while index > 0 and _snapshot_times[index] > render_time:
		index -= 1
	if index == count - 1 or _snapshot_times[index] > render_time:
		var held := count - 1 if index == count - 1 else 0
		position = _snapshot_positions[held]
		# A held snapshot is not movement: no walking bit, or a player whose updates
		# stopped mid-walk (round end, wifi gap) would walk in place.
		_apply_facing(_snapshot_facings[held], false)
		return
	var from := _snapshot_positions[index]
	var to := _snapshot_positions[index + 1]
	_apply_facing(_snapshot_facings[index + 1])
	if from.distance_to(to) > SNAP_DISTANCE:
		position = to
		return
	var span := _snapshot_times[index + 1] - _snapshot_times[index]
	var weight := clampf((render_time - _snapshot_times[index]) / span, 0.0, 1.0)
	position = from.lerp(to, weight)


func _apply_facing(value: int, walking: bool = true) -> void:
	facing = (value & FACING_BITS) as Facing
	in_bubble = value & BUBBLE_FLAG != 0
	if walking and value & WALKING_FLAG:
		mark_walking()


static func facing_of(direction: Vector2i) -> Facing:
	match direction:
		Vector2i.UP:
			return Facing.UP
		Vector2i.LEFT:
			return Facing.LEFT
		Vector2i.RIGHT:
			return Facing.RIGHT
	return Facing.DOWN


static func direction_of(facing_value: Facing) -> Vector2i:
	return DIRECTIONS[facing_value]


static func _make_skate() -> Node2D:
	if ResourceLoader.exists(SKATE_PATH):
		var sprite := Sprite2D.new()
		sprite.texture = load(SKATE_PATH) as Texture2D
		sprite.hframes = 4
		sprite.vframes = 2
		return sprite
	var board := Polygon2D.new()
	board.color = Color(0.55, 0.3, 0.15)
	board.polygon = PackedVector2Array([Vector2(-26, -4), Vector2(26, -4), Vector2(30, 0), Vector2(26, 4),
			Vector2(-26, 4), Vector2(-30, 0)])
	return board


class Crown:
	extends Node2D

	const WIDTH := 24.0
	const HEIGHT := 15.0
	const FILL := Color(1.0, 0.82, 0.25)
	const EDGE := Color(0.35, 0.15, 0.02)
	const JEWEL := Color(0.85, 0.15, 0.2)

	func _draw() -> void:
		var half := WIDTH / 2.0
		var points := PackedVector2Array([
			Vector2(-half, HEIGHT / 2.0), Vector2(-half, -HEIGHT / 2.0), Vector2(-half / 2.0, 0.0),
			Vector2(0.0, -HEIGHT / 2.0 - 2.0), Vector2(half / 2.0, 0.0), Vector2(half, -HEIGHT / 2.0),
			Vector2(half, HEIGHT / 2.0)])
		draw_colored_polygon(points, FILL)
		points.append(points[0])
		draw_polyline(points, EDGE, 2.0, true)
		draw_circle(Vector2(0.0, HEIGHT / 4.0), 2.5, JEWEL)
