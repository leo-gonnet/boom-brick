class_name YouMarker
extends Node2D

const TEXT := "YOU"
const FONT_SIZE := 46
const OUTLINE := Color(0.08, 0.07, 0.12)
const OUTLINE_SIZE := 14
const ARROW_GAP := 40.0
const ARROW_WIDTH := 60.0
const ARROW_HEIGHT := 40.0
const ARROW_LINE := 5.0
const LABEL_SIZE := Vector2(220.0, 64.0)
const BOUNCE := 10.0
const BOUNCE_SPEED := 7.0
const RING_FROM := 34.0
const RING_TO := 96.0
const RING_PERIOD := 0.9
const RING_WIDTH := 7.0
const RING_COUNT := 2
const POP_TIME := 0.3
const STAY_AFTER_GO := 5.0
const FADE_TIME := 0.5
const MOVE_FADE_TIME := 0.3

var _color := Color.WHITE
## 1 when the arrow sits above the monkey and points down, -1 when it sits below and points up.
var _side := 1.0
var _time := 0.0
var _tip_distance := ARROW_GAP
var _label := Label.new()
var _fade: Tween
var _gone := false


func start(color: Color, above: bool) -> void:
	_color = color
	_side = 1.0 if above else -1.0
	z_index = 10
	_label.text = TEXT
	_label.size = LABEL_SIZE
	_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_label.add_theme_font_size_override("font_size", FONT_SIZE)
	_label.add_theme_color_override("font_color", color)
	_label.add_theme_color_override("font_outline_color", OUTLINE)
	_label.add_theme_constant_override("outline_size", OUTLINE_SIZE)
	add_child(_label)
	scale = Vector2.ZERO
	create_tween().tween_property(self, "scale", Vector2.ONE, POP_TIME) \
			.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)


func finish() -> void:
	_fade = create_tween()
	_fade.tween_interval(STAY_AFTER_GO)
	_fade.tween_property(self, "modulate:a", 0.0, FADE_TIME)
	_fade.tween_callback(queue_free)


func fade_now() -> void:
	if _fade == null or _gone:
		return
	_gone = true
	_fade.kill()
	_fade = create_tween()
	_fade.tween_property(self, "modulate:a", 0.0, MOVE_FADE_TIME)
	_fade.tween_callback(queue_free)


func _process(delta: float) -> void:
	_time += delta
	_tip_distance = ARROW_GAP + (sin(_time * BOUNCE_SPEED) * 0.5 + 0.5) * BOUNCE
	var label_near := -_side * (_tip_distance + ARROW_HEIGHT + 4.0)
	_label.position = Vector2(-LABEL_SIZE.x / 2.0, label_near - LABEL_SIZE.y if _side > 0.0 else label_near)
	queue_redraw()


func _draw() -> void:
	for index: int in RING_COUNT:
		var progress := fmod(_time / RING_PERIOD + float(index) / RING_COUNT, 1.0)
		var ring := Color(_color, 1.0 - progress)
		var radius := lerpf(RING_FROM, RING_TO, progress)
		draw_arc(Vector2.ZERO, radius, 0.0, TAU, 48, Color(OUTLINE, ring.a), RING_WIDTH + 4.0, true)
		draw_arc(Vector2.ZERO, radius, 0.0, TAU, 48, ring, RING_WIDTH, true)
	var tip := Vector2(0.0, -_side * _tip_distance)
	var base_y := tip.y - _side * ARROW_HEIGHT
	var arrow := PackedVector2Array([tip, Vector2(-ARROW_WIDTH / 2.0, base_y), Vector2(ARROW_WIDTH / 2.0, base_y)])
	draw_colored_polygon(arrow, _color)
	arrow.append(tip)
	draw_polyline(arrow, OUTLINE, ARROW_LINE, true)
