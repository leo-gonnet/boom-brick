class_name Crab
extends Sprite2D

const TEXTURE := preload("res://assets/sprites/reef_crab.png")
# Just behind the bomb on its back.
const SORT_LIFT := Bomb.SORT_LIFT + 1.0
const DAZED_COLOR := Color(0.32, 0.3, 0.34)
const SCUTTLE_SPEED := 9.0
const SCUTTLE_ANGLE := 0.14

var cell := Vector2i.ZERO
var direction := Vector2i.ZERO
var speed := Tuning.CRAB_WALK_SPEED
var pause_left := 0.0
var bomb_id := 0

var _at := Vector2.ZERO
var _phase := 0.0


func setup(start: Vector2i) -> void:
	texture = TEXTURE
	offset.y = SORT_LIFT
	cell = start
	_place(ArenaGrid.cell_to_world(start))
	reset_physics_interpolation()


func is_on_centre() -> bool:
	return _at == ArenaGrid.cell_to_world(cell)


func is_carrying() -> bool:
	return bomb_id != 0


func walk(delta: float) -> void:
	pause_left = maxf(pause_left - delta, 0.0)
	var target := ArenaGrid.cell_to_world(cell)
	# A step that comes late over Wi-Fi is caught up.
	var behind := maxf(_at.distance_to(target) / ArenaGrid.CELL_SIZE, 1.0)
	_show_walk(_at.move_toward(target, speed * behind * ArenaGrid.CELL_SIZE * delta))
	modulate = DAZED_COLOR if pause_left > Tuning.CRAB_GRAB_TIME else Color.WHITE


func ride_under(bomb: Bomb, delta: float) -> void:
	pause_left = maxf(pause_left - delta, 0.0)
	cell = bomb.cell
	_show_walk(bomb.position)


func daze() -> void:
	bomb_id = 0
	pause_left = Tuning.CRAB_DAZE_TIME


func _show_walk(to: Vector2) -> void:
	_phase += to.distance_to(_at) / ArenaGrid.CELL_SIZE * SCUTTLE_SPEED
	skew = sin(_phase) * SCUTTLE_ANGLE if to != _at else 0.0
	_place(to)


func _place(to: Vector2) -> void:
	_at = to
	position = to - Vector2(0.0, SORT_LIFT)
