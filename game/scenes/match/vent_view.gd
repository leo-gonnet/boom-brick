class_name VentView
extends Node2D
## Reef bubble vents. Open: a tall bubble column. Starting: a few bubbles. Sputtering: the column shrinks.
## Off, or blocked by a bomb: no bubbles.

const VENT_TEXTURE := preload("res://assets/sprites/reef_vent.png")
const BUBBLE_TEXTURE := preload("res://assets/sprites/reef_bubble.png")
const OFF_TINT := Color(0.55, 0.62, 0.7)
const BUBBLES := 6
const STARTING_BUBBLES := 2
const RISE_TIME := 1.2
const STARTING_RISE_TIME := 2.0
const COLUMN_HEIGHT := 0.9 * ArenaGrid.CELL_SIZE
const STARTING_HEIGHT := 0.4 * ArenaGrid.CELL_SIZE
const MIN_SPUTTER := 0.25
const WOBBLE := 5.0
const BUBBLE_SCALE_MIN := 0.6
const BUBBLE_SCALE_MAX := 1.3
const BASE_LIFT := 12.0
const VENT_PHASE := 0.37

var _arena: Arena
var _bombs: Dictionary[Vector2i, Bomb] = {}
var _time := 0.0
var _sudden_death_at := INF
var _anim := 0.0
var _running := false
var _states: Array[Oxygen.Vent] = []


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
	queue_redraw()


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
		queue_redraw()


func _draw() -> void:
	if _arena == null:
		return
	for vent: int in Oxygen.CELLS.size():
		var cell := Oxygen.CELLS[vent]
		if _arena.grid.get_cell(cell) != ArenaGrid.Cell.FLOOR:
			continue
		var state := _states[vent]
		var corner := Vector2(cell) * ArenaGrid.CELL_SIZE
		draw_texture(VENT_TEXTURE, corner, Color.WHITE if state != Oxygen.Vent.OFF else OFF_TINT)
		if state != Oxygen.Vent.OFF and not _bombs.has(cell):
			_draw_column(ArenaGrid.cell_to_world(cell) + Vector2(0.0, BASE_LIFT), state, vent)


func _draw_column(base: Vector2, state: Oxygen.Vent, vent: int) -> void:
	var count := BUBBLES
	var height := COLUMN_HEIGHT
	var rise := RISE_TIME
	if state == Oxygen.Vent.STARTING:
		count = STARTING_BUBBLES
		height = STARTING_HEIGHT
		rise = STARTING_RISE_TIME
	elif state == Oxygen.Vent.SPUTTERING:
		var left := minf(Oxygen.next_swap(_time), _sudden_death_at) - _time
		var share := clampf(left / Tuning.VENT_WARNING, MIN_SPUTTER, 1.0)
		count = maxi(ceili(BUBBLES * share), STARTING_BUBBLES)
		height = COLUMN_HEIGHT * share
	var size := Vector2(BUBBLE_TEXTURE.get_size())
	for index: int in count:
		var phase := fmod(_anim / rise + float(index) / count + vent * VENT_PHASE, 1.0)
		var sway := sin((phase * 2.0 + index * 0.5 + vent) * PI) * WOBBLE
		var bubble := size * lerpf(BUBBLE_SCALE_MIN, BUBBLE_SCALE_MAX, phase)
		var at := base + Vector2(sway, -phase * height) - bubble / 2.0
		draw_texture_rect(BUBBLE_TEXTURE, Rect2(at, bubble), false, Color(1.0, 1.0, 1.0, 1.0 - phase * phase))
