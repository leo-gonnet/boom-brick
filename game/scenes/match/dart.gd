class_name Dart
extends Sprite2D
## A blowgun dart in flight. The host decides where it stops and whom it hits.

const TEXTURE := preload("res://assets/sprites/dart.png")
const STICK_TIME := 0.2
const FADE_TIME := 0.2

var id := 0
var owner_id := 0
var direction := Vector2i.RIGHT
var start_cell := Vector2i.ZERO
var flying := true


func setup(dart_id: int, shooter_id: int, from: Vector2, dart_direction: Vector2i) -> void:
	id = dart_id
	owner_id = shooter_id
	start_cell = ArenaGrid.world_to_cell(from)
	direction = dart_direction
	texture = TEXTURE
	rotation = Vector2(dart_direction).angle()
	position = from
	reset_physics_interpolation()


## Stops the dart at `end`: it quivers a moment where it struck, then fades.
func land(end: Vector2) -> void:
	if not flying:
		return
	flying = false
	position = end
	reset_physics_interpolation()
	var tween := create_tween()
	tween.tween_property(self, "rotation", rotation + 0.25, STICK_TIME * 0.5).set_trans(Tween.TRANS_SINE)
	tween.tween_property(self, "rotation", rotation, STICK_TIME * 0.5).set_trans(Tween.TRANS_SINE)
	tween.tween_property(self, "modulate:a", 0.0, FADE_TIME)
	tween.tween_callback(queue_free)
