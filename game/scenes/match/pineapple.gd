class_name FlyingPineapple
extends Node2D

const TEXTURE := preload("res://assets/sprites/pineapple.png")
const SPIN_SPEED := 9.0
const SHADOW_OFFSET := Vector2(0.0, 0.3 * ArenaGrid.CELL_SIZE)
const SHADOW_RADIUS := 15.0
const SHADOW_COLOR := Color(0.1, 0.05, 0.1, 0.3)
const FADE_TIME := 0.2

var _from := Vector2.ZERO
var _to := Vector2.ZERO
var _elapsed := 0.0
var _flying := true
var _fruit := Sprite2D.new()


func _ready() -> void:
	# Flies in _process.
	physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_OFF


func setup(from: Vector2, landing: Vector2i, elapsed: float) -> void:
	_from = from
	_to = ArenaGrid.cell_to_world(landing)
	_elapsed = elapsed
	_fruit.texture = TEXTURE
	add_child(_fruit)
	_place()


func cancel() -> void:
	if not _flying:
		return
	_flying = false
	var tween := create_tween()
	tween.tween_property(self, "modulate:a", 0.0, FADE_TIME)
	tween.tween_callback(queue_free)


func _process(delta: float) -> void:
	if not _flying:
		return
	_elapsed += delta
	if _elapsed >= Tuning.PINEAPPLE_FLIGHT:
		queue_free()
		return
	_place()


func _place() -> void:
	var progress := _elapsed / Tuning.PINEAPPLE_FLIGHT
	position = Items.arc_ground(_from, _to, progress)
	_fruit.position.y = -Items.arc_height(progress)
	_fruit.rotation = _elapsed * SPIN_SPEED * signf(_to.x - _from.x + 0.1)
	queue_redraw()


func _draw() -> void:
	var lift := Items.arc_height(_elapsed / Tuning.PINEAPPLE_FLIGHT) / Items.ARC_HEIGHT
	draw_set_transform(SHADOW_OFFSET, 0.0, Vector2(1.0, 0.45))
	draw_circle(Vector2.ZERO, SHADOW_RADIUS * (1.0 - 0.35 * lift), SHADOW_COLOR)
