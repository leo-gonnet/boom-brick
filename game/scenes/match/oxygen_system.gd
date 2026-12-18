class_name OxygenSystem
extends RefCounted
## Reef air. Every phone steps each monkey's air from the positions it sees, and the host's air updates
## correct it; only the host starts and ends gasps and drowns monkeys.

var _match: Match
var _state: MatchState
var _vents := VentView.new()
var _meters := AirMeters.new()
var _send_left := 0.0
var _warned := false


func _init(match_node: Match, state: MatchState) -> void:
	_match = match_node
	_state = state


## The vents lie on the floor above `above`.
func add_views(world: Node2D, above: Node) -> void:
	_vents.name = "Vents"
	_vents.setup(_state)
	world.add_child(_vents)
	world.move_child(_vents, above.get_index() + 1)
	_meters.name = "AirMeters"
	_meters.setup(_state)
	world.add_child(_meters)


func reset_round() -> void:
	_send_left = 0.0
	_warned = false
	_vents.reset(_state.has_reef)
	_meters.visible = _state.has_reef


func stop() -> void:
	_vents.stop()
	_end_gasps()


func advance(delta: float) -> void:
	if not _state.has_reef:
		return
	_vents.advance(_state.round_time, _state.sudden_death_at)
	if _state.phase != MatchState.Phase.PLAYING:
		_end_gasps()
		return
	for peer_id: int in _state.players:
		var player := _state.players[peer_id]
		if player.alive:
			var cell := ArenaGrid.world_to_cell(player.latest_position)
			var refilling := Oxygen.refills(cell, _state.round_time, _state.sudden_death_at, _state.bombs.has(cell))
			_state.air[peer_id] = Oxygen.step(_state.air_of(peer_id), delta, refilling, _state.round_time,
					_state.sudden_death_at)
	_warn_low_air()
	if Net.is_host():
		_host_judge(delta)


func apply_air(ids: PackedInt32Array, levels: PackedFloat32Array) -> void:
	if not _state.has_reef:
		return
	for index: int in ids.size():
		if _state.players.has(ids[index]) and is_finite(levels[index]):
			_state.air[ids[index]] = clampf(levels[index], -Tuning.GASP_TIME, Tuning.AIR_MAX)


func apply_gasp(peer_id: int, on: bool) -> void:
	var player: Player = _state.players.get(peer_id)
	if not _state.has_reef or player == null or not player.alive:
		return
	_state.stats_of(peer_id).gasping = on
	if on and peer_id == Net.my_id():
		Audio.play("gasp", 0.05)


func on_death(peer_id: int, cause: MatchRecord.Cause) -> void:
	_state.stats_of(peer_id).gasping = false
	if cause == MatchRecord.Cause.DROWN:
		Audio.play("drown", 0.05, _state.pan_at(_state.players[peer_id].position))


func _end_gasps() -> void:
	for player_stats: PlayerStats in _state.stats.values():
		player_stats.gasping = false
	for peer_id: int in _state.air:
		_state.air[peer_id] = maxf(_state.air[peer_id], 0.0)


func _warn_low_air() -> void:
	var me: Player = _state.players.get(Net.my_id())
	if me == null or not me.alive:
		return
	var air := _state.air_of(Net.my_id())
	if _warned and Oxygen.rearms_warning(air):
		_warned = false
	elif not _warned and Oxygen.is_low(air):
		_warned = true
		Audio.play("gasp", 0.05)
		Settings.vibrate(Settings.VIBRATION_LOW_AIR_MS)


func _host_judge(delta: float) -> void:
	for peer_id: int in _state.alive_ids():
		var air := _state.air_of(peer_id)
		if Oxygen.has_drowned(air):
			_match._rpc_player_died.rpc(peer_id, 0, MatchRecord.Cause.DROWN, PackedInt32Array())
		elif Oxygen.is_gasping(air) != _state.stats_of(peer_id).gasping:
			_match._rpc_gasp.rpc(_state.round_number, peer_id, Oxygen.is_gasping(air))
	_send_left -= delta
	if _send_left > 0.0:
		return
	_send_left = 1.0 / Tuning.AIR_SEND_RATE
	var ids := PackedInt32Array()
	var levels := PackedFloat32Array()
	for peer_id: int in _state.alive_ids():
		ids.append(peer_id)
		levels.append(_state.air_of(peer_id))
	_match._rpc_air.rpc(_state.round_number, ids, levels)
