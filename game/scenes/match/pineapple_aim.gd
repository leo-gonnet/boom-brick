class_name PineappleAim
extends Node2D

const MARKER_TEXTURE := preload("res://assets/sprites/pineapple_target.png")
const DOTS := 9
const DOT_RADIUS := 3.5
const DOT_OUTLINE := 1.5
const DOT_COLOR := Color(1.0, 0.98, 0.9, 0.9)
const INK := Color(0.17, 0.11, 0.18, 0.75)
const PULSE_SPEED := 6.0

var _from := Vector2.ZERO
var _to := Vector2.ZERO
var _time := 0.0
var _marker := Sprite2D.new()


func _ready() -> void:
	_marker.texture = MARKER_TEXTURE
	add_child(_marker)


func aim(from: Vector2, landing: Vector2i) -> void:
	var target := ArenaGrid.cell_to_world(landing)
	if visible and from == _from and target == _to:
		return
	_from = from
	_to = target
	_marker.position = _to
	show()
	queue_redraw()


func _process(delta: float) -> void:
	_time += delta
	_marker.scale = Vector2.ONE * (1.0 + 0.06 * sin(_time * PULSE_SPEED))


func _draw() -> void:
	for index: int in range(1, DOTS + 1):
		var progress := float(index) / (DOTS + 1)
		var point := Items.arc_ground(_from, _to, progress) - Vector2(0.0, Items.arc_height(progress))
		draw_circle(point, DOT_RADIUS + DOT_OUTLINE, INK)
		draw_circle(point, DOT_RADIUS, DOT_COLOR)
