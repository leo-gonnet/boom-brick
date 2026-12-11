class_name PowerUpSystem
extends RefCounted
## Power-ups on the floor: drifting, picked up, and the stats each pickup sends to every phone.

const PICKUP_PITCH: Dictionary[PowerUp.Kind, float] = {
	PowerUp.Kind.BOMB: 1.0,
	PowerUp.Kind.FLAME: 1.06,
	PowerUp.Kind.SPEED: 0.94,
	PowerUp.Kind.GLOVE: 0.89,
	PowerUp.Kind.SKATE: 1.12,
}
const NO_PICKUP_CELL := Vector2i(-1, -1)
const LOST_PITCH := 0.7

var _match: Match
var _state: MatchState


func _init(match_node: Match, state: MatchState) -> void:
	_match = match_node
	_state = state


func host_pick_up(peer_id: int, cell: Vector2i) -> void:
	# Where the power-up is drawn: a drifting one is keyed on the cell it heads to.
	var item_cell := _match.bomb_system.power_up_at(cell)
	if item_cell != Items.NO_CELL:
		_state.stats[peer_id].apply(_state.power_ups[item_cell].kind)
		_state.record.line(peer_id).power_ups += 1
		_host_send_stats(peer_id, item_cell)


func host_knock_loose(peer_id: int, cell: Vector2i) -> void:
	var player: Player = _state.players.get(peer_id)
	var stats: PlayerStats = _state.stats.get(peer_id)
	if player == null or not player.alive or stats == null:
		return
	var kind := stats.rarest_stat()
	if kind == PowerUp.Kind.NONE:
		return
	stats.lose(kind)
	print("[Match] power-up knocked loose peer=%d kind=%d cell=%s" % [peer_id, kind, cell])
	_match._rpc_power_up_lost.rpc(peer_id, kind, cell, stats.bomb_capacity, stats.flame_range, stats.speed_bonuses,
			stats.glove, stats.skate)


func host_give_dev_items() -> void:
	if DevFlags.has("give-skate"):
		for peer_id: int in _state.stats:
			_state.stats[peer_id].apply(PowerUp.Kind.SKATE)
			_host_send_stats(peer_id, NO_PICKUP_CELL)
	var name_index := ["blowgun", "mine", "hammer", "pineapple"].find(DevFlags.get_value("give-item"))
	if name_index < 0:
		return
	var kind: PowerUp.Kind = [PowerUp.Kind.BLOWGUN, PowerUp.Kind.MINE, PowerUp.Kind.HAMMER,
			PowerUp.Kind.PINEAPPLE][name_index]
	for peer_id: int in _state.stats:
		_state.stats[peer_id].apply(kind)
		_host_send_stats(peer_id, NO_PICKUP_CELL)


func apply_drift(from: Vector2i, to: Vector2i) -> void:
	var item: PowerUpItem = _state.power_ups.get(from)
	if item == null or _state.power_ups.has(to):
		return
	_state.power_ups.erase(from)
	_state.power_ups[to] = item
	item.drift_to(to, Ice.SPEED_PIXELS if _state.arena.grid.is_ice(from) else Conveyor.SPEED_PIXELS)


func apply_taken(cell: Vector2i, peer_id: int, bomb_capacity: int, flame_range: int, speed_bonuses: int,
		glove: bool, skate: bool, item: int, item_uses: int) -> void:
	if _state.power_ups.has(cell):
		var kind := _state.power_ups[cell].kind
		var pan := _state.pan_at(ArenaGrid.cell_to_world(cell))
		if PowerUp.is_item(kind):
			Audio.play("item_pickup", 0.03, pan)
		else:
			Audio.play("powerup_pickup", 0.02, pan, PICKUP_PITCH.get(kind, 1.0))
		if peer_id == Net.my_id():
			_state.hud.fly_pickup(_state.power_ups[cell])
		_state.power_ups[cell].take()
		_state.power_ups.erase(cell)
	_set_stats(peer_id, bomb_capacity, flame_range, speed_bonuses, glove, skate)
	_match.item_system.set_held(peer_id, item, item_uses)


func apply_lost(peer_id: int, kind: int, cell: Vector2i, bomb_capacity: int, flame_range: int,
		speed_bonuses: int, glove: bool, skate: bool) -> void:
	_set_stats(peer_id, bomb_capacity, flame_range, speed_bonuses, glove, skate)
	if peer_id == Net.my_id():
		_state.hud.set_local_stats(_state.my_stats())
	if _state.power_ups.has(cell):
		_state.power_ups[cell].queue_free()
		_state.power_ups.erase(cell)
	_state.spawn_power_up(cell, kind as PowerUp.Kind)
	var item: PowerUpItem = _state.power_ups.get(cell)
	if item == null:
		return
	Audio.play("powerup_pickup", 0.02, _state.pan_at(item.position), LOST_PITCH)
	if _state.players.has(peer_id):
		item.pop_from(_state.players[peer_id].position)
	if peer_id == Net.my_id():
		_state.hud.pop_stat(item.kind)


func _set_stats(peer_id: int, bomb_capacity: int, flame_range: int, speed_bonuses: int, glove: bool,
		skate: bool) -> void:
	if _state.stats.has(peer_id):
		var stats := _state.stats[peer_id]
		stats.bomb_capacity = bomb_capacity
		stats.flame_range = flame_range
		stats.speed_bonuses = speed_bonuses
		stats.glove = glove
		stats.skate = skate
	if _state.players.has(peer_id):
		_state.players[peer_id].set_skate(skate)


func _host_send_stats(peer_id: int, cell: Vector2i) -> void:
	var stats := _state.stats[peer_id]
	_match._rpc_power_up_taken.rpc(cell, peer_id, stats.bomb_capacity, stats.flame_range,
			stats.speed_bonuses, stats.glove, stats.skate, stats.item, stats.item_uses)
