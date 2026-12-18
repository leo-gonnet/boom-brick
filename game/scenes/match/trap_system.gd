class_name TrapSystem
extends RefCounted
## Host only: when an enemy's bomb, push or pineapple leaves a player no way out, that enemy gets the
## kill if the player then dies to their own flame.

var _match: Match
var _state: MatchState


func _init(match_node: Match, state: MatchState) -> void:
	_match = match_node
	_state = state


## Take this just before the action, then pass it to host_check.
func host_threats() -> BotBrain.Snapshot:
	return _match.bot_driver.build_shared_snapshot()


func host_check(actor_id: int, before: BotBrain.Snapshot) -> void:
	var after := _match.bot_driver.build_shared_snapshot()
	var after_danger: Dictionary[Vector2i, PackedVector2Array] = {}
	var before_danger: Dictionary[Vector2i, PackedVector2Array] = {}
	var built := false
	for peer_id: int in _state.players:
		var player := _state.players[peer_id]
		if peer_id == actor_id or not player.alive:
			continue
		if not built:
			after_danger = _danger(after)
			built = true
		var cell := ArenaGrid.world_to_cell(player.latest_position)
		var step := 1.0 / _state.stats_of(peer_id).speed()
		if Trap.can_escape(_state.arena.grid, after_danger, cell, step, _blocked(after, cell)):
			continue
		if before_danger.is_empty():
			before_danger = _danger(before)
		if not Trap.can_escape(_state.arena.grid, before_danger, cell, step, _blocked(before, cell)):
			continue
		_state.sealed_by[peer_id] = actor_id
		_state.sealed_until[peer_id] = _state.round_time + Tuning.TRAP_CREDIT_TIME
		print("[Match] player %d sealed in by %d" % [peer_id, actor_id])


## A seal ends once the player has a way out again (a kick, a hammer, a power-up) or its time is up.
func host_tick() -> void:
	if _state.sealed_by.is_empty():
		return
	var snap := _match.bot_driver.build_shared_snapshot()
	var danger := _danger(snap)
	for peer_id: int in _state.sealed_by.keys():
		var player: Player = _state.players.get(peer_id)
		if player == null or not player.alive or _state.round_time > _state.sealed_until[peer_id]:
			_unseal(peer_id)
			continue
		var cell := ArenaGrid.world_to_cell(player.latest_position)
		var step := 1.0 / _state.stats_of(peer_id).speed()
		if Trap.can_escape(_state.arena.grid, danger, cell, step, _blocked(snap, cell)):
			_unseal(peer_id)
			print("[Match] player %d no longer sealed in" % peer_id)


## Who gets the kill when `owner_id`'s flame kills `victim`.
func host_killer(victim: int, owner_id: int) -> int:
	if owner_id != victim or not _state.sealed_by.has(victim):
		return owner_id
	if _state.round_time > _state.sealed_until[victim]:
		return owner_id
	return _state.sealed_by[victim]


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
