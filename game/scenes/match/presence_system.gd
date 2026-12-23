class_name PresenceSystem
extends RefCounted
## Phones that pause, go away or come back: the freeze, the autopilot that plays an away seat,
## and the handover when its phone is back.

var _match: Match
var _state: MatchState
var _clock: RoundClock
var _frozen_since := 0
var _missed_start: Dictionary[int, bool] = {}


func _init(match_node: Match, state: MatchState, clock: RoundClock) -> void:
	_match = match_node
	_state = state
	_clock = clock


func on_away_changed(peer_id: int, away: bool) -> void:
	_state.hud.set_away(peer_id, away)
	var player: Player = _state.players.get(peer_id)
	if player != null:
		player.set_bot_level(Net.get_look_level(peer_id))
	if not Net.is_host():
		if player != null and peer_id != Net.my_id():
			player.reset_snapshots()
		return
	var playing := _state.phase == MatchState.Phase.COUNTDOWN or _state.is_live()
	if away and player != null and player.alive and playing:
		_start_autopilot(peer_id)
	elif not away:
		_stop_autopilot(peer_id)
		if _match.multiplayer.get_peers().has(peer_id):
			var at := player.position if player != null else Vector2.ZERO
			var facing := int(player.facing) if player != null else 0
			_match._rpc_handover.rpc_id(peer_id, _state.round_number if player != null else 0, at, facing)


## Host, at a round start: a phone still loading drops the start RPCs, so the autopilot plays its seat.
func cover_missed_start(ready_peers: Dictionary[int, bool]) -> void:
	for peer_id: int in Seats.active_humans(Net.players, Net.get_player_ids()):
		if peer_id != Net.HOST_ID and not ready_peers.has(peer_id):
			_missed_start[peer_id] = true
			Net.set_seat_away(peer_id, true)


## Host, before a round start: ready phones take their seat back.
func end_missed_starts(ready_peers: Dictionary[int, bool]) -> void:
	for peer_id: int in _missed_start.keys():
		if ready_peers.has(peer_id) or not Net.players.has(peer_id):
			_missed_start.erase(peer_id)
			Net.set_seat_away(peer_id, false)


func missed_start(peer_id: int) -> bool:
	return _missed_start.has(peer_id)


## Host: the phone sends positions, so the start reached it after all: it takes its seat back.
func on_position_heard(peer_id: int) -> void:
	if _missed_start.erase(peer_id):
		Net.set_seat_away(peer_id, false)


func apply_handover(round_number: int, at: Vector2, facing: int) -> void:
	_state.awaiting_handover = false
	var me := _state.local_player()
	if round_number != _state.round_number or me == null or not me.alive or not at.is_finite():
		return
	var place := at.clamp(Vector2.ZERO, Arena.PIXEL_SIZE)
	me.set_local_state(place, clampi(facing, 0, Player.Facing.size() - 1) as Player.Facing)
	me.reset_physics_interpolation()
	var pilot: PilotController.Pilot = _state.pilots.get(Net.my_id())
	me.set_in_bubble(false)
	if pilot != null:
		pilot.bubble_left = 0.0
		pilot.vent_armed = false
		pilot.ignored = _bombs_under(place)
		# A slide or move from before the pause would carry the player off on its own.
		pilot.slide = Vector2i.ZERO
		pilot.intent.stop()
	print("[Match] back in control")


func on_leave_dialog_toggled(open: bool) -> void:
	if not Net.solo:
		return
	if open:
		_freeze()
	else:
		_unfreeze()


func on_app_paused() -> void:
	if Net.solo:
		_state.hud.open_leave_dialog()


func on_app_resumed(paused_ms: int) -> void:
	if Net.solo:
		return
	if Net.is_host():
		_clock.skip_pause(paused_ms)
		return
	var me := _state.local_player()
	var playing := _state.phase == MatchState.Phase.COUNTDOWN or _state.is_live()
	_state.awaiting_handover = me != null and me.alive and playing


func on_host_away_changed(away: bool, paused_ms: int) -> void:
	if away:
		_freeze()
		_state.hud.show_host_away(Net.AWAY_TIMEOUT_MS / 1000.0)
	else:
		_unfreeze(paused_ms)
		_state.hud.hide_notice()


func _start_autopilot(peer_id: int) -> void:
	if _match.bot_driver.has_brain(peer_id):
		return
	var player := _state.players[peer_id]
	player.set_driven_here(true)
	var pilot := PilotController.Pilot.new()
	pilot.ignored = _bombs_under(player.position)
	pilot.busy = _state.stats_of(peer_id).sleep_left
	_state.pilots[peer_id] = pilot
	var brain := BotBrain.new(Tuning.AUTOPILOT_LEVEL as BotBrain.Level)
	brain.set_seed(_state.rng.randi())
	_match.bot_driver.add_brain(peer_id, brain)
	print("[Match] autopilot on for %d" % peer_id)


func _stop_autopilot(peer_id: int) -> void:
	if not _match.bot_driver.has_brain(peer_id):
		return
	_match.bot_driver.remove_brain(peer_id)
	_state.pilots.erase(peer_id)
	var player: Player = _state.players.get(peer_id)
	if player != null:
		player.set_driven_here(false)
	print("[Match] autopilot off for %d" % peer_id)


func _bombs_under(at: Vector2) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for cell: Vector2i in Movement.overlapping_cells(at):
		if _state.bombs.has(cell):
			cells.append(cell)
	return cells


func _freeze() -> void:
	if _frozen_since != 0:
		return
	_frozen_since = Time.get_ticks_msec()
	_match.get_tree().paused = true
	print("[Match] paused")


## The round clock skips the freeze as timed here. host_paused_ms: the host's own count of its pause
## (-1: none). Its clock can stop while the phone sleeps, so it only moves the host's clock, and its
## positions are timed afresh (see RoundClock.now).
func _unfreeze(host_paused_ms: int = -1) -> void:
	if _frozen_since == 0:
		return
	var frozen := Time.get_ticks_msec() - _frozen_since
	_frozen_since = 0
	_match.get_tree().paused = false
	_clock.skip_pause(frozen, frozen if host_paused_ms < 0 else host_paused_ms)
	if host_paused_ms >= 0:
		for peer_id: int in _state.players:
			if peer_id == Net.HOST_ID or Net.is_bot(peer_id) or Net.is_away(peer_id):
				_state.players[peer_id].reset_snapshots()
	print("[Match] resumed after %d ms" % frozen)
