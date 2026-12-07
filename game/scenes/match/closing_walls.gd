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


func _ready() -> void:
	_shadow.set_corner_radius_all(10)
	_shadow.anti_aliasing = true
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
	set_process(false)
	queue_redraw()


# Round over: blocks already down finish landing, the rest never come.
func stop(landed: int) -> void:
	_limit = landed
	set_process(true)


func advance(time: float) -> void:
	_time = time
	if _time < _start - Tuning.CLOSE_WARNING:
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
	if _start == INF or _time < _start - Tuning.CLOSE_WARNING:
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
