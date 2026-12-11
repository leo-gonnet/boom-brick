class_name KeeperSystem
extends RefCounted
## The zoo keeper: visits on the round clock, feeds bananas or, when mad, shoots one tracking dart.
## Its state lives in MatchState, where the bots read it.

const STILL_DISTANCE := 0.5

var _match: Match
var _state: MatchState
var _view := ZooView.new()


func _init(match_node: Match, state: MatchState) -> void:
	_match = match_node
	_state = state


func add_view(world: Node2D, above: Node) -> Node:
	_view.name = "Zoo"
	_view.setup(_state.arena, _state.bombs)
	world.add_child(_view)
	world.move_child(_view, above.get_index() + 1)
	return _view


func reset_round() -> void:
	_view.reset(_state.has_keeper)


func peek(countdown: float) -> void:
	if _state.has_keeper:
		_view.peek(countdown)


func stop() -> void:
	_view.stop()


func advance(delta: float) -> void:
	if not _state.has_keeper:
		return
	if Net.is_host() and _state.phase == MatchState.Phase.PLAYING:
		var planned := Keeper.planned_by(_state.round_time)
		while _state.keeper_planned < planned:
			var visit := _state.keeper_planned
			_state.keeper_planned += 1
			if _state.round_time - Keeper.plan_time(visit) <= Tuning.KEEPER_WARNING:
				_host_plan_visit(visit)
		_host_act(delta)
	if _state.phase == MatchState.Phase.PLAYING:
		_view.advance(_state.round_time)


func apply_visit(visit: int, mood: int, post: Vector2i, cells: PackedInt32Array) -> void:
	if not _state.has_keeper or mood < 0 or mood >= Keeper.Mood.size() or not Keeper.is_valid_post(post) \
			or cells.size() > 2 * Tuning.KEEPER_FEED_MAX:
		return
	_state.keeper_visit = visit
	_state.keeper_mood = mood as Keeper.Mood
	_state.keeper_post = post
	_state.keeper_cells = MatchState.unpack_cells(cells)
	_state.keeper_shot_at = -1.0
	_state.keeper_fed = _state.keeper_mood == Keeper.Mood.MAD
	_view.show_visit(visit, _state.keeper_mood, post, _state.keeper_cells)
	if Net.is_host():
		print("[Match] keeper visit %d mood=%d post=%s" % [visit, mood, post])


func apply_moved(visit: int, post: Vector2i) -> void:
	if visit != _state.keeper_visit or not Keeper.is_valid_post(post) or _state.keeper_shot_at >= 0.0:
		return
	_state.keeper_post = post
	_view.move_keeper(post)


func apply_fed(drops: PackedInt32Array) -> void:
	_view.bananas_landed()
	for index: int in range(0, drops.size() - 2, 3):
		var cell := Vector2i(drops[index], drops[index + 1])
		var kind := drops[index + 2]
		if ArenaGrid.is_inside(cell) and kind != PowerUp.Kind.NONE and PowerUp.Kind.values().has(kind):
			_state.spawn_power_up(cell, kind as PowerUp.Kind)
			Audio.play("banana_land", 0.06, _state.pan_at(ArenaGrid.cell_to_world(cell)))


func apply_dart_shot(owner_id: int, start_time: float) -> void:
	if owner_id == Keeper.OWNER_ID and _state.keeper_shot_at < 0.0:
		_state.keeper_shot_at = start_time
		_view.fired(start_time)


func _host_plan_visit(visit: int) -> void:
	var grid := _state.arena.grid
	var mood := Keeper.pick_mood(_state.rng)
	var post := Keeper.pick_post(grid, _state.rng)
	var cells: Array[Vector2i] = []
	var target := 0
	if mood == Keeper.Mood.FEED:
		cells = Keeper.pick_feed_cells(grid, _state.bombs, _state.power_ups, _state.rng)
	else:
		target = _host_pick_target()
		if target != 0:
			var side := Vector2i(_state.rng.randi_range(0, 1) * (ArenaGrid.WIDTH - 1), post.y)
			var target_cell := ArenaGrid.world_to_cell(_state.players[target].latest_position)
			post = Keeper.track_post(grid, side, target_cell, _state.bombs)
	_match._rpc_keeper_visit.rpc(_state.round_number, visit, mood, post, MatchState.pack_cells(cells))
	_state.keeper_target = target
	_state.keeper_still = 0.0
	_state.keeper_target_seen = Vector2.INF


func _host_pick_target() -> int:
	var alive := _state.alive_ids()
	if alive.is_empty():
		return 0
	return alive[_state.rng.randi_range(0, alive.size() - 1)]


func _host_aim(visit: int, delta: float) -> void:
	if _state.keeper_shot_at >= 0.0:
		return
	var target: Player = _state.players.get(_state.keeper_target)
	if target == null or not target.alive:
		_state.keeper_target = _host_pick_target()
		_state.keeper_still = 0.0
		_state.keeper_target_seen = Vector2.INF
		target = _state.players.get(_state.keeper_target)
		if target == null:
			return
	if target.latest_position.distance_to(_state.keeper_target_seen) < STILL_DISTANCE:
		_state.keeper_still += delta
	else:
		_state.keeper_still = 0.0
		_state.keeper_target_seen = target.latest_position
	var target_cell := ArenaGrid.world_to_cell(target.latest_position)
	var post := Keeper.track_post(_state.arena.grid, _state.keeper_post, target_cell, _state.bombs)
	if post != _state.keeper_post:
		_match._rpc_keeper_moved.rpc(_state.round_number, visit, post)
	if Keeper.fires(_state.round_time, visit, _state.keeper_still):
		_match._rpc_dart_shot.rpc(_state.next_dart_id, Keeper.OWNER_ID, Keeper.dart_start(_state.keeper_post),
				Keeper.direction(_state.keeper_post), _state.round_time)
		_state.next_dart_id += 1


func _host_act(delta: float) -> void:
	var visit := _state.keeper_visit
	if visit < 0:
		return
	if _state.keeper_mood == Keeper.Mood.MAD:
		_host_aim(visit, delta)
		return
	if _state.keeper_fed or _state.round_time < Keeper.land_time(visit):
		return
	_state.keeper_fed = true
	var drops := PackedInt32Array()
	for cell: Vector2i in _state.keeper_cells:
		if Keeper.can_land(_state.arena.grid, cell, _state.bombs, _state.power_ups):
			drops.append_array([cell.x, cell.y, PowerUp.roll(_state.rng, 1.0)])
	_match._rpc_keeper_fed.rpc(_state.round_number, drops)
