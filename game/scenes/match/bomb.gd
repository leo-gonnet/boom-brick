class_name Bomb
extends Node2D
## A bomb on the arena. Visual only on clients; on the host, [member fuse_left] is
## counted down by the match, which triggers the explosion.

## Seconds between placement and explosion.
const FUSE_TIME := Tuning.BOMB_FUSE

var cell := Vector2i.ZERO
var owner_id := 0
var flame_range := 0
## Host only: seconds left before the explosion.
var fuse_left := FUSE_TIME

var _elapsed := 0.0

@onready var _body: Sprite2D = $Body
@onready var _spark: Sprite2D = $Body/Spark


func setup(bomb_cell: Vector2i, bomb_owner: int, bomb_range: int) -> void:
	cell = bomb_cell
	owner_id = bomb_owner
	flame_range = bomb_range
	position = ArenaGrid.cell_to_world(cell)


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
