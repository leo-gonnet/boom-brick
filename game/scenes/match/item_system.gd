class_name ItemSystem
extends RefCounted

const MINE_MARKER_TEXTURE := preload("res://assets/sprites/mine_marker.png")
const MINE_MARKER_ALPHA := 0.55

var _match: Match
var _state: MatchState


func _init(match_node: Match, state: MatchState) -> void:
	_match = match_node
	_state = state


func host_try_use(peer_id: int, cell: Vector2i, direction: Vector2i) -> void:
	if not _state.is_live():
		return
	var player: Player = _state.players.get(peer_id)
	var stats: PlayerStats = _state.stats.get(peer_id)
	if player == null or not player.alive or stats == null or not stats.has_item() or stats.is_asleep():
		return
	if _state.item_actions.has(peer_id) or absi(direction.x) + absi(direction.y) != 1:
		return
	var known := Tunnels.acting_cell(ArenaGrid.world_to_cell(player.latest_position), player.latest_in_bubble)
	if absi(known.x - cell.x) + absi(known.y - cell.y) > Tuning.MAX_BOMB_DISTANCE or _state.arena.grid.is_solid(cell):
		return
	var kind := stats.item
	if kind == PowerUp.Kind.MINE:
		if not Items.can_bury(_state.arena.grid, cell, _state.bombs, _state.mines, _state.flames):
			return
		var mine := Items.Mine.new()
		mine.id = _state.next_bomb_id
		mine.cell = cell
		mine.owner_id = peer_id
		mine.flame_range = stats.flame_range
		_state.next_bomb_id += 1
		_state.mines[cell] = mine
		if peer_id == Net.my_id():
			apply_mine_buried(mine.id, cell)
		elif _match.multiplayer.get_peers().has(peer_id):  # not a bot, nor a dropped seat on autopilot
			_match._rpc_mine_buried.rpc_id(peer_id, mine.id, cell)
		print("[Match] mine buried owner=%d" % peer_id)
	else:
		if kind == PowerUp.Kind.PINEAPPLE:
			var landing := Items.pineapple_landing(_state.arena.grid, cell, direction)
			var before := _match.trap_system.host_threats(peer_id, landing, stats.flame_range)
			_match._rpc_pineapple_thrown.rpc(_state.next_pineapple_id, peer_id, cell, landing, stats.flame_range,
					_state.round_time)
			_state.next_pineapple_id += 1
			_match.trap_system.host_check(peer_id, before)
		elif kind == PowerUp.Kind.BLOWGUN:
			var shooter := player.latest_position if known == cell else ArenaGrid.cell_to_world(cell)
			_match._rpc_dart_shot.rpc(_state.next_dart_id, peer_id, Items.dart_start(shooter, direction),
					direction, _state.round_time)
			_state.next_dart_id += 1
		# The throw and blow poses are actions too (nothing on expiry): no bomb or item meanwhile.
		var action := ItemSystem.ItemAction.new()
		action.kind = kind
		action.direction = direction
		action.time_left = action_time(kind)
		_state.item_actions[peer_id] = action
	stats.use_item()
	_state.record.line(peer_id).items += 1
	print("[Match] item used kind=%d owner=%d" % [kind, peer_id])
	_match._rpc_item_used.rpc(peer_id, kind, direction, stats.item, stats.item_uses)


func host_tick_actions(delta: float) -> void:
	if _state.item_actions.is_empty():
		return
	for peer_id: int in _state.item_actions.keys():
		var action: ItemSystem.ItemAction = _state.item_actions.get(peer_id)
		if action == null:
			continue
		action.time_left -= delta
		if action.time_left > 0.0:
			continue
		_state.item_actions.erase(peer_id)
		var player: Player = _state.players.get(peer_id)
		if player == null or not player.alive:
			continue
		if action.kind == PowerUp.Kind.HAMMER:
			_host_smash(peer_id, player.latest_position, action.direction)


func host_triggered_mines(delta: float) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	if _state.mines.is_empty():
		return result
	var occupied: Array[Vector2i] = []
	for player: Player in _state.players.values():
		if player.alive:
			occupied.append(ArenaGrid.world_to_cell(player.latest_position))
	for mine: Items.Mine in _state.mines.values():
		var mine_owner: Player = _state.players.get(mine.owner_id)
		var owner_cell := Items.NO_CELL
		if mine_owner != null and mine_owner.alive:
			owner_cell = ArenaGrid.world_to_cell(mine_owner.latest_position)
		if mine.update(owner_cell, occupied, delta):
			result.append(mine.cell)
			print("[Match] mine triggered owner=%d" % mine.owner_id)
	return result


func _host_smash(peer_id: int, hammer_position: Vector2, facing: Vector2i) -> void:
	var target := Items.hammer_target(ArenaGrid.world_to_cell(hammer_position), facing)
	var smash := Items.hammer_smash(_state.arena.grid, target)
	var drop := PowerUp.roll(_state.rng) if smash == Items.Smash.BREAK_BRICK else PowerUp.Kind.NONE
	_match._rpc_hammer_smash.rpc(peer_id, target, smash, drop)
	if smash == Items.Smash.BREAK_BRICK:
		_state.record.line(peer_id).bricks += 1
	if smash == Items.Smash.SHAKE_TREE:
		_host_shake_tree(target)
	var bomb: Bomb = _state.bombs.get(target)
	if bomb != null or _state.mines.has(target):
		if bomb != null:
			bomb.stop_slide()
			bomb.drifting = false
		_match.bomb_system.host_explode([target] as Array[Vector2i])
	for victim: int in Items.hammer_victims(hammer_position, facing, _state.alive_positions(peer_id)):
		_match._rpc_player_died.rpc(victim, peer_id, MatchRecord.Cause.HAMMER, PackedInt32Array())


func _host_shake_tree(tree: Vector2i) -> void:
	var spot := _match.bomb_system.host_banana_spot(tree, Explosion.Result.new(), {})
	if spot == tree:
		return
	_state.tree_timers[tree] = Tuning.TREE_REGROW_TIME
	_match._rpc_explosion.rpc(PackedInt32Array(), PackedInt32Array(), PackedInt32Array(),
			MatchState.pack_cells([tree]), PackedInt32Array(),
			PackedInt32Array([spot.x, spot.y, PowerUp.roll(_state.rng, 1.0)]))
	_match.bomb_system.host_start_slides([tree] as Array[Vector2i], [spot] as Array[Vector2i])


func advance_darts(delta: float) -> void:
	for dart: Dart in _state.darts.values():
		if dart.flying:
			_fly_dart(dart, Items.dart_speed(dart.owner_id) * delta)


## Moves a dart up to `distance`. Only the host hits players; a peer stops its dart at walls and bombs
## and waits for the host's word on hits.
func _fly_dart(dart: Dart, distance: float) -> void:
	var targets: Dictionary[int, Vector2] = {}
	if Net.is_host():
		targets = _state.alive_positions(dart.owner_id)
	var hit := Items.trace_dart(_state.arena.grid, dart.position, dart.direction, distance,
			_state.bombs, targets, dart.start_cell, dart.owner_id == Keeper.OWNER_ID)
	dart.position += Vector2(dart.direction) * hit.travelled
	if not hit.is_over():
		return
	if Net.is_host():
		var from_keeper := dart.owner_id == Keeper.OWNER_ID
		if hit.victim != 0 and not from_keeper:
			_state.record.line(dart.owner_id).dart_hits += 1
		_match._rpc_dart_ended.rpc(dart.id, dart.position, hit.victim, from_keeper)
		if from_keeper:
			return
		if hit.victim != 0:
			var victim_cell := ArenaGrid.world_to_cell(_state.players[hit.victim].latest_position)
			var knocked := Items.knock_cell(_state.arena.grid, victim_cell, ArenaGrid.world_to_cell(dart.position),
					dart.start_cell, dart.direction, _state.bombs, _state.power_ups)
			if knocked != Items.NO_CELL:
				_match.power_up_system.host_knock_loose(hit.victim, knocked)
		elif hit.blocked and _state.arena.grid.get_cell(hit.stop_cell) == ArenaGrid.Cell.TREE:
			_host_shake_tree(hit.stop_cell)
	else:
		_state.darts.erase(dart.id)
		dart.land(dart.position)


func advance_pineapples(delta: float) -> void:
	for pineapple: Items.Pineapple in _state.pineapples.values():
		pineapple.time_left -= delta
		if pineapple.time_left > 0.0:
			continue
		_state.pineapples.erase(pineapple.id)
		var origin: Vector2i = _state.pineapple_origins.get(pineapple.id, pineapple.landing)
		_state.pineapple_origins.erase(pineapple.id)
		if Net.is_host():
			var landing := pineapple.landing
			if _state.arena.grid.is_solid(landing):
				var direction := Vector2i(signi(landing.x - origin.x), signi(landing.y - origin.y))
				landing = Items.pineapple_landing(_state.arena.grid, origin, direction)
				if _state.arena.grid.is_solid(landing):
					landing = _free_neighbour(landing)
				if _state.arena.grid.is_solid(landing):
					# Nowhere free to land: fizzle (clients already dropped it on their own timer).
					continue
			print("[Match] pineapple exploded owner=%d landing=%s" % [pineapple.owner_id, landing])
			_match.bomb_system.host_explode([landing] as Array[Vector2i], {landing: pineapple.flame_range},
					pineapple.owner_id, MatchRecord.Cause.PINEAPPLE)


func _free_neighbour(cell: Vector2i) -> Vector2i:
	for step: Vector2i in [Vector2i.UP, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT]:
		var next := cell + step
		if ArenaGrid.is_inside(next) and not _state.arena.grid.is_solid(next):
			return next
	return cell


func tick_timers(delta: float) -> void:
	for peer_id: int in _state.stats:
		var stats := _state.stats[peer_id]
		if stats.confused_left > 0.0:
			stats.confused_left = maxf(stats.confused_left - delta, 0.0)
			if not stats.is_confused() and _state.players.has(peer_id):
				_state.players[peer_id].set_confused(false)
		if stats.sleep_left > 0.0:
			stats.sleep_left = maxf(stats.sleep_left - delta, 0.0)
			if not stats.is_asleep() and _state.players.has(peer_id):
				_state.players[peer_id].set_asleep(false)
	for pilot: PilotController.Pilot in _state.pilots.values():
		pilot.busy = maxf(pilot.busy - delta, 0.0)


func stop() -> void:
	for peer_id: int in _state.players:
		_state.players[peer_id].stop_item_action()
		_state.players[peer_id].set_confused(false)
		_state.players[peer_id].set_asleep(false)
		_state.stats_of(peer_id).confused_left = 0.0
		_state.stats_of(peer_id).sleep_left = 0.0
	for pilot: PilotController.Pilot in _state.pilots.values():
		pilot.busy = 0.0
	for dart: Dart in _state.darts.values():
		dart.land(dart.position)
	_state.darts.clear()
	for flying: FlyingPineapple in _state.pineapple_layer.get_children():
		flying.cancel()
	_state.pineapples.clear()
	_state.pineapple_origins.clear()
	_state.item_actions.clear()


func apply_used(peer_id: int, kind: int, direction: Vector2i, item: int, uses: int) -> void:
	set_held(peer_id, item, uses)
	var duration := action_time(kind as PowerUp.Kind)
	if duration <= 0.0 or not _state.players.has(peer_id) or not _state.players[peer_id].alive:
		return
	_state.players[peer_id].start_item_action(kind as PowerUp.Kind, direction, duration)
	var pan := _state.pan_at(_state.players[peer_id].position)
	if kind == PowerUp.Kind.HAMMER:
		Audio.play("hammer_windup", 0.04, pan)
	if _state.pilots.has(peer_id):
		_state.pilots[peer_id].busy = duration


func apply_mine_buried(mine_id: int, cell: Vector2i) -> void:
	if _state.mine_markers.has(mine_id):
		return
	var marker := Sprite2D.new()
	marker.texture = MINE_MARKER_TEXTURE
	marker.position = ArenaGrid.cell_to_world(cell)
	marker.modulate.a = MINE_MARKER_ALPHA
	_state.mine_layer.add_child(marker)
	_state.mine_markers[mine_id] = marker
	Audio.play("mine_bury", 0.06, _state.pan_at(marker.position))


func apply_dart_shot(dart_id: int, owner_id: int, from: Vector2, direction: Vector2i, start_time: float) -> void:
	if _state.darts.has(dart_id):
		return
	var dart := Dart.new()
	dart.setup(dart_id, owner_id, from, direction)
	_state.dart_layer.add_child(dart)
	_state.darts[dart_id] = dart
	Audio.play("blowgun_puff", 0.06, _state.pan_at(from))
	# A peer hears of the shot late: skip the flight already done so its dart flies level with the host's.
	var late := clampf(_state.round_time - start_time, 0.0, Tuning.DART_MAX_CATCH_UP)
	if late > 0.0 and not Net.is_host():
		_fly_dart(dart, Items.dart_speed(owner_id) * late)
		dart.reset_physics_interpolation()


## from_keeper comes from the host: a peer may have stopped and dropped its own dart already.
func apply_dart_ended(dart_id: int, end: Vector2, victim_id: int, from_keeper: bool) -> void:
	var dart: Dart = _state.darts.get(dart_id)
	if dart != null:
		_state.darts.erase(dart_id)
		dart.land(end)
	var victim: Player = _state.players.get(victim_id)
	if victim != null and victim.alive and from_keeper:
		_put_to_sleep(victim_id)
	elif victim != null and victim.alive:
		_state.stats[victim_id].confused_left = Tuning.CONFUSE_TIME
		victim.set_confused(true)
		Audio.play("dart_hit", 0.05, _state.pan_at(victim.position))
	if Net.is_host():
		print("[Match] dart ended victim=%d" % victim_id)


func _put_to_sleep(victim_id: int) -> void:
	var victim := _state.players[victim_id]
	_state.stats[victim_id].sleep_left = Tuning.SLEEP_TIME
	victim.set_asleep(true)
	var pilot: PilotController.Pilot = _state.pilots.get(victim_id)
	if pilot != null:
		pilot.busy = maxf(pilot.busy, Tuning.SLEEP_TIME)
		pilot.intent.stop()
	Audio.play("fall_asleep", 0.04, _state.pan_at(victim.position))


func apply_pineapple_thrown(pineapple_id: int, owner_id: int, from: Vector2i, landing: Vector2i,
		flame_range: int, start_time: float) -> void:
	if _state.pineapples.has(pineapple_id):
		return
	var elapsed := clampf(_state.round_time - start_time, 0.0, Tuning.PINEAPPLE_FLIGHT)
	var pineapple := Items.Pineapple.new()
	pineapple.id = pineapple_id
	pineapple.owner_id = owner_id
	pineapple.landing = landing
	pineapple.flame_range = flame_range
	pineapple.time_left = Tuning.PINEAPPLE_FLIGHT - elapsed
	_state.pineapples[pineapple_id] = pineapple
	_state.pineapple_origins[pineapple_id] = from
	var thrower: Player = _state.players.get(owner_id)
	var start := thrower.position if thrower != null else ArenaGrid.cell_to_world(from)
	var flying := FlyingPineapple.new()
	_state.pineapple_layer.add_child(flying)
	flying.setup(start, landing, elapsed)
	Audio.play("pineapple_throw", 0.06, _state.pan_at(start))
	if Net.is_host():
		print("[Match] pineapple thrown owner=%d from=%s landing=%s" % [owner_id, from, landing])


func apply_hammer_smash(peer_id: int, cell: Vector2i, smash: int, drop: int) -> void:
	if _state.players.has(peer_id):
		_state.players[peer_id].smash()
	var pan := _state.pan_at(ArenaGrid.cell_to_world(cell))
	Audio.play("hammer_smash", 0.05, pan)
	match smash:
		Items.Smash.BREAK_BRICK:
			Audio.play("brick_break", 0.06, pan)
			_state.arena.destroy_brick(cell)
			_state.spawn_power_up(cell, drop as PowerUp.Kind)
		Items.Smash.CLEAR_BLOCK:
			_state.arena.clear_block(cell)
			_state.tree_timers.erase(cell)
	if Net.is_host():
		print("[Match] hammer smash cell=%s smash=%d" % [cell, smash])


func set_held(peer_id: int, item: int, uses: int) -> void:
	var kind := item as PowerUp.Kind if PowerUp.is_item(item as PowerUp.Kind) else PowerUp.Kind.NONE
	if _state.stats.has(peer_id):
		_state.stats[peer_id].item = kind
		_state.stats[peer_id].item_uses = uses if kind != PowerUp.Kind.NONE else 0
	if _state.players.has(peer_id):
		_state.players[peer_id].set_held_item(kind, uses)
	if peer_id == Net.my_id():
		_state.hud.set_local_stats(_state.my_stats())


static func action_time(kind: PowerUp.Kind) -> float:
	match kind:
		PowerUp.Kind.BLOWGUN:
			return Tuning.BLOW_TIME
		PowerUp.Kind.HAMMER:
			return Tuning.HAMMER_WINDUP
		PowerUp.Kind.PINEAPPLE:
			return Tuning.THROW_TIME
	return 0.0


class ItemAction:
	extends RefCounted
	var kind := PowerUp.Kind.NONE
	var direction := Vector2i.DOWN
	var time_left := 0.0
