class_name VentView
extends Node2D
## Reef bubble vents. On: a low bubble column and a bright halo on the floor. Starting: a pulsing glow, a
## spinning dashed ring and a thin trickle of small bubbles, not open yet. Sputtering: the column breaks up
## and the halo blinks. Off: a dimmed, quiet grate. Corked by a bomb: no halo, bubbles squirt out round the
## bomb and the partner looks off. A monkey or a bomb on its way: the exit boils. Each pair has its colour, and an
## arrow on each vent points at its partner.

const VENT_TEXTURE := preload("res://assets/sprites/reef_vent.png")
const BUBBLE_TEXTURE := preload("res://assets/sprites/reef_bubble.png")
const OFF_TINT := Color(0.8, 0.84, 0.88)
const HOLE_OFFSET := Vector2(0.0, 4.5)
const HOLE_SQUASH := 0.82
const STARTING_GLOW_RADIUS := 33.0
const STARTING_CORE_RADIUS := 20.0
const STARTING_GLOW_MIN := 0.2
const STARTING_GLOW_MAX := 0.55

const HALO_RADIUS := 33.0
const HALO_WIDTH := 5.0
const HALO_INK_WIDTH := 10.0
const HALO_INK := Color(0.02, 0.2, 0.3, 0.85)
const HALO_GLOW_ALPHA := 0.45
## By pair, told apart by the colour-blind too: blue and yellow.
const PAIR_COLORS: Array[Color] = [Color(0.72, 0.97, 1.0), Color(1.0, 0.86, 0.3)]
const PAIR_GLOWS: Array[Color] = [Color(0.3, 0.85, 1.0), Color(1.0, 0.78, 0.15)]
const HALO_BREATH := 2.0
const HALO_BREATH_HZ := 1.5
const SPUTTER_BLINK_HZ := 5.0
const DASHES := 10
const DASH_SHARE := 0.5
const DASH_SPIN := 0.8
const DASH_PULSE_HZ := 2.0
const DASH_ALPHA_MIN := 0.45
const ARC_POINTS := 40
const DASH_ARC_POINTS := 6
const ARROW_REACH := 38.0
const ARROW_TRAVEL := 5.0
const ARROW_HZ := 1.2
const ARROW_LENGTH := 12.0
const ARROW_HALF_WIDTH := 10.0
const ARROW_INK_GROW := 3.5

const BUBBLES := 9
const RISE_TIME := 1.1
const COLUMN_HEIGHT := 0.85 * ArenaGrid.CELL_SIZE  # low enough to show a bomb behind it
const BOIL_BUBBLES := 22
const BOIL_RISE_TIME := 0.45
const BOIL_SCALE := 1.5
const BOIL_WOBBLE := 20.0
const BOIL_HALO_HZ := 6.0
const BOIL_HALO_BREATH := 5.0
const STARTING_BUBBLES := 5
const STARTING_RISE_TIME := 1.4
const STARTING_HEIGHT := 0.7 * ArenaGrid.CELL_SIZE
const STARTING_SCALE := 0.65
const STARTING_ALPHA := 0.9
const CHOKED_BUBBLES := 4
const CHOKED_RISE_TIME := 0.9
const CHOKED_SPREAD := 34.0
const CHOKED_HEIGHT := 0.6 * ArenaGrid.CELL_SIZE
const CHOKED_SCALE := 0.8
const CHOKED_GAP := 0.35
const CHOKED_SHRINK := 0.75
const CHOKED_START := 0.85
const MIN_SPUTTER := 0.3
const SPUTTER_GAPS := 4
const SPUTTER_JITTER := 4.0
const SPUTTER_JITTER_SPEED := 37.0
const WOBBLE := 6.0
const BUBBLE_SCALE_MIN := 0.5
const BUBBLE_SCALE_MAX := 1.2
const FADE_FROM := 0.7
const VENT_PHASE := 0.37

var _state: MatchState
var _time := 0.0
var _sudden_death_at := INF
var _anim := 0.0
var _running := false
var _states: Array[Tunnels.Vent] = []
## One node per vent, y-sorted with the monkeys and blocks: a column rises over whatever stands north of it.
var _columns: Array[Node2D] = []
var _travel := TravelView.new()


func _ready() -> void:
	y_sort_enabled = true
	for vent: int in Tunnels.CELLS.size():
		var column := Node2D.new()
		column.name = "Column%d" % vent
		column.position = ArenaGrid.cell_to_world(Tunnels.CELLS[vent]) + HOLE_OFFSET
		column.draw.connect(_draw_column.bind(column, vent))
		add_child(column)
		_columns.append(column)
	_travel.name = "Travel"
	add_child(_travel)


func setup(state: MatchState) -> void:
	_state = state
	_travel.setup(state)


func reset(on: bool) -> void:
	visible = on
	_running = on
	_time = 0.0
	_anim = 0.0
	_sudden_death_at = INF
	_travel.clear()
	_states.clear()
	for vent: int in Tunnels.CELLS.size():
		_states.append(Tunnels.vent_state(vent, 0.0, INF))
	_redraw()


func advance(time: float, sudden_death_at: float) -> void:
	if not visible:
		return
	_time = time
	_sudden_death_at = sudden_death_at
	for vent: int in Tunnels.CELLS.size():
		var state := Tunnels.vent_state(vent, time, sudden_death_at)
		var was := _states[vent]
		_states[vent] = state
		if state == was:
			continue
		var pan := _state.pan_at(ArenaGrid.cell_to_world(Tunnels.CELLS[vent]))
		if state == Tunnels.Vent.ON:
			Audio.play("vent_start", 0.05, pan)
		elif state == Tunnels.Vent.STARTING:
			Audio.play("vent_rumble", 0.05, pan)


func stop() -> void:
	_running = false
	_travel.clear()


## A pushed bomb goes through.
func burst(from: Vector2i, to: Vector2i) -> void:
	_travel.burst(from, to)


func _process(delta: float) -> void:
	if visible and _running:
		_anim += delta
		_travel.follow(delta)
		_redraw()


func _redraw() -> void:
	queue_redraw()
	for column: Node2D in _columns:
		column.queue_redraw()


func _shown(vent: int) -> bool:
	return _state != null and _state.arena.grid.get_cell(Tunnels.CELLS[vent]) == ArenaGrid.Cell.FLOOR


func _has_bomb(vent: int) -> bool:
	return _state.bombs.has(Tunnels.CELLS[vent])


## Neither vent of a corked pair carries.
func _corked(vent: int) -> bool:
	var exit := Tunnels.EXITS[vent]
	return _has_bomb(vent) or _has_bomb(exit) or not _shown(exit)


func _boils(vent: int) -> bool:
	return _travel.is_expected_at(Tunnels.CELLS[vent]) or _bomb_slides_into(Tunnels.EXITS[vent])


func _bomb_slides_into(vent: int) -> bool:
	return Tunnels.is_open(_states[vent]) and _state.bombs.values().any(func(bomb: Bomb) -> bool:
		return bomb.sliding and bomb.slide_end == Tunnels.CELLS[vent])


func _draw() -> void:
	for vent: int in Tunnels.CELLS.size():
		if not _shown(vent):
			continue
		var cell := Tunnels.CELLS[vent]
		var state := _states[vent]
		var hole := ArenaGrid.cell_to_world(cell) + HOLE_OFFSET
		var corked := _corked(vent)
		var boils := _boils(vent)
		if boils or (not corked and Tunnels.is_open(state) and _halo_lit(state)):
			_draw_halo(hole, vent, boils)
		var dim := not boils and (state == Tunnels.Vent.OFF or corked)
		draw_texture(VENT_TEXTURE, Vector2(cell) * ArenaGrid.CELL_SIZE, OFF_TINT if dim else Color.WHITE)
		if dim:
			continue
		if state == Tunnels.Vent.STARTING:
			_draw_starting_glow(hole, vent)
			_draw_dashes(hole, vent)
		_draw_arrow(hole, vent)


func _halo_lit(state: Tunnels.Vent) -> bool:
	return state == Tunnels.Vent.ON or fmod(_anim * SPUTTER_BLINK_HZ, 1.0) < 0.5


func _draw_halo(center: Vector2, vent: int, boils: bool) -> void:
	var breath := BOIL_HALO_BREATH if boils else HALO_BREATH
	var radius := HALO_RADIUS + sin(_anim * TAU * (BOIL_HALO_HZ if boils else HALO_BREATH_HZ)) * breath
	draw_set_transform(center, 0.0, Vector2(1.0, HOLE_SQUASH))
	draw_circle(Vector2.ZERO, radius, Color(PAIR_GLOWS[Tunnels.pair_of(vent)], HALO_GLOW_ALPHA))
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, ARC_POINTS, HALO_INK, HALO_INK_WIDTH, true)
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, ARC_POINTS, PAIR_COLORS[Tunnels.pair_of(vent)], HALO_WIDTH, true)
	draw_set_transform(Vector2.ZERO)


## On the rim, pointing across the map at the vent this one leads to.
func _draw_arrow(center: Vector2, vent: int) -> void:
	var direction := Vector2((Tunnels.CELLS[Tunnels.EXITS[vent]] - Tunnels.CELLS[vent]).sign())
	var side := direction.orthogonal()
	var base := center + direction * (ARROW_REACH + ARROW_TRAVEL * (sin(_anim * TAU * ARROW_HZ) * 0.5 + 0.5))
	var ink := side * (ARROW_HALF_WIDTH + ARROW_INK_GROW * 1.5)
	draw_colored_polygon(PackedVector2Array([base - direction * ARROW_INK_GROW + ink,
			base + direction * (ARROW_LENGTH + ARROW_INK_GROW * 1.5), base - direction * ARROW_INK_GROW - ink]), HALO_INK)
	draw_colored_polygon(PackedVector2Array([base + side * ARROW_HALF_WIDTH, base + direction * ARROW_LENGTH,
			base - side * ARROW_HALF_WIDTH]), PAIR_COLORS[Tunnels.pair_of(vent)])


func _pulse(vent: int) -> float:
	return sin(_anim * TAU * DASH_PULSE_HZ + vent) * 0.5 + 0.5


func _draw_starting_glow(center: Vector2, vent: int) -> void:
	var glow := Color(PAIR_GLOWS[Tunnels.pair_of(vent)], lerpf(STARTING_GLOW_MIN, STARTING_GLOW_MAX, _pulse(vent)))
	draw_set_transform(center, 0.0, Vector2(1.0, HOLE_SQUASH))
	draw_circle(Vector2.ZERO, STARTING_GLOW_RADIUS, glow)
	draw_circle(Vector2.ZERO, STARTING_CORE_RADIUS, glow)
	draw_set_transform(Vector2.ZERO)


func _draw_dashes(center: Vector2, vent: int) -> void:
	var pulse := lerpf(DASH_ALPHA_MIN, 1.0, _pulse(vent))
	var step := TAU / DASHES
	var spin := _anim * DASH_SPIN
	draw_set_transform(center, 0.0, Vector2(1.0, HOLE_SQUASH))
	for index: int in DASHES:
		var from := spin + index * step
		var to := from + step * DASH_SHARE
		draw_arc(Vector2.ZERO, HALO_RADIUS, from, to, DASH_ARC_POINTS, Color(HALO_INK, HALO_INK.a * pulse), HALO_INK_WIDTH, true)
		draw_arc(Vector2.ZERO, HALO_RADIUS, from, to, DASH_ARC_POINTS, Color(PAIR_COLORS[Tunnels.pair_of(vent)], pulse), HALO_WIDTH, true)
	draw_set_transform(Vector2.ZERO)


func _draw_column(column: Node2D, vent: int) -> void:
	if vent >= _states.size() or not _shown(vent) or _travel.is_leaving(Tunnels.CELLS[vent]):
		return
	var state := _states[vent]
	var boils := _boils(vent)
	if state == Tunnels.Vent.OFF and not boils:
		return
	if _corked(vent) and not boils:
		if _has_bomb(vent) and Tunnels.is_open(state):
			_draw_choked(column, vent)
		return
	var count := BUBBLES
	var height := COLUMN_HEIGHT
	var rise := RISE_TIME
	var scale_max := BUBBLE_SCALE_MAX
	var alpha := 1.0
	var wobble := WOBBLE
	var sputter := state == Tunnels.Vent.SPUTTERING and not boils
	if boils:
		count = BOIL_BUBBLES
		rise = BOIL_RISE_TIME
		scale_max = BOIL_SCALE
		wobble = BOIL_WOBBLE
	elif state == Tunnels.Vent.STARTING:
		count = STARTING_BUBBLES
		height = STARTING_HEIGHT
		rise = STARTING_RISE_TIME
		scale_max = STARTING_SCALE
		alpha = STARTING_ALPHA
	elif sputter:
		var left := minf(Tunnels.next_swap(_time), _sudden_death_at) - _time
		var share := clampf(left / Tuning.VENT_WARNING, MIN_SPUTTER, 1.0)
		count = maxi(ceili(BUBBLES * share), STARTING_BUBBLES + 1)
		height = COLUMN_HEIGHT * share
	var size := BUBBLE_TEXTURE.get_size()
	for index: int in count:
		var cycle := _anim / rise + float(index) / count + vent * VENT_PHASE
		var phase := fmod(cycle, 1.0)
		var sway := sin((phase * 2.0 + index * 0.5 + vent) * PI) * wobble
		if sputter:
			if (floori(cycle) * 7 + index * 3 + vent) % SPUTTER_GAPS == 0:
				continue
			sway += sin(_anim * SPUTTER_JITTER_SPEED + index) * SPUTTER_JITTER
		var bubble := size * lerpf(BUBBLE_SCALE_MIN * scale_max, scale_max, phase)
		var at := Vector2(sway, -phase * height) - bubble / 2.0
		column.draw_texture_rect(BUBBLE_TEXTURE, Rect2(at, bubble), false, Color(1.0, 1.0, 1.0, alpha * _fade(phase)))


## Short sideways squirts from under the bomb, in bursts: the vent is open but corked.
func _draw_choked(column: Node2D, vent: int) -> void:
	var size := BUBBLE_TEXTURE.get_size()
	for index: int in CHOKED_BUBBLES:
		var cycle := _anim / CHOKED_RISE_TIME + float(index) / CHOKED_BUBBLES + vent * VENT_PHASE
		var phase := fmod(cycle, 1.0)
		if phase > 1.0 - CHOKED_GAP:
			continue
		phase /= 1.0 - CHOKED_GAP
		var side := -1.0 if (floori(cycle) + index) % 2 == 0 else 1.0
		var bubble := size * lerpf(CHOKED_SCALE, CHOKED_SCALE * CHOKED_SHRINK, phase)
		var at := Vector2(side * CHOKED_SPREAD * lerpf(CHOKED_START, 1.0, phase), -phase * CHOKED_HEIGHT) - bubble / 2.0
		column.draw_texture_rect(BUBBLE_TEXTURE, Rect2(at, bubble), false, Color(1.0, 1.0, 1.0, _fade(phase)))


func _fade(phase: float) -> float:
	return 1.0 - clampf((phase - FADE_FROM) / (1.0 - FADE_FROM), 0.0, 1.0)
