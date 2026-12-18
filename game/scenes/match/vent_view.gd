class_name VentView
extends Node2D
## Reef bubble vents. On: a tall bubble column and a bright halo on the floor. Starting: a dashed ring
## and a couple of small bubbles, not open yet. Sputtering: the column breaks up and the halo blinks.
## Off: a dark, closed hole. Blocked by a bomb: nothing.

const VENT_TEXTURE := preload("res://assets/sprites/reef_vent.png")
const BUBBLE_TEXTURE := preload("res://assets/sprites/reef_bubble.png")
const OFF_TINT := Color(0.62, 0.68, 0.74)
const HOLE_OFFSET := Vector2(0.0, 4.5)
const HOLE_RADIUS := 14.0
const HOLE_SQUASH := 0.82
const CLOSED_HOLE := Color(0.04, 0.16, 0.22, 0.85)
const STARTING_COVER := 0.5

const HALO_RADIUS := 30.0
const HALO_WIDTH := 5.0
const HALO_INK_WIDTH := 10.0
const HALO_COLOR := Color(0.85, 1.0, 1.0)
const HALO_INK := Color(0.02, 0.2, 0.3, 0.85)
const HALO_GLOW := Color(0.45, 0.95, 1.0, 0.45)
const HALO_BREATH := 2.0
const HALO_BREATH_HZ := 1.5
const SPUTTER_BLINK_HZ := 5.0
const DASHES := 10
const DASH_SHARE := 0.5
const DASH_SPIN := 0.8
const DASH_PULSE_HZ := 2.0
const DASH_ALPHA_MIN := 0.45
const ARC_POINTS := 40

const BUBBLES := 9
const RISE_TIME := 1.1
const COLUMN_HEIGHT := 1.5 * ArenaGrid.CELL_SIZE
const STARTING_BUBBLES := 2
const STARTING_RISE_TIME := 1.8
const STARTING_HEIGHT := 0.35 * ArenaGrid.CELL_SIZE
const STARTING_SCALE := 0.5
const STARTING_ALPHA := 0.8
const MIN_SPUTTER := 0.3
const SPUTTER_GAPS := 4
const SPUTTER_JITTER := 4.0
const SPUTTER_JITTER_SPEED := 37.0
const WOBBLE := 6.0
const BUBBLE_SCALE_MIN := 0.5
const BUBBLE_SCALE_MAX := 1.2
const FADE_FROM := 0.7
const VENT_PHASE := 0.37

var _arena: Arena
var _bombs: Dictionary[Vector2i, Bomb] = {}
var _time := 0.0
var _sudden_death_at := INF
var _anim := 0.0
var _running := false
var _states: Array[Oxygen.Vent] = []
## One node per vent, y-sorted with the monkeys and blocks: a column rises over whatever stands north of it.
var _columns: Array[Node2D] = []


func _ready() -> void:
	y_sort_enabled = true
	for vent: int in Oxygen.CELLS.size():
		var column := Node2D.new()
		column.name = "Column%d" % vent
		column.position = ArenaGrid.cell_to_world(Oxygen.CELLS[vent]) + HOLE_OFFSET
		column.draw.connect(_draw_column.bind(column, vent))
		add_child(column)
		_columns.append(column)


func setup(arena: Arena, bombs: Dictionary[Vector2i, Bomb]) -> void:
	_arena = arena
	_bombs = bombs


func reset(on: bool) -> void:
	visible = on
	_running = on
	_time = 0.0
	_anim = 0.0
	_sudden_death_at = INF
	_states.clear()
	for vent: int in Oxygen.CELLS.size():
		_states.append(Oxygen.vent_state(vent, 0.0, INF))
	_redraw()


func advance(time: float, sudden_death_at: float) -> void:
	if not visible:
		return
	_time = time
	_sudden_death_at = sudden_death_at
	for vent: int in Oxygen.CELLS.size():
		var state := Oxygen.vent_state(vent, time, sudden_death_at)
		var was := _states[vent]
		_states[vent] = state
		if state == was:
			continue
		var pan := Audio.pan_for(float(Oxygen.CELLS[vent].x) / (ArenaGrid.WIDTH - 1))
		if state == Oxygen.Vent.ON:
			Audio.play("vent_start", 0.05, pan)
		elif state == Oxygen.Vent.STARTING:
			Audio.play("vent_rumble", 0.05, pan)


func stop() -> void:
	_running = false


func _process(delta: float) -> void:
	if visible and _running:
		_anim += delta
		_redraw()


func _redraw() -> void:
	queue_redraw()
	for column: Node2D in _columns:
		column.queue_redraw()


func _shown(vent: int) -> bool:
	return _arena != null and _arena.grid.get_cell(Oxygen.CELLS[vent]) == ArenaGrid.Cell.FLOOR


func _draw() -> void:
	for vent: int in Oxygen.CELLS.size():
		if not _shown(vent):
			continue
		var cell := Oxygen.CELLS[vent]
		var state := _states[vent]
		var hole := ArenaGrid.cell_to_world(cell) + HOLE_OFFSET
		var blocked := _bombs.has(cell)
		if not blocked and Oxygen.is_open(state) and _halo_lit(state):
			_draw_halo(hole)
		draw_texture(VENT_TEXTURE, Vector2(cell) * ArenaGrid.CELL_SIZE, OFF_TINT if state == Oxygen.Vent.OFF else Color.WHITE)
		if state == Oxygen.Vent.OFF:
			_draw_squashed_circle(hole, HOLE_RADIUS, CLOSED_HOLE)
		elif state == Oxygen.Vent.STARTING:
			_draw_squashed_circle(hole, HOLE_RADIUS, Color(CLOSED_HOLE, CLOSED_HOLE.a * STARTING_COVER))
			if not blocked:
				_draw_dashes(hole, vent)


func _halo_lit(state: Oxygen.Vent) -> bool:
	return state == Oxygen.Vent.ON or fmod(_anim * SPUTTER_BLINK_HZ, 1.0) < 0.5


func _draw_halo(center: Vector2) -> void:
	var radius := HALO_RADIUS + sin(_anim * TAU * HALO_BREATH_HZ) * HALO_BREATH
	draw_set_transform(center, 0.0, Vector2(1.0, HOLE_SQUASH))
	draw_circle(Vector2.ZERO, radius, HALO_GLOW)
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, ARC_POINTS, HALO_INK, HALO_INK_WIDTH, true)
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, ARC_POINTS, HALO_COLOR, HALO_WIDTH, true)
	draw_set_transform(Vector2.ZERO)


func _draw_dashes(center: Vector2, vent: int) -> void:
	var pulse := lerpf(DASH_ALPHA_MIN, 1.0, sin(_anim * TAU * DASH_PULSE_HZ + vent) * 0.5 + 0.5)
	var step := TAU / DASHES
	var spin := _anim * DASH_SPIN
	draw_set_transform(center, 0.0, Vector2(1.0, HOLE_SQUASH))
	for index: int in DASHES:
		var from := spin + index * step
		var to := from + step * DASH_SHARE
		draw_arc(Vector2.ZERO, HALO_RADIUS, from, to, 6, Color(HALO_INK, HALO_INK.a * pulse), HALO_INK_WIDTH, true)
		draw_arc(Vector2.ZERO, HALO_RADIUS, from, to, 6, Color(HALO_COLOR, pulse), HALO_WIDTH, true)
	draw_set_transform(Vector2.ZERO)


func _draw_squashed_circle(center: Vector2, radius: float, color: Color) -> void:
	draw_set_transform(center, 0.0, Vector2(1.0, HOLE_SQUASH))
	draw_circle(Vector2.ZERO, radius, color)
	draw_set_transform(Vector2.ZERO)


func _draw_column(column: Node2D, vent: int) -> void:
	if vent >= _states.size() or not _shown(vent) or _bombs.has(Oxygen.CELLS[vent]):
		return
	var state := _states[vent]
	if state == Oxygen.Vent.OFF:
		return
	var count := BUBBLES
	var height := COLUMN_HEIGHT
	var rise := RISE_TIME
	var scale_max := BUBBLE_SCALE_MAX
	var alpha := 1.0
	var sputter := state == Oxygen.Vent.SPUTTERING
	if state == Oxygen.Vent.STARTING:
		count = STARTING_BUBBLES
		height = STARTING_HEIGHT
		rise = STARTING_RISE_TIME
		scale_max = STARTING_SCALE
		alpha = STARTING_ALPHA
	elif sputter:
		var left := minf(Oxygen.next_swap(_time), _sudden_death_at) - _time
		var share := clampf(left / Tuning.VENT_WARNING, MIN_SPUTTER, 1.0)
		count = maxi(ceili(BUBBLES * share), STARTING_BUBBLES + 1)
		height = COLUMN_HEIGHT * share
	var size := BUBBLE_TEXTURE.get_size()
	for index: int in count:
		var cycle := _anim / rise + float(index) / count + vent * VENT_PHASE
		var phase := fmod(cycle, 1.0)
		var sway := sin((phase * 2.0 + index * 0.5 + vent) * PI) * WOBBLE
		if sputter:
			if (floori(cycle) * 7 + index * 3 + vent) % SPUTTER_GAPS == 0:
				continue
			sway += sin(_anim * SPUTTER_JITTER_SPEED + index) * SPUTTER_JITTER
		var bubble := size * lerpf(BUBBLE_SCALE_MIN * scale_max, scale_max, phase)
		var at := Vector2(sway, -phase * height) - bubble / 2.0
		var fade := 1.0 - clampf((phase - FADE_FROM) / (1.0 - FADE_FROM), 0.0, 1.0)
		column.draw_texture_rect(BUBBLE_TEXTURE, Rect2(at, bubble), false, Color(1.0, 1.0, 1.0, alpha * fade))
