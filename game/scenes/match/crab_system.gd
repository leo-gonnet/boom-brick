class_name CrabSystem
extends RefCounted
## Reef: a hermit crab comes out of the sand, puts a lit bomb on its back and runs after a rival of its owner.
## A carried bomb drifts from cell to cell like one on the river; its crab follows it.

var _match: Match
var _state: MatchState
var _crabs: Dictionary[int, Crab] = {}
var _next_id := 1
var _spawn_in := 0.0


func _init(match_node: Match, state: MatchState) -> void:
	_match = match_node
	_state = state


func reset_round() -> void:
	_crabs.clear()
	_spawn_in = Tuning.CRAB_FIRST


func advance(delta: float) -> void:
	if not _state.has_reef:
		return
	for id: int in _crabs:
		var crab := _crabs[id]
		var bomb := _state.find_bomb(crab.bomb_id)
		if bomb != null:
			crab.ride_under(bomb, delta)
		elif not crab.is_carrying():
			crab.walk(delta)
	if Net.is_host():
		for id: int in _crabs.keys():
			_host_decide(id)
		_host_spawn(delta)


func apply_spawn(id: int, cell: Vector2i) -> void:
	var crab := Crab.new()
	_state.bomb_layer.add_child(crab)
	crab.setup(cell)
	_crabs[id] = crab
	Audio.play("vent_start", 0.06, _state.pan_at(ArenaGrid.cell_to_world(cell)))
	print("[Match] crab %d comes out at %s after %.0f s, crabs=%d" % [id, cell, _state.round_time, _crabs.size()])


func apply_step(id: int, from: Vector2i, to: Vector2i, speed: float) -> void:
	var crab: Crab = _crabs.get(id)
	if crab == null:
		return
	crab.direction = to - from
	crab.speed = speed
	var bomb := _state.find_bomb(crab.bomb_id)
	if bomb == null:
		crab.cell = to
		return
	bomb.drift_speed = speed
	_match.bomb_system.apply_drift(bomb.id, from, to)


func apply_grab(id: int, bomb_id: int) -> void:
	var crab: Crab = _crabs.get(id)
	var bomb := _state.find_bomb(bomb_id)
	if crab == null or bomb == null:
		return
	if bomb.sliding:
		_match.bomb_system.move_key(bomb, crab.cell)
		bomb.stop_slide()
	bomb.set_carried()
	crab.bomb_id = bomb_id
	crab.pause_left = Tuning.CRAB_GRAB_TIME
	Audio.play("item_pickup", 0.06, _state.pan_at(bomb.position))
	print("[Match] crab %d grabs a bomb of %d at %s" % [id, bomb.owner_id, bomb.cell])


func apply_target(id: int, peer_id: int) -> void:
	var crab: Crab = _crabs.get(id)
	var player: Player = _state.players.get(peer_id)
	if crab == null or player == null:
		return
	crab.chase(player, Net.get_color(peer_id))
	if peer_id == Net.my_id():
		Settings.vibrate(Settings.VIBRATION_KILL_MS)
	print("[Match] crab %d runs after %d" % [id, peer_id])


func apply_gone(id: int, burnt: bool) -> void:
	var crab: Crab = _crabs.get(id)
	if crab == null:
		return
	_crabs.erase(id)
	crab.leave(burnt)
	print("[Match] crab %d is gone after %.0f s, burnt=%s" % [id, _state.round_time, burnt])


func _host_spawn(delta: float) -> void:
	if _state.phase != MatchState.Phase.PLAYING or _crabs.size() >= Tuning.CRAB_MAX \
			or _state.round_time >= _state.sudden_death_at - Tuning.CRAB_LAST:
		return
	_spawn_in -= delta
	if _spawn_in > 0.0:
		return
	var monkeys: Array[Vector2i] = []
	monkeys.assign(_monkeys().values())
	var cells := Crabs.spawn_cells(monkeys, _is_taken)
	if cells.is_empty():
		return
	_match._rpc_crab_spawn.rpc(_state.round_number, _next_id, cells[_state.rng.randi_range(0, cells.size() - 1)])
	_next_id += 1
	_spawn_in = Crabs.spawn_delay(_crabs.size(), _state.rng)


func _host_decide(id: int) -> void:
	var crab := _crabs[id]
	var bomb := _state.find_bomb(crab.bomb_id)
	if bomb == null and (crab.is_carrying() or _state.flames.has(crab.drawn_cell())):
		_host_remove(id, true)
	elif bomb == null and _state.round_time >= _state.sudden_death_at:
		_host_remove(id, false)
	elif bomb != null:
		_host_chase(id, bomb)
	elif crab.pause_left <= 0.0 and crab.is_on_centre():
		_host_look_for_bombs(id)


func _host_remove(id: int, burnt: bool) -> void:
	_match._rpc_crab_gone.rpc(_state.round_number, id, burnt)
	_spawn_in = Crabs.spawn_delay(_crabs.size(), _state.rng)


func _host_look_for_bombs(id: int) -> void:
	var crab := _crabs[id]
	var bomb: Bomb = _state.bombs.get(crab.cell)
	if bomb != null and _can_grab(bomb):
		_match._rpc_crab_grab.rpc(_state.round_number, id, bomb.id)
		return
	var goals: Dictionary[Vector2i, bool] = {}
	for other: Bomb in _state.bombs.values():
		if _can_grab(other):
			goals[other.cell] = true
	var to := Crabs.step_towards(crab.cell, crab.direction, goals, Tuning.CRAB_SMELL_STEPS, _is_blocked)
	var speed := Tuning.CRAB_SEEK_SPEED
	if to == crab.cell:
		to = Crabs.wander(crab.cell, crab.direction, _is_blocked, _state.rng)
		speed = Tuning.CRAB_WALK_SPEED
	if to != crab.cell:
		_match._rpc_crab_step.rpc(_state.round_number, id, crab.cell, to, speed)


func _host_chase(id: int, bomb: Bomb) -> void:
	var crab := _crabs[id]
	var monkeys := _monkeys()
	if not monkeys.has(crab.target_id):
		var target := Crabs.pick_target(bomb.cell, bomb.owner_id, monkeys, _is_blocked)
		if target == Crabs.NOBODY:
			return
		_match._rpc_crab_target.rpc(_state.round_number, id, target)
	if crab.pause_left > 0.0 or bomb.is_moving() or bomb.fuse_left <= 0.0:
		return
	var to := Crabs.approach(bomb.cell, crab.direction, monkeys[crab.target_id], _is_blocked)
	if to != bomb.cell and not _is_blocked(to):
		_match._rpc_crab_step.rpc(_state.round_number, id, bomb.cell, to, Crabs.carry_speed(bomb.fuse_left))


func _monkeys() -> Dictionary[int, Vector2i]:
	var result: Dictionary[int, Vector2i] = {}
	for peer_id: int in _state.alive_ids():
		result[peer_id] = ArenaGrid.world_to_cell(_state.players[peer_id].latest_position)
	return result


func _can_grab(bomb: Bomb) -> bool:
	return not bomb.carried and not bomb.is_moving() and bomb.fuse_left > 0.0


func _is_blocked(cell: Vector2i) -> bool:
	return _state.arena.grid.is_solid(cell) or _state.bombs.has(cell) or _state.flames.has(cell) \
			or _crabs.values().any(func(crab: Crab) -> bool: return crab.cell == cell)


func _is_taken(cell: Vector2i) -> bool:
	return _is_blocked(cell) or _state.power_ups.has(cell)
