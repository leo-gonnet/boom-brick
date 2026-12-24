class_name Bomb
extends Node2D

const CARRIED_LIFT := 23.0
const CARRIED_GROWTH := 0.45
# The bomb sorts almost a full player reach above its centre: a player still overlapping it
# (on it, free to walk back) draws in front, and only one blocked above it goes behind.
const SORT_LIFT := ArenaGrid.CELL_SIZE / 2.0 + Movement.RADIUS - 1.0

var id := 0
var cell := Vector2i.ZERO
var owner_id := 0
var flame_range := 0
var fuse_time := Tuning.BOMB_FUSE
var fuse_left := fuse_time
var sliding := false
var slide_direction := Vector2i.ZERO
var slide_end := Vector2i.ZERO
var drifting := false
var drift_speed := Conveyor.SPEED
var carried := false
var previous_cell := Vector2i.ZERO

var _elapsed := 0.0

@onready var _sort: Node2D = $Sort
@onready var _body: Sprite2D = $Sort/Body
@onready var _spark: Sprite2D = $Sort/Body/Spark


func _ready() -> void:
	_sort.position.y = -SORT_LIFT
	_body.position.y = SORT_LIFT


func setup(bomb_id: int, bomb_cell: Vector2i, bomb_owner: int, bomb_range: int) -> void:
	id = bomb_id
	cell = bomb_cell
	previous_cell = bomb_cell
	owner_id = bomb_owner
	flame_range = bomb_range
	position = ArenaGrid.cell_to_world(cell)
	reset_physics_interpolation()


func start_slide(direction: Vector2i, end: Vector2i) -> void:
	position = ArenaGrid.cell_to_world(cell)
	reset_physics_interpolation()
	drifting = false
	sliding = true
	slide_direction = direction
	slide_end = end


func stop_slide() -> void:
	sliding = false
	position = ArenaGrid.cell_to_world(cell)
	reset_physics_interpolation()


## On a crab's back: the fuse starts again, longer, and the blast grows.
func set_carried() -> void:
	carried = true
	fuse_time = Tuning.CRAB_FUSE
	fuse_left = fuse_time
	_elapsed = 0.0
	flame_range = Crabs.carried_range(flame_range)
	_body.position.y = SORT_LIFT - CARRIED_LIFT


func is_moving() -> bool:
	return sliding or drifting


func age() -> float:
	return _elapsed


func _process(delta: float) -> void:
	_elapsed += delta
	var progress := clampf(_elapsed / fuse_time, 0.0, 1.0)
	var appear := 1.0 if carried else minf(_elapsed / 0.12, 1.0)
	var frequency := lerpf(7.0, 26.0, progress * progress)
	var amplitude := lerpf(0.04, 0.12, progress)
	var pulse := 1.0 + amplitude * sin(_elapsed * frequency)
	var grow := 0.9 + (CARRIED_GROWTH if carried else 0.12) * progress
	_body.scale = Vector2(pulse, 2.0 - pulse) * grow * appear
	_spark.rotation = randf() * TAU
	_spark.scale = Vector2.ONE * randf_range(0.75, 1.25)
	_body.modulate = Color.WHITE.lerp(Color(1.0, 0.6, 0.55), progress * progress * (0.5 + 0.5 * sin(_elapsed * 30.0)))
