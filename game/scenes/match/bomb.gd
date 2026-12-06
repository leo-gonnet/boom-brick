class_name Bomb
extends Node2D
## A bomb on the arena. Visual only on clients; on the host, [member fuse_left] is
## counted down by the match, which triggers the explosion.
## A pushed bomb slides, and a bomb on water drifts with the current: the match moves
## [member position] toward the centre of [member cell] and decides at each cell
## centre what happens next (see [BombSlide] and [Conveyor]).

## Seconds between placement and explosion.
const FUSE_TIME := Tuning.BOMB_FUSE

## Network id, given by the host (unique within the match).
var id := 0
## Logical cell: where the bomb rests, or the cell a sliding bomb is moving into.
## Collisions and explosions use it.
var cell := Vector2i.ZERO
var owner_id := 0
var flame_range := 0
## Host only: seconds left before the explosion.
var fuse_left := FUSE_TIME
var sliding := false
var slide_direction := Vector2i.ZERO
## Cell where the slide is planned to stop (the host may stop it earlier).
var slide_end := Vector2i.ZERO
## Carried by the river toward the centre of [member cell].
var drifting := false
## Cell the bomb last left: a flame there still catches it while it moves on.
var previous_cell := Vector2i.ZERO

var _elapsed := 0.0

@onready var _body: Sprite2D = $Body
@onready var _spark: Sprite2D = $Body/Spark


func setup(bomb_id: int, bomb_cell: Vector2i, bomb_owner: int, bomb_range: int) -> void:
	id = bomb_id
	cell = bomb_cell
	previous_cell = bomb_cell
	owner_id = bomb_owner
	flame_range = bomb_range
	position = ArenaGrid.cell_to_world(cell)


## Starts a slide from the centre of the current cell toward [param end].
func start_slide(direction: Vector2i, end: Vector2i) -> void:
	position = ArenaGrid.cell_to_world(cell)
	drifting = false
	sliding = true
	slide_direction = direction
	slide_end = end


## Stops the slide on the centre of the current cell.
func stop_slide() -> void:
	sliding = false
	position = ArenaGrid.cell_to_world(cell)


func is_moving() -> bool:
	return sliding or drifting


## Seconds since the bomb appeared on this peer.
func age() -> float:
	return _elapsed


func _process(delta: float) -> void:
	_elapsed += delta
	var progress := clampf(_elapsed / FUSE_TIME, 0.0, 1.0)
	# Pop in, then pulse faster and bigger as the fuse burns down.
	var appear := minf(_elapsed / 0.12, 1.0)
	var frequency := lerpf(7.0, 26.0, progress * progress)
	var amplitude := lerpf(0.04, 0.12, progress)
	var pulse := 1.0 + amplitude * sin(_elapsed * frequency)
	var grow := 0.9 + 0.12 * progress
	_body.scale = Vector2(pulse, 2.0 - pulse) * grow * appear
	_spark.rotation = randf() * TAU
	_spark.scale = Vector2.ONE * randf_range(0.75, 1.25)
	_body.modulate = Color.WHITE.lerp(Color(1.0, 0.6, 0.55), progress * progress * (0.5 + 0.5 * sin(_elapsed * 30.0)))
