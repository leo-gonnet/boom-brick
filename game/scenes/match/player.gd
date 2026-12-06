class_name Player
extends Node2D
## A player character on the arena. Display only: the match moves the local player
## (see [method set_local_state]) and feeds remote players with network snapshots
## (see [method push_snapshot]), which are shown slightly in the past and
## interpolated, so they move smoothly despite network jitter.
## Item visuals (held item badge, confusion stars, eating, hammer swing) are driven by
## the match from host messages.

## Sprite sheet frame order (also the facing values sent over the network).
enum Facing { DOWN, UP, LEFT, RIGHT }
enum Action { NONE, EAT, WIND_UP, SMASH }

const SHEETS: Array[Texture2D] = [
	preload("res://assets/sprites/player_red.png"),
	preload("res://assets/sprites/player_blue.png"),
	preload("res://assets/sprites/player_green.png"),
	preload("res://assets/sprites/player_yellow.png"),
]
## Remote players are shown this many milliseconds in the past.
const INTERPOLATION_DELAY_MS := 100.0
## Two snapshots further apart than this are not interpolated (teleport).
const SNAP_DISTANCE := 1.5 * ArenaGrid.CELL_SIZE
const MAX_SNAPSHOTS := 30
const DEATH_PUFF_TIME := 0.8
const SKATE_PATH := "res://assets/sprites/skateboard_ride.png"
## Where the skateboard sits under the monkey's feet.
const SKATE_OFFSET := Vector2(0.0, 24.0)
## How far a rider's body is raised, in world units.
const RIDE_LIFT := 5.0
const DIRECTIONS: Array[Vector2i] = [Vector2i.DOWN, Vector2i.UP, Vector2i.LEFT, Vector2i.RIGHT]
const STARS_TEXTURE := preload("res://assets/sprites/confused_stars.png")
const BANANA_TEXTURE := preload("res://assets/sprites/banana_held.png")
const HAMMER_TEXTURE := preload("res://assets/sprites/hammer_swing.png")
const STARS_FRAMES := 4
const STARS_FPS := 10.0
const STARS_OFFSET := Vector2(0.0, -38.0)
const BADGE_OFFSET := Vector2(27.0, -20.0)
const BADGE_SIZE := 24.0
## Banana held at the mouth, per facing (DOWN, UP, LEFT, RIGHT).
const MOUTH_OFFSETS: Array[Vector2] = [Vector2(0.0, 6.0), Vector2(0.0, -4.0), Vector2(-16.0, 4.0),
		Vector2(16.0, 4.0)]
const CHOMPS_PER_SECOND := 9.0
## Hammer sheet frames (drawn held to the right): raised, mid, smash.
const HAMMER_FRAMES := 3
const HAMMER_REACH := 30.0
const SMASH_SHOW_TIME := 0.25

var peer_id := 0
var is_local := false
var alive := true
var facing := Facing.DOWN
## Newest known position: the local position, or the newest snapshot for a
## remote player. The host decides deaths and pickups from it.
var latest_position := Vector2.ZERO

var _snapshot_times: Array[float] = []
var _snapshot_positions: Array[Vector2] = []
var _snapshot_facings: Array[int] = []
## Local clock minus sender clock, smallest seen (best estimate of the latency floor).
var _clock_offset := INF
var _walk_time := 0.0
var _last_drawn_position := Vector2.ZERO
var _skate: Node2D
var _action := Action.NONE
var _action_time := 0.0
var _action_length := 0.0
var _action_facing := Facing.DOWN
var _stars_time := 0.0
var _badge := Node2D.new()
var _badge_icon := Sprite2D.new()
var _badge_uses := Label.new()
var _stars := Sprite2D.new()
var _banana := Sprite2D.new()
var _hammer := Sprite2D.new()

@onready var _body: Sprite2D = $Body
@onready var _dead: Sprite2D = $Dead


func setup(id: int, color_index: int, spawn: Vector2, local: bool) -> void:
	peer_id = id
	is_local = local
	position = spawn
	latest_position = spawn
	_last_drawn_position = spawn
	_body.texture = SHEETS[clampi(color_index, 0, SHEETS.size() - 1)]
	_make_item_nodes()


## Shows or hides the skateboard under the player.
func set_skate(on: bool) -> void:
	if on and _skate == null:
		_skate = _make_skate()
		_skate.position = SKATE_OFFSET
		add_child(_skate)
		move_child(_skate, 0)
	if _skate != null:
		_skate.visible = on and alive


## Shows the held item badge by the head ([constant PowerUp.Kind.NONE] hides it), with
## the uses left when more than one.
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


## Starts the eating ([constant PowerUp.Kind.BANANA]) or hammer wind-up animation,
## facing [param direction], for [param duration] seconds.
func start_item_action(kind: PowerUp.Kind, direction: Vector2i, duration: float) -> void:
	if not alive:
		return
	stop_item_action()
	_action_facing = maxi(DIRECTIONS.find(direction), 0) as Facing
	_action_time = 0.0
	_action_length = duration
	if kind == PowerUp.Kind.BANANA:
		_action = Action.EAT
		_banana.show()
	elif kind == PowerUp.Kind.HAMMER:
		_action = Action.WIND_UP
		_place_hammer()
		_hammer.show()


## The hammer hits: smash frame for a moment.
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
	_banana.hide()
	_hammer.hide()
	_body.rotation = 0.0


## Local player only: new position and facing computed by the match.
func set_local_state(new_position: Vector2, new_facing: Facing) -> void:
	position = new_position
	latest_position = new_position
	facing = new_facing


## Remote player only: a snapshot received from its owner.
## [param sender_time_ms] is the owner's clock when it sent the snapshot.
func push_snapshot(snapshot_position: Vector2, snapshot_facing: int, sender_time_ms: float) -> void:
	_clock_offset = minf(_clock_offset, Time.get_ticks_msec() - sender_time_ms)
	if not _snapshot_times.is_empty() and sender_time_ms <= _snapshot_times.back():
		return
	_snapshot_times.append(sender_time_ms)
	_snapshot_positions.append(snapshot_position)
	_snapshot_facings.append(clampi(snapshot_facing, 0, Facing.size() - 1))
	if _snapshot_times.size() > MAX_SNAPSHOTS:
		_snapshot_times.pop_front()
		_snapshot_positions.pop_front()
		_snapshot_facings.pop_front()
	latest_position = snapshot_position


## Shows the death puff, then hides the player.
func die() -> void:
	if not alive:
		return
	alive = false
	_body.hide()
	if _skate != null:
		_skate.hide()
	stop_item_action()
	_badge.hide()
	_stars.hide()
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
	var moved := position.distance_to(_last_drawn_position) > 0.05
	_last_drawn_position = position
	_body.frame = facing
	if _stars.visible:
		_stars_time += delta
		_stars.frame = int(_stars_time * STARS_FPS) % STARS_FRAMES
	if _action != Action.NONE:
		_animate_item_action(delta)
		return
	var riding := _skate != null and _skate.visible
	var lift := RIDE_LIFT if riding else 0.0
	# Small hop and squash while walking; a rider glides instead.
	if moved and not riding:
		_walk_time += delta
		var hop := absf(sin(_walk_time * 14.0))
		_body.position.y = -hop * 4.0
		_body.scale = Vector2(1.0 - 0.04 * hop, 1.0 + 0.04 * hop)
	else:
		_walk_time = 0.0
		_body.position.y = -lift
		_body.scale = Vector2.ONE


func _animate_item_action(delta: float) -> void:
	_action_time += delta
	var progress := clampf(_action_time / maxf(_action_length, 0.001), 0.0, 1.0)
	_body.position.y = -RIDE_LIFT if _skate != null and _skate.visible else 0.0
	match _action:
		Action.EAT:
			_body.frame = _action_facing
			var chomp := absf(sin(_action_time * CHOMPS_PER_SECOND * PI))
			_body.scale = Vector2(1.0 + 0.05 * chomp, 1.0 - 0.05 * chomp)
			_banana.position = MOUTH_OFFSETS[_action_facing] + Vector2(0.0, -2.0 * chomp)
			# Seen from behind, the banana is hidden by the head.
			_banana.visible = _action_facing != Facing.UP
			_banana.scale = Vector2.ONE * (1.0 + 0.25 * chomp) * (1.0 - 0.45 * progress)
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


## Puts the hammer in front of the player for [member _action_facing]: the sheet is
## drawn held to the right, so it is mirrored for LEFT and turned for UP and DOWN.
func _place_hammer() -> void:
	var direction := Vector2(DIRECTIONS[_action_facing])
	_hammer.position = direction * HAMMER_REACH + Vector2(0.0, -6.0)
	_hammer.flip_h = _action_facing == Facing.LEFT
	_hammer.rotation = 0.0 if direction.x != 0.0 else direction.angle()
	_hammer.frame = 0


func _make_item_nodes() -> void:
	_stars.texture = STARS_TEXTURE
	_stars.hframes = STARS_FRAMES
	_stars.position = STARS_OFFSET
	_banana.texture = BANANA_TEXTURE
	_hammer.texture = HAMMER_TEXTURE
	_hammer.hframes = HAMMER_FRAMES
	_badge.position = BADGE_OFFSET
	_badge_uses.position = Vector2(2.0, -4.0)
	_badge_uses.add_theme_font_size_override("font_size", 16)
	_badge_uses.add_theme_color_override("font_outline_color", Color.BLACK)
	_badge_uses.add_theme_constant_override("outline_size", 5)
	_badge.add_child(_badge_icon)
	_badge.add_child(_badge_uses)
	for node: CanvasItem in [_stars, _banana, _hammer, _badge]:
		node.hide()
		add_child(node)


func _interpolate() -> void:
	var count := _snapshot_times.size()
	if count == 0:
		return
	var render_time := Time.get_ticks_msec() - _clock_offset - INTERPOLATION_DELAY_MS
	# Newest snapshot not newer than render_time.
	var index := count - 1
	while index > 0 and _snapshot_times[index] > render_time:
		index -= 1
	if index == count - 1 or _snapshot_times[index] > render_time:
		# Nothing newer to move to (or everything is in the future): hold.
		var held := count - 1 if index == count - 1 else 0
		position = _snapshot_positions[held]
		facing = _snapshot_facings[held] as Facing
		return
	var from := _snapshot_positions[index]
	var to := _snapshot_positions[index + 1]
	facing = _snapshot_facings[index + 1] as Facing
	if from.distance_to(to) > SNAP_DISTANCE:
		position = to
		return
	var span := _snapshot_times[index + 1] - _snapshot_times[index]
	var weight := clampf((render_time - _snapshot_times[index]) / span, 0.0, 1.0)
	position = from.lerp(to, weight)


static func _make_skate() -> Node2D:
	if ResourceLoader.exists(SKATE_PATH):
		var sprite := Sprite2D.new()
		sprite.texture = load(SKATE_PATH) as Texture2D
		return sprite
	var board := Polygon2D.new()
	board.color = Color(0.55, 0.3, 0.15)
	board.polygon = PackedVector2Array([Vector2(-26, -4), Vector2(26, -4), Vector2(30, 0), Vector2(26, 4),
			Vector2(-26, 4), Vector2(-30, 0)])
	return board
