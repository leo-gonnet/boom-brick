class_name TunnelSystem
extends RefCounted

var _match: Match
var _state: MatchState
var _vents := VentView.new()
var _shown_pair := Tunnels.NO_PAIR


func _init(match_node: Match, state: MatchState) -> void:
	_match = match_node
	_state = state


## The vents lie on the floor above `above`.
func add_views(world: Node2D, above: Node) -> void:
	_vents.name = "Vents"
	_vents.setup(_state)
	world.add_child(_vents)
	world.move_child(_vents, above.get_index() + 1)


func reset_round() -> void:
	_shown_pair = Tunnels.NO_PAIR
	_vents.reset(_state.has_reef)


func stop() -> void:
	_vents.stop()


func show_bomb_trip(from: Vector2i, to: Vector2i) -> void:
	_vents.burst(from, to)


func advance(delta: float) -> void:
	if not _state.has_reef:
		return
	_vents.advance(_state.round_time, _state.sudden_death_at)
	_carry_monkeys(delta)
	var pair := Tunnels.active_pair(_state.round_time)
	if pair != _shown_pair and _state.round_time < _state.sudden_death_at:
		_shown_pair = pair
		print("[Match] vents open pair=%d" % pair)


## Whoever drives a monkey carries it; the others see its position jump.
func _carry_monkeys(delta: float) -> void:
	for peer_id: int in _state.pilots:
		var player: Player = _state.players.get(peer_id)
		if player == null or not player.alive or (_state.awaiting_handover and peer_id == Net.my_id()):
			continue
		var pilot := _state.pilots[peer_id]
		if pilot.is_in_bubble():
			_ride(player, pilot, delta)
		elif not Tunnels.is_vent(ArenaGrid.world_to_cell(player.position)):
			pilot.vent_armed = true
		elif pilot.vent_armed and pilot.busy <= 0.0 \
				and Tunnels.catches(player.position, _state.round_time, _state.sudden_death_at, _is_shut):
			pilot.vent_armed = false
			pilot.bubble_left = Tuning.BUBBLE_TIME
			pilot.intent.reset()
			player.set_in_bubble(true)


## A burning exit takes nobody: a cork that blows up would pull whoever waits at the other end into its flames.
func _is_shut(cell: Vector2i) -> bool:
	var solid: bool = _state.is_solid.call(cell)
	return solid or _state.flames.has(cell)


func _ride(player: Player, pilot: PilotController.Pilot, delta: float) -> void:
	var entry := ArenaGrid.world_to_cell(player.position)
	var centre := ArenaGrid.cell_to_world(entry)
	pilot.bubble_left = maxf(pilot.bubble_left - delta, 0.0)
	_place(player, pilot, player.position.move_toward(centre, Tunnels.CATCH_PIXELS / Tuning.BUBBLE_TIME * delta))
	if pilot.is_in_bubble():
		return
	player.set_in_bubble(false)
	var landing := Tunnels.landing_of(entry, _state.is_solid)
	_place(player, pilot, ArenaGrid.cell_to_world(landing))
	player.reset_physics_interpolation()
	if player.peer_id == Net.my_id():
		_match.pilot_controller.send_position(player)
	if landing != entry:
		print("[Match] player %d tunnelled from=%s to=%s" % [player.peer_id, entry, landing])


func _place(player: Player, pilot: PilotController.Pilot, at: Vector2) -> void:
	pilot.ignored = Movement.still_overlapping(at, pilot.ignored)
	player.set_local_state(at, player.facing)
