class_name BananaPeel
extends Sprite2D

const TEXTURE := preload("res://assets/sprites/banana_peel.png")
const SPIN_SPEED := 14.0
const FADE_TIME := 0.25

var id := 0
var owner_id := 0
var direction := Vector2i.RIGHT
var start_cell := Vector2i.ZERO
var flying := true


func setup(peel_id: int, thrower_id: int, cell: Vector2i, peel_direction: Vector2i) -> void:
	id = peel_id
	owner_id = thrower_id
	start_cell = cell
	direction = peel_direction
	texture = TEXTURE
	position = Items.peel_start(cell)


func _process(delta: float) -> void:
	if flying:
		rotation += SPIN_SPEED * delta


func land(end: Vector2) -> void:
	if not flying:
		return
	flying = false
	position = end
	reset_physics_interpolation()
	var tween := create_tween().set_parallel()
	tween.tween_property(self, "scale", Vector2.ONE * 1.4, FADE_TIME)
	tween.tween_property(self, "modulate:a", 0.0, FADE_TIME)
	tween.chain().tween_callback(queue_free)
