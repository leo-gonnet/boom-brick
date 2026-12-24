class_name CrabSystem
extends RefCounted
## Reef: hermit crabs that put a lit bomb on their back and run after the nearest monkey.
## A carried bomb drifts from cell to cell like one on the river; its crab follows it.

var _match: Match
var _state: MatchState
var _crabs: Array[Crab] = []


func _init(match_node: Match, state: MatchState) -> void:
	_match = match_node
	_state = state


func reset_round() -> void:
	_crabs.clear()
	if not _state.has_reef:
		return
	for start: Vector2i in Crabs.START_CELLS:
		var crab := Crab.new()
		_state.bomb_layer.add_child(crab)
		crab.setup(start)
		_crabs.append(crab)


func advance(delta: float) -> void:
	for index: int in range(_crabs.size() - 1, -1, -1):
		var crab := _crabs[index]
		_move(crab, delta)
		if not crab.is_carrying() and _state.round_time >= _state.sudden_death_at:
			crab.hide()
		elif Net.is_host() and crab.pause_left <= 0.0:
			_host_decide(index)


func apply_step(index: int, from: Vector2i, to: Vector2i, speed: float) -> void:
	var crab := _crabs[index]
	crab.direction = to - from
	crab.speed = speed
	var bomb := _state.find_bomb(crab.bomb_id)
	if bomb == null:
		crab.cell = to
		return
	bomb.drift_speed = speed
	_match.bomb_system.apply_drift(bomb.id, from, to)


func apply_grab(index: int, bomb_id: int) -> void:
	var crab := _crabs[index]
	var bomb := _state.find_bomb(bomb_id)
	if bomb == null:
		return
	if bomb.sliding:
		_match.bomb_system.move_key(bomb, crab.cell)
		bomb.stop_slide()
	bomb.set_carried(true)
	crab.bomb_id = bomb_id
	crab.pause_left = Tuning.CRAB_GRAB_TIME
	Audio.play("item_pickup", 0.06, _state.pan_at(bomb.position))
	print("[Match] crab %d grabs a bomb at %s after %.1f s" % [index, bomb.cell, bomb.age()])


func _move(crab: Crab, delta: float) -> void:
	var bomb := _state.find_bomb(crab.bomb_id)
	if bomb != null:
		crab.ride_under(bomb, delta)
		return
	if crab.is_carrying() or (_state.flames.has(crab.cell) and crab.pause_left <= 0.0):
		crab.daze()
	crab.walk(delta)


func _host_decide(index: int) -> void:
	var crab := _crabs[index]
	if crab.is_carrying():
		_host_chase(index)
		return
	if not crab.is_on_centre():
		return
	var bomb: Bomb = _state.bombs.get(crab.cell)
	if bomb != null and _can_grab(bomb):
		_match._rpc_crab_grab.rpc(_state.round_number, index, bomb.id)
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
		_match._rpc_crab_step.rpc(_state.round_number, index, crab.cell, to, speed)


func _host_chase(index: int) -> void:
	var crab := _crabs[index]
	var bomb := _state.find_bomb(crab.bomb_id)
	if bomb == null or bomb.is_moving() or bomb.fuse_left <= 0.0:
		return
	var goals: Dictionary[Vector2i, bool] = {}
	for player: Player in _state.players.values():
		if player.alive:
			goals[ArenaGrid.world_to_cell(player.latest_position)] = true
	if goals.has(bomb.cell):
		return
	var to := Crabs.step_towards(bomb.cell, crab.direction, goals, ArenaGrid.WIDTH * ArenaGrid.HEIGHT, _is_blocked)
	if to != bomb.cell and not _is_blocked(to):
		_match._rpc_crab_step.rpc(_state.round_number, index, bomb.cell, to, Crabs.carry_speed(bomb.fuse_left))


func _can_grab(bomb: Bomb) -> bool:
	return not bomb.carried and not bomb.is_moving() and bomb.fuse_left > 0.0


func _is_blocked(cell: Vector2i) -> bool:
	return _state.arena.grid.is_solid(cell) or _state.bombs.has(cell) or _state.flames.has(cell) \
			or _crabs.any(func(crab: Crab) -> bool: return crab.visible and crab.cell == cell)
