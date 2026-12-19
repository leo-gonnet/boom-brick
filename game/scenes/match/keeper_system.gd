class_name KeeperSystem
extends RefCounted
## The zoo keeper: visits on the round clock, feeds bananas or, when mad, pops up in a player's row and shoots
## one dart. Its state lives in MatchState, where the bots read it.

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


func advance() -> void:
	if not _state.has_keeper:
		return
	if Net.is_host() and _state.phase == MatchState.Phase.PLAYING:
		var planned := Keeper.planned_by(_state.round_time)
		while _state.keeper_planned < planned:
			var visit := _state.keeper_planned
			_state.keeper_planned += 1
			if _state.round_time - Keeper.plan_time(visit) <= Tuning.KEEPER_WARNING:
				_host_plan_visit(visit)
		_host_act()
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
	_state.keeper_fired = _state.keeper_mood == Keeper.Mood.FEED
	_state.keeper_fed = _state.keeper_mood == Keeper.Mood.MAD
	_view.show_visit(visit, _state.keeper_mood, post, _state.keeper_cells)
	if Net.is_host():
		print("[Match] keeper visit %d mood=%d post=%s" % [visit, mood, post])


func apply_fed(drops: PackedInt32Array) -> void:
	_view.bananas_landed()
	for index: int in range(0, drops.size() - 2, 3):
		var cell := Vector2i(drops[index], drops[index + 1])
		var kind := drops[index + 2]
		if ArenaGrid.is_inside(cell) and kind != PowerUp.Kind.NONE and PowerUp.Kind.values().has(kind):
			_state.spawn_power_up(cell, kind as PowerUp.Kind)
			Audio.play("banana_land", 0.06, _state.pan_at(ArenaGrid.cell_to_world(cell)))


func _host_plan_visit(visit: int) -> void:
	if Keeper.pick_mood(_state.rng) == Keeper.Mood.MAD:
		_state.keeper_mad_visit = visit
		return
	var cells := Keeper.pick_feed_cells(_state.arena.grid, _state.bombs, _state.power_ups, _state.rng)
	_match._rpc_keeper_visit.rpc(_state.round_number, visit, Keeper.Mood.FEED, Keeper.pick_post(_state.arena.grid, _state.rng),
			MatchState.pack_cells(cells))


func _host_send_mad(visit: int) -> void:
	var targets: Array[Vector2i] = []
	for id: int in _state.alive_ids():
		targets.append(ArenaGrid.world_to_cell(_state.players[id].latest_position))
	var post := Keeper.aim_post(_state.arena.grid, targets, _state.rng, _state.bombs)
	if post != Keeper.NO_POST:
		_match._rpc_keeper_visit.rpc(_state.round_number, visit, Keeper.Mood.MAD, post, PackedInt32Array())


func _host_act() -> void:
	var mad_visit := _state.keeper_mad_visit
	if mad_visit >= 0 and _state.round_time >= Keeper.aim_send_time(mad_visit):
		_state.keeper_mad_visit = -1
		if _state.round_time < Keeper.visit_time(mad_visit):
			_host_send_mad(mad_visit)
	var visit := _state.keeper_visit
	if visit < 0 or _state.round_time < Keeper.visit_time(visit):
		return
	if not _state.keeper_fired:
		_state.keeper_fired = true
		_match._rpc_dart_shot.rpc(_state.next_dart_id, Keeper.OWNER_ID, Keeper.dart_start(_state.keeper_post),
				Keeper.direction(_state.keeper_post), _state.round_time)
		_state.next_dart_id += 1
	if _state.keeper_fed or _state.round_time < Keeper.land_time(visit):
		return
	_state.keeper_fed = true
	var drops := PackedInt32Array()
	for cell: Vector2i in _state.keeper_cells:
		if Keeper.can_land(_state.arena.grid, cell, _state.bombs, _state.power_ups):
			drops.append_array([cell.x, cell.y, PowerUp.roll(_state.rng, 1.0)])
	_match._rpc_keeper_fed.rpc(_state.round_number, drops)
