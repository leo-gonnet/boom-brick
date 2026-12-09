class_name ClosingWalls
extends Node2D

const FALL_TIME := 0.18
const FALL_HEIGHT := 2.5 * ArenaGrid.CELL_SIZE
const SQUASH_TIME := 0.16
const SQUASH := 0.14
const DUST_TIME := 0.4
const SHADOW_COLOR := Color(0.05, 0.03, 0.08)
const SHADOW_ALPHA := Vector2(0.15, 0.5)
const SHADOW_SIZE := Vector2(0.3, 0.94)
const BLINK_HZ := 7.0
const BLINK_DEPTH := 0.3
const DUST_COLOR := Color(0.93, 0.88, 0.74)
const SNOW_DUST_COLOR := Color(1.0, 1.0, 1.0)
## The first block to close gets a red "!" and an arrow toward the next one, NOTICE_TIME s
## before its shadow; it blinks slowly (NOTICE_BLINK_HZ) from see-through to full colour, and fades
## in and out over NOTICE_FADE s. Every part has the same NOTICE_OUTLINE_WIDTH rounded outline.
const NOTICE_TIME := 10.0
const NOTICE_FADE := 0.25
const NOTICE_COLOR := Color(0.93, 0.13, 0.1)
const NOTICE_OUTLINE := Color(0.12, 0.02, 0.02)
const NOTICE_BLINK_HZ := 0.8
const NOTICE_OUTLINE_WIDTH := 3.0
## Points per half circle in the sign's round ends.
const NOTICE_CURVE_STEPS := 12
const DUST_PUFFS: Array[Vector2] = [Vector2(-0.5, 0.45), Vector2(-0.25, 0.5), Vector2(0.0, 0.52),
		Vector2(0.25, 0.5), Vector2(0.5, 0.45), Vector2(-0.5, 0.1), Vector2(0.5, 0.1)]

var _arena: Arena
var _order: Array[Vector2i] = []
var _start := INF
var _time := 0.0
var _settled := 0
var _whistled := 0
var _limit := -1
var _shadow := StyleBoxFlat.new()
## The sign is drawn whole, then faded as one piece (overlapping see-through shapes would show seams).
var _notice_group := CanvasGroup.new()
var _notice := Node2D.new()


func _ready() -> void:
	_shadow.set_corner_radius_all(10)
	_shadow.anti_aliasing = true
	add_child(_notice_group)
	_notice_group.add_child(_notice)
	_notice_group.visible = false
	_notice.draw.connect(_draw_notice)
	set_process(false)


func _process(delta: float) -> void:
	advance(_time + delta)
	if _limit <= 0 or _time > SuddenDeath.land_time(_limit - 1, _start) + DUST_TIME:
		set_process(false)


func setup(arena: Arena, order: Array[Vector2i]) -> void:
	_arena = arena
	_order = order


func reset(start: float) -> void:
	_start = start
	_time = 0.0
	_settled = 0
	_whistled = 0
	_limit = -1
	_notice_group.visible = false
	set_process(false)
	queue_redraw()


# Round over: blocks already down finish landing, the rest never come.
func stop(landed: int) -> void:
	_limit = landed
	set_process(true)


func advance(time: float) -> void:
	_time = time
	_update_notice()
	if _time < _notice_from():
		return
	var falling := SuddenDeath.landed_by(_time + FALL_TIME, _start, _count())
	if _whistled < falling:
		_whistled = falling
		var cell := _order[falling - 1]
		Audio.play("block_whistle", 0.08, Audio.pan_for((cell.x + 0.5) / ArenaGrid.WIDTH))
	var settled := SuddenDeath.landed_by(_time - SQUASH_TIME, _start, _count())
	while _settled < settled:
		_arena.show_stone(_order[_settled])
		_settled += 1
	queue_redraw()


func _draw() -> void:
	if _start == INF or _time < _notice_from():
		return
	var first := SuddenDeath.landed_by(_time - DUST_TIME, _start, _count())
	var last := SuddenDeath.landed_by(_time + Tuning.CLOSE_WARNING, _start, _count())
	var texture := _arena.stone_texture()
	for index: int in range(first, last):
		var cell := _order[index]
		var left := SuddenDeath.land_time(index, _start) - _time
		var centre := ArenaGrid.cell_to_world(cell)
		if left > 0.0:
			_draw_shadow(centre, 1.0 - left / Tuning.CLOSE_WARNING)
			if left < FALL_TIME:
				var fall := 1.0 - left / FALL_TIME
				var lift := FALL_HEIGHT * (1.0 - fall * fall)
				_draw_block(texture, centre - Vector2(0.0, lift), Vector2.ONE)
			continue
		var since := -left
		if since < SQUASH_TIME:
			var bounce := sin(since / SQUASH_TIME * PI) * SQUASH
			_draw_block(texture, centre, Vector2(1.0 + bounce, 1.0 - bounce))
		_draw_dust(centre, since / DUST_TIME)


# The first shadow shows at _start (CLOSE_WARNING before the first block lands).
func _notice_from() -> float:
	return _start - NOTICE_TIME


func _update_notice() -> void:
	var shown := _time - _notice_from()
	var alpha := 0.0
	if _start != INF and _order.size() >= 2 and _count() > 0:
		alpha = clampf(shown / NOTICE_FADE, 0.0, 1.0) * clampf(1.0 - (_time - _start) / NOTICE_FADE, 0.0, 1.0)
		alpha *= 0.5 + 0.5 * cos(shown * TAU * NOTICE_BLINK_HZ)
	_notice_group.self_modulate.a = alpha
	if _notice_group.visible != (alpha > 0.0):
		_notice_group.visible = alpha > 0.0
		_notice.queue_redraw()


func _draw_notice() -> void:
	if _order.size() < 2:
		return
	var centre := ArenaGrid.cell_to_world(_order[0])
	var unit := ArenaGrid.CELL_SIZE / 64.0
	# The arrow points toward the next block: on the cell's edge when that is left or right; beside
	# the "!" (to its right) when it is up or down, so it never touches the "!".
	var ahead := Vector2(_order[1] - _order[0])
	var side := Vector2(-ahead.y, ahead.x)
	var tip := centre + ahead * 29.0 * unit
	if ahead.x == 0.0:
		tip = centre + ahead * 20.0 * unit + Vector2.RIGHT * 23.0 * unit
	var arrow := PackedVector2Array([tip, tip - ahead * 12.0 * unit + side * 9.0 * unit,
			tip - ahead * 12.0 * unit - side * 9.0 * unit])
	# The "!": a bar and a dot.
	var bar := _capsule(centre + Vector2(0.0, -20.0) * unit, centre + Vector2(0.0, 5.0) * unit, 4.5 * unit)
	var dot := _circle(centre + Vector2(0.0, 16.0) * unit, 5.5 * unit)
	var shapes: Array[PackedVector2Array] = [arrow, bar, dot]
	for shape: PackedVector2Array in shapes:
		var outlines := Geometry2D.offset_polygon(shape, NOTICE_OUTLINE_WIDTH, Geometry2D.JOIN_ROUND)
		if not outlines.is_empty():
			_draw_smooth(outlines[0], NOTICE_OUTLINE)
	for shape: PackedVector2Array in shapes:
		_draw_smooth(shape, NOTICE_COLOR)


## A vertical bar with round ends, clockwise.
static func _capsule(top: Vector2, bottom: Vector2, radius: float) -> PackedVector2Array:
	var points := PackedVector2Array()
	for step: int in NOTICE_CURVE_STEPS + 1:
		points.append(top + Vector2.from_angle(PI + PI * step / NOTICE_CURVE_STEPS) * radius)
	for step: int in NOTICE_CURVE_STEPS + 1:
		points.append(bottom + Vector2.from_angle(PI * step / NOTICE_CURVE_STEPS) * radius)
	return points


static func _circle(centre: Vector2, radius: float) -> PackedVector2Array:
	var points := PackedVector2Array()
	for step: int in 2 * NOTICE_CURVE_STEPS:
		points.append(centre + Vector2.from_angle(PI * step / NOTICE_CURVE_STEPS) * radius)
	return points


## A filled shape with a smooth (antialiased) edge.
func _draw_smooth(points: PackedVector2Array, color: Color) -> void:
	_notice.draw_colored_polygon(points, color)
	var edge := points.duplicate()
	edge.append(points[0])
	_notice.draw_polyline(edge, color, 1.0, true)


func _count() -> int:
	return _order.size() if _limit < 0 else _limit


func _draw_shadow(centre: Vector2, progress: float) -> void:
	var grow := ease(clampf(progress, 0.0, 1.0), 0.6)
	var blink := 1.0 - BLINK_DEPTH * (0.5 + 0.5 * sin(_time * TAU * BLINK_HZ)) * progress
	var side := lerpf(SHADOW_SIZE.x, SHADOW_SIZE.y, grow) * ArenaGrid.CELL_SIZE
	_shadow.bg_color = Color(SHADOW_COLOR, lerpf(SHADOW_ALPHA.x, SHADOW_ALPHA.y, grow) * blink)
	draw_style_box(_shadow, Rect2(centre - Vector2.ONE * side / 2.0, Vector2.ONE * side))


func _draw_block(texture: Texture2D, centre: Vector2, stretch: Vector2) -> void:
	var size := Vector2.ONE * ArenaGrid.CELL_SIZE * stretch
	var bottom := centre + Vector2(0.0, ArenaGrid.CELL_SIZE / 2.0)
	draw_texture_rect(texture, Rect2(bottom - Vector2(size.x / 2.0, size.y), size), false)


func _draw_dust(centre: Vector2, progress: float) -> void:
	if progress >= 1.0:
		return
	var color := SNOW_DUST_COLOR if _arena.is_christmas() else DUST_COLOR
	color.a = 0.75 * (1.0 - progress)
	var spread := ease(progress, 0.4)
	for puff: Vector2 in DUST_PUFFS:
		var push := Vector2(signf(puff.x), 0.3) * spread * 0.35
		var spot := centre + (puff + push) * ArenaGrid.CELL_SIZE
		draw_circle(spot, lerpf(5.0, 11.0, spread), color, true, -1.0, true)
