class_name TargetMarker
extends Node2D

const OUTLINE := Color(0.08, 0.07, 0.12)
const RADIUS := 40.0
const PULSE := 5.0
const PULSE_SPEED := 9.0
const TURN_SPEED := 1.6
const TICKS := 4
const TICK_FROM := -4.0
const TICK_TO := 14.0
const LINE := 5.0

var _color := Color.WHITE
var _time := 0.0


func start(color: Color) -> void:
	_color = color.lerp(Color.WHITE, 0.25)
	z_index = 9


func _process(delta: float) -> void:
	_time += delta
	queue_redraw()


func _draw() -> void:
	_draw_sight(OUTLINE, LINE + 5.0)
	_draw_sight(_color, LINE)


func _draw_sight(color: Color, width: float) -> void:
	var radius := RADIUS + sin(_time * PULSE_SPEED) * PULSE
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, 40, color, width, true)
	for tick: int in TICKS:
		var way := Vector2.from_angle(_time * TURN_SPEED + tick * TAU / TICKS)
		draw_line(way * (radius + TICK_FROM), way * (radius + TICK_TO), color, width, true)
