class_name Crab
extends Sprite2D

const TEXTURE := preload("res://assets/sprites/reef_crab.png")
const SCARF := preload("res://assets/sprites/reef_crab_scarf.png")
# Just behind the bomb on its back.
const SORT_LIFT := Bomb.SORT_LIFT + 1.0
const BURNT_COLOR := Color(0.25, 0.22, 0.26)
const SCUTTLE_SPEED := 9.0
const SCUTTLE_ANGLE := 0.14
const LEAVE_TIME := 0.6

var cell := Vector2i.ZERO
var direction := Vector2i.ZERO
var speed := Tuning.CRAB_WALK_SPEED
var pause_left := Tuning.CRAB_RISE_TIME
var bomb_id := 0
var target_id := Crabs.NOBODY

var _at := Vector2.ZERO
var _phase := 0.0
var _scarf := Sprite2D.new()
var _marker: TargetMarker


func setup(start: Vector2i) -> void:
	texture = TEXTURE
	offset.y = SORT_LIFT
	_scarf.texture = SCARF
	_scarf.offset.y = SORT_LIFT
	_scarf.hide()
	add_child(_scarf)
	cell = start
	_place(ArenaGrid.cell_to_world(start))
	reset_physics_interpolation()
	self_modulate.a = 0.0
	scale = Vector2(1.0, 0.0)
	var rise := create_tween().set_parallel()
	rise.tween_property(self, "self_modulate:a", 1.0, Tuning.CRAB_RISE_TIME * 0.3)
	rise.tween_property(self, "scale", Vector2.ONE, Tuning.CRAB_RISE_TIME) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func is_on_centre() -> bool:
	return _at == ArenaGrid.cell_to_world(cell)


func is_carrying() -> bool:
	return bomb_id != 0


func drawn_cell() -> Vector2i:
	return ArenaGrid.world_to_cell(_at)


func walk(delta: float) -> void:
	pause_left = maxf(pause_left - delta, 0.0)
	var target := ArenaGrid.cell_to_world(cell)
	# A step that comes late over Wi-Fi is caught up.
	var behind := maxf(_at.distance_to(target) / ArenaGrid.CELL_SIZE, 1.0)
	_show_walk(_at.move_toward(target, speed * behind * ArenaGrid.CELL_SIZE * delta))


func ride_under(bomb: Bomb, delta: float) -> void:
	pause_left = maxf(pause_left - delta, 0.0)
	cell = bomb.cell
	_show_walk(bomb.position)


func chase(player: Player, color: Color) -> void:
	drop_marker()
	target_id = player.peer_id
	_scarf.modulate = color
	_scarf.show()
	_marker = TargetMarker.new()
	player.add_child(_marker)
	_marker.start(color)


func drop_marker() -> void:
	if is_instance_valid(_marker):
		_marker.queue_free()


## Burnt by a blast, or back into the sand when the walls close in.
func leave(burnt: bool) -> void:
	drop_marker()
	var tween := create_tween()
	if burnt:
		modulate = BURNT_COLOR
		tween.tween_property(self, "modulate:a", 0.0, LEAVE_TIME).set_ease(Tween.EASE_IN)
	else:
		tween.tween_property(self, "scale:y", 0.0, LEAVE_TIME)
	tween.tween_callback(queue_free)


func _show_walk(to: Vector2) -> void:
	_phase += to.distance_to(_at) / ArenaGrid.CELL_SIZE * SCUTTLE_SPEED
	skew = sin(_phase) * SCUTTLE_ANGLE if to != _at else 0.0
	_place(to)


func _place(to: Vector2) -> void:
	_at = to
	position = to - Vector2(0.0, SORT_LIFT)
