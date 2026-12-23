class_name TravelView
extends Node2D
## Reef: the bubble round each monkey going through a tunnel, and the pops where monkeys and bombs come out.

const BUBBLE_RADIUS := 37.0
const BUBBLE_LIFT := Vector2(0.0, -5.0)
const START_SHARE := 0.35
const GROW_TIME := 0.5 * Tuning.BUBBLE_TIME
const SQUASH := 0.06
const SQUASH_HZ := 4.0
const FILL := Color(0.55, 0.92, 1.0, 0.28)
const INK := Color(0.02, 0.2, 0.3, 0.9)
const RIM := Color(0.85, 1.0, 1.0)
const INK_WIDTH := 8.0
const RIM_WIDTH := 4.0
const GLINT := Color(1.0, 1.0, 1.0, 0.9)
const GLINT_WIDTH := 5.0
const GLINT_SHARE := 0.72
const ARC_POINTS := 40
const POP_TIME := 0.35
const POP_REACH := 26.0
const DROPS := 8
const DROP_REACH := 46.0
## A remote monkey is drawn late: how long its bubble waits for it to show up at the exit.
const LATE_TIME := 3.0 * Player.INTERPOLATION_DELAY_MS / 1000.0

var _state: MatchState
var _trips: Dictionary[int, Trip] = {}
var _pops: Array[Pop] = []


func _ready() -> void:
	z_index = 1


func setup(state: MatchState) -> void:
	_state = state


func clear() -> void:
	_trips.clear()
	_pops.clear()
	queue_redraw()


func follow(delta: float) -> void:
	for pop: Pop in _pops:
		pop.age += delta
	_pops = _pops.filter(func(pop: Pop) -> bool: return pop.age < POP_TIME)
	for peer_id: int in _trips.keys():
		_follow_trip(peer_id, delta)
	for peer_id: int in _state.players:
		var player := _state.players[peer_id]
		var entry := ArenaGrid.world_to_cell(player.latest_position)
		if player.alive and player.in_bubble and not _trips.has(peer_id) and Tunnels.is_vent(entry):
			var trip := Trip.new()
			trip.entry = entry
			_trips[peer_id] = trip
			_play("bubble_in", entry)
	queue_redraw()


## A monkey is on its way to `cell`.
func is_expected_at(cell: Vector2i) -> bool:
	return _trips.values().any(func(trip: Trip) -> bool: return Tunnels.exit_of(trip.entry) == cell)


## A monkey in a bubble sits on `cell`.
func is_leaving(cell: Vector2i) -> bool:
	return _trips.values().any(func(trip: Trip) -> bool: return trip.entry == cell)


func burst(from: Vector2i, to: Vector2i) -> void:
	_pop(from)
	_pop(to)
	_play("bubble_in", from)
	_play("bubble_out", to)


func _follow_trip(peer_id: int, delta: float) -> void:
	var trip := _trips[peer_id]
	var player: Player = _state.players.get(peer_id)
	if player == null or not player.alive:
		_trips.erase(peer_id)
		_pop(trip.entry)
		return
	trip.age += delta
	var exit := Tunnels.exit_of(trip.entry)
	if ArenaGrid.world_to_cell(player.position) == exit:
		_end_trip(peer_id, exit)
	elif not player.in_bubble:
		trip.late += delta
		if player.is_local or trip.late >= LATE_TIME:
			_end_trip(peer_id, trip.entry)


func _end_trip(peer_id: int, cell: Vector2i) -> void:
	_trips.erase(peer_id)
	_pop(cell)
	_play("bubble_out", cell)


func _pop(cell: Vector2i) -> void:
	var pop := Pop.new()
	pop.at = ArenaGrid.cell_to_world(cell) + BUBBLE_LIFT
	_pops.append(pop)


func _play(sound: String, cell: Vector2i) -> void:
	Audio.play(sound, 0.06, _state.pan_at(ArenaGrid.cell_to_world(cell)))


func _draw() -> void:
	for peer_id: int in _trips:
		if _state.players.has(peer_id):
			_draw_bubble(_state.players[peer_id].position + BUBBLE_LIFT, _trips[peer_id].age)
	for pop: Pop in _pops:
		_draw_pop(pop)


func _draw_bubble(at: Vector2, age: float) -> void:
	var grown := ease(clampf(age / GROW_TIME, 0.0, 1.0), 0.4)
	var radius := BUBBLE_RADIUS * lerpf(START_SHARE, 1.0, grown)
	var squash := SQUASH * sin(age * TAU * SQUASH_HZ)
	draw_set_transform(at, 0.0, Vector2(1.0 + squash, 1.0 - squash))
	draw_circle(Vector2.ZERO, radius, FILL)
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, ARC_POINTS, INK, INK_WIDTH, true)
	draw_arc(Vector2.ZERO, radius, 0.0, TAU, ARC_POINTS, RIM, RIM_WIDTH, true)
	draw_arc(Vector2.ZERO, radius * GLINT_SHARE, PI * 1.1, PI * 1.4, ARC_POINTS, GLINT, GLINT_WIDTH, true)
	draw_set_transform(Vector2.ZERO)


func _draw_pop(pop: Pop) -> void:
	var progress := pop.age / POP_TIME
	var spread := ease(progress, 0.4)
	var alpha := 1.0 - progress
	var radius := BUBBLE_RADIUS + POP_REACH * spread
	draw_arc(pop.at, radius, 0.0, TAU, ARC_POINTS, Color(INK, INK.a * alpha), INK_WIDTH * alpha + 1.0, true)
	draw_arc(pop.at, radius, 0.0, TAU, ARC_POINTS, Color(RIM, alpha), RIM_WIDTH * alpha + 1.0, true)
	var size := VentView.BUBBLE_TEXTURE.get_size() * lerpf(1.1, 0.5, progress)
	for index: int in DROPS:
		var drop := pop.at + Vector2.from_angle(TAU * (index + 0.5) / DROPS) * DROP_REACH * lerpf(0.5, 1.4, spread)
		draw_texture_rect(VentView.BUBBLE_TEXTURE, Rect2(drop - size / 2.0, size), false, Color(1.0, 1.0, 1.0, alpha))


class Trip:
	extends RefCounted
	var entry := Vector2i.ZERO
	var age := 0.0
	var late := 0.0


class Pop:
	extends RefCounted
	var at := Vector2.ZERO
	var age := 0.0
