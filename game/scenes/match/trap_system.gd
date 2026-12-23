class_name TrapSystem
extends RefCounted
## Host only: when an enemy's bomb, push or pineapple leaves a player no way out, that enemy gets the
## kill if the player then dies to their own flame.

var _match: Match
var _state: MatchState
var _recheck_in := 0.0


func _init(match_node: Match, state: MatchState) -> void:
	_match = match_node
	_state = state


## Take this just before the action on `cell`, then pass it to host_check.
func host_threats(actor_id: int, cell: Vector2i, flame_range: int) -> Before:
	var before := Before.new()
	for peer_id: int in _state.players:
		var player := _state.players[peer_id]
		var at := ArenaGrid.world_to_cell(player.latest_position)
		if peer_id != actor_id and player.alive \
				and absi(at.x - cell.x) + absi(at.y - cell.y) <= flame_range + Tuning.TRAP_CHECK_CELLS:
			before.near.append(peer_id)
	if not before.near.is_empty():
		before.snap = _match.bot_driver.build_shared_snapshot()
	return before


func host_check(actor_id: int, before: Before) -> void:
	if before.near.is_empty():
		return
	var after := _match.bot_driver.build_shared_snapshot()
	var after_danger := _danger(after)
	var before_danger: Dictionary[Vector2i, PackedVector2Array] = {}
	for peer_id: int in before.near:
		if not _state.players[peer_id].alive or _can_escape(peer_id, after, after_danger):
			continue
		if before_danger.is_empty():
			before_danger = _danger(before.snap)
		if not _can_escape(peer_id, before.snap, before_danger):
			continue
		_state.sealed_by[peer_id] = actor_id
		_state.sealed_until[peer_id] = _state.round_time + Tuning.TRAP_CREDIT_TIME
		print("[Match] player %d sealed in by %d" % [peer_id, actor_id])


## A seal ends once the player has a way out again (a kick, a hammer, a power-up) or its time is up.
func host_tick(delta: float) -> void:
	if _state.sealed_by.is_empty():
		return
	_recheck_in -= delta
	if _recheck_in > 0.0:
		return
	_recheck_in = Tuning.TRAP_RECHECK_TIME
	var snap := _match.bot_driver.build_shared_snapshot()
	var danger := _danger(snap)
	for peer_id: int in _state.sealed_by.keys():
		var player: Player = _state.players.get(peer_id)
		if player == null or not player.alive or _state.round_time > _state.sealed_until[peer_id]:
			_unseal(peer_id)
			continue
		if _can_escape(peer_id, snap, danger):
			_unseal(peer_id)
			print("[Match] player %d no longer sealed in" % peer_id)


func rekey(old_id: int, new_id: int) -> void:
	Trap.rekey(_state.sealed_by, _state.sealed_until, old_id, new_id)


## Who gets the kill when `owner_id`'s flame kills `victim`.
func host_killer(victim: int, owner_id: int) -> int:
	if owner_id != victim or not _state.sealed_by.has(victim):
		return owner_id
	if _state.round_time > _state.sealed_until[victim]:
		return owner_id
	return _state.sealed_by[victim]


func _can_escape(peer_id: int, snap: BotBrain.Snapshot,
		danger: Dictionary[Vector2i, PackedVector2Array]) -> bool:
	var position := _state.players[peer_id].latest_position
	var blocked := _blocked(snap, ArenaGrid.world_to_cell(position))
	var stats := _state.stats_of(peer_id)
	return Trap.can_escape(_state.arena.grid, danger, position, 1.0 / stats.walk_speed(false), blocked,
			stats.confused_left, 1.0 / stats.speed(), Trap.uncorked(snap.tunnels, snap.bombs))


func _unseal(peer_id: int) -> void:
	_state.sealed_by.erase(peer_id)
	_state.sealed_until.erase(peer_id)


func _danger(snap: BotBrain.Snapshot) -> Dictionary[Vector2i, PackedVector2Array]:
	var mines: Dictionary[Vector2i, int] = {}
	for cell: Vector2i in _state.mines:
		mines[cell] = _state.mines[cell].flame_range
	return BotDanger.danger_map(snap.grid, Trap.threats(snap.bombs, snap.pineapples), snap.flames, mines,
			snap.closing)


func _blocked(snap: BotBrain.Snapshot, start: Vector2i) -> Dictionary[Vector2i, bool]:
	var blocked: Dictionary[Vector2i, bool] = {}
	for bomb: BotBrain.BombInfo in snap.bombs:
		if bomb.cell != start:
			blocked[bomb.cell] = true
	return blocked


class Before:
	extends RefCounted
	## Alive enemies of the actor near enough to be sealed in.
	var near: Array[int] = []
	var snap: BotBrain.Snapshot
