class_name Match
extends Control

const Phase := MatchState.Phase
const PLAYER_SCENE := preload("res://scenes/match/player.tscn")

const READY_TIMEOUT := 3.0
const SEND_RATE := 30.0
const VIEW_RECT := Rect2(Vector2(0.0, ArenaGrid.CELL_SIZE / 2.0),
		Arena.PIXEL_SIZE - Vector2(0.0, ArenaGrid.CELL_SIZE))
const SIDE_GUTTER := 172.0
const TOP_GUTTER := 96.0
const MARGIN := 8.0
const HURRY_MUSIC_SPEED := 1.12
const STING_DUCK_TIME := 1.6
const PICKUP_PITCH: Dictionary[PowerUp.Kind, float] = {
	PowerUp.Kind.BOMB: 1.0,
	PowerUp.Kind.FLAME: 1.06,
	PowerUp.Kind.SPEED: 0.94,
	PowerUp.Kind.GLOVE: 0.89,
	PowerUp.Kind.SKATE: 1.12,
}

var bot_driver: BotDriver
var pilot_controller: PilotController
var bomb_system: BombSystem
var item_system: ItemSystem

var _state := MatchState.new()
var _map_kind := MapGen.Kind.JUNGLE
var _target_score := Tuning.DEFAULT_TARGET_SCORE
var _scores: Dictionary[int, int] = {}

var _go_ms := 0.0
var _host_go_ms := 0.0
## Tests only (--sim-clock, single player): the round clock counts physics steps, not the wall clock,
## so a run with --fixed-fps goes as fast as the CPU allows.
var _sim_clock := DevFlags.has("sim-clock") and Net.solo
var _sim_time := 0.0

var _pace := 1.0

var _ready_peers: Dictionary[int, bool] = {}
var _end_timer := 0.0
var _started_with_several := false
var _hurried := false
var _last_tick := 0
var _profiling := DevFlags.has("profile")
var _frame_us := PackedInt64Array()

@onready var _view: Control = %View
@onready var _world: Node2D = %World
@onready var _arena: Arena = %Arena
@onready var _aim: PineappleAim = %Aim
@onready var _closing: ClosingWalls = %ClosingWalls
@onready var _hud: Hud = %Hud


func _init() -> void:
	bot_driver = BotDriver.new(self, _state)
	pilot_controller = PilotController.new(self, _state)
	bomb_system = BombSystem.new(self, _state)
	item_system = ItemSystem.new(self, _state)


func _ready() -> void:
	resized.connect(_layout)
	_hud.safe_area_changed.connect(_layout)
	_layout.call_deferred()
	_hud.leave_confirmed.connect(Net.leave)
	Net.player_left.connect(_on_player_left)
	_state.arena = _arena
	_state.hud = _hud
	_state.power_up_layer = %PowerUps
	_state.mine_layer = %Mines
	_state.bomb_layer = %Bombs
	_state.flame_layer = %Flames
	_state.player_layer = %Players
	_state.dart_layer = %Darts
	_state.pineapple_layer = %Pineapples
	_state.is_solid = Movement.solid_check(_arena.grid, _state.bombs)
	_closing.setup(_arena, _state.closing_order)
	if DevFlags.has("fast-rounds"):
		_pace = Tuning.FAST_ROUNDS_PACE
	print("[Match] ready with %d players" % Net.players.size())
	if Net.is_host():
		# One seed drives the maps, drops and host bots: --seed=N replays a single player match exactly.
		_state.rng.seed = int(DevFlags.get_value("seed", str(randi())))
		print("[Match] seed=%d (single player: add --seed=%d to the same flags to replay)" % [_state.rng.seed, _state.rng.seed])
		_target_score = maxi(1, int(DevFlags.get_value("target-score", str(Tuning.DEFAULT_TARGET_SCORE))))
		_started_with_several = Net.players.size() > 1
		_ready_peers[Net.HOST_ID] = true
		get_tree().create_timer(READY_TIMEOUT).timeout.connect(_host_start_first_round)
		_host_check_ready()
	else:
		_rpc_client_ready.rpc_id(Net.HOST_ID)


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		if _hud.is_leave_dialog_open():
			_hud.close_leave_dialog()
		else:
			_hud.open_leave_dialog()


func _physics_process(delta: float) -> void:
	var start_us := Time.get_ticks_usec()
	_tick(delta)
	if _profiling and _state.is_live():
		_frame_us.append(Time.get_ticks_usec() - start_us)


func _exit_tree() -> void:
	if _profiling and not _frame_us.is_empty():
		_frame_us.sort()
		var total := 0
		for value: int in _frame_us:
			total += value
		print("[Profile] physics frame avg %.1f us, p99 %d us, max %d us over %d frames" % [
				float(total) / _frame_us.size(), _frame_us[int(_frame_us.size() * 0.99)],
				_frame_us[-1], _frame_us.size()])


func _tick(delta: float) -> void:
	if not _state.flames.is_empty():
		for cell: Vector2i in _state.flames.keys():
			_state.flames[cell] -= delta
			if _state.flames[cell] <= 0.0:
				_state.flames.erase(cell)
	if _state.is_live():
		item_system.tick_timers(delta)
	pilot_controller.control_local(delta)
	if _state.is_live():
		_sim_time += delta
		_sync_round_clock()
		_advance_sudden_death()
		if Net.is_host():
			bot_driver.drive_bots(delta)
		pilot_controller.drift(delta)
		bomb_system.advance(delta)
		item_system.advance_darts(delta)
		item_system.advance_pineapples(delta)
		if Net.is_host():
			bomb_system.host_drift_items()
			_host_tick(delta)
			bot_driver.send_states(delta)
	_update_aim()


@rpc("any_peer", "call_remote", "reliable")
func _rpc_client_ready() -> void:
	var sender := multiplayer.get_remote_sender_id()
	if not Net.is_host() or not Net.players.has(sender):
		return
	_ready_peers[sender] = true
	_host_check_ready()


@rpc("authority", "call_local", "reliable")
func _rpc_start_round(round_number: int, map_kind: int, grid_data: PackedByteArray, scores: Dictionary,
		target_score: int, round_seconds: float) -> void:
	var grid := ArenaGrid.from_array(grid_data)
	if grid == null or map_kind < 0 or map_kind >= MapGen.NAMES.size():
		push_error("[Match] invalid arena data")
		return
	_state.round_number = round_number
	_map_kind = map_kind as MapGen.Kind
	_target_score = target_score
	_scores.assign(scores)
	_clear_round()
	_arena.build(grid, _map_kind)
	_state.has_water = _arena.has_water()
	_state.is_solid = Movement.solid_check(grid, _state.bombs)
	_state.sudden_death_at = maxf(round_seconds, 0.0)
	_closing.reset(_state.sudden_death_at)
	_hud.set_timer(_state.sudden_death_at)
	Audio.set_music_speed(1.0)
	Audio.play_music(MapGen.NAMES[_map_kind].to_lower())
	print("[Match] round %d grid hash=%s map=%s" % [_state.round_number, grid_data.hex_encode().md5_text().left(12),
			MapGen.NAMES[_map_kind]])

	var ids := Net.get_player_ids()
	var spawns := ArenaGrid.spawn_cells()
	for peer_id: int in ids:
		var color_index := Net.get_color_index(peer_id)
		var driven_here := peer_id == Net.my_id() or (Net.is_host() and Net.is_bot(peer_id))
		var player := PLAYER_SCENE.instantiate() as Player
		_state.player_layer.add_child(player)
		player.setup(peer_id, color_index, ArenaGrid.cell_to_world(spawns[color_index % spawns.size()]),
				driven_here)
		_state.players[peer_id] = player
		_state.stats[peer_id] = PlayerStats.new()
		if driven_here:
			_state.pilots[peer_id] = PilotController.Pilot.new()
		var brain: BotBrain = null
		if Net.is_host() and Net.is_bot(peer_id):
			brain = BotBrain.new(Net.get_bot_level(peer_id) as BotBrain.Level)
		elif peer_id == Net.my_id() and DevFlags.has("bot"):
			brain = BotBrain.new()
		if brain != null:
			if Net.is_host():
				brain.set_seed(_state.rng.randi())
			bot_driver.add_brain(peer_id, brain)
	_state.round_player_count = ids.size()

	_hud.set_players(ids, Net.my_id(), _target_score)
	_hud.set_scores(_scores)
	_hud.set_round(_state.round_number, MapGen.NAMES[_map_kind])
	_hud.set_local_stats(_state.my_stats())
	_hud.hide_overlays()
	_hud.set_controls_active(true)
	_state.phase = Phase.COUNTDOWN
	_show_count(3)
	_after(Tuning.COUNTDOWN_TIME * _pace / 3.0, _show_count.bind(2))
	_after(Tuning.COUNTDOWN_TIME * _pace * 2.0 / 3.0, _show_count.bind(1))
	if Net.is_host():
		_after(Tuning.COUNTDOWN_TIME * _pace, _host_go)


@rpc("authority", "call_local", "reliable")
func _rpc_go(round_number: int, host_time_ms: int) -> void:
	if round_number != _state.round_number:
		return
	_state.phase = Phase.PLAYING
	_host_go_ms = float(host_time_ms)
	_go_ms = float(Time.get_ticks_msec())
	_sim_time = 0.0
	_sync_round_clock()
	_hud.show_big_text("GO!", 140, 0.35)
	Audio.play("countdown_go", 0.0)
	if Net.is_host():
		_host_give_dev_item()
		_host_check_round_end()


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _rpc_position(round_number: int, player_position: Vector2, facing: int, time_ms: int) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if round_number != _state.round_number or not _state.players.has(sender) or sender == Net.my_id() \
			or not player_position.is_finite():
		return
	var player := _state.players[sender]
	if player.alive:
		player.push_snapshot(player_position.clamp(Vector2.ZERO, Arena.PIXEL_SIZE), facing, float(time_ms))


@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_bot_states(round_number: int, ids: PackedInt32Array, positions: PackedVector2Array,
		facings: PackedInt32Array, time_ms: int) -> void:
	if round_number != _state.round_number or ids.size() != positions.size() or ids.size() != facings.size():
		return
	for index: int in ids.size():
		var player: Player = _state.players.get(ids[index])
		if player != null and player.alive and Net.is_bot(ids[index]):
			player.push_snapshot(positions[index], facings[index], float(time_ms))


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_bomb(round_number: int, cell: Vector2i) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if Net.is_host() and round_number == _state.round_number and _sender_is_player(sender):
		bomb_system.host_try_place(sender, cell)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_push(round_number: int, cell: Vector2i, direction: Vector2i) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if Net.is_host() and round_number == _state.round_number and _sender_is_player(sender):
		bomb_system.host_try_push(sender, cell, direction)


@rpc("authority", "call_local", "reliable")
func _rpc_power_up_drift(from: Vector2i, to: Vector2i) -> void:
	var item: PowerUpItem = _state.power_ups.get(from)
	if item == null or _state.power_ups.has(to):
		return
	_state.power_ups.erase(from)
	_state.power_ups[to] = item
	item.drift_to(to)


@rpc("authority", "call_local", "reliable")
func _rpc_tree_regrown(cell: Vector2i) -> void:
	_arena.set_tree(cell, true)
	Audio.play("tree_ripe", 0.03, _state.pan_at(ArenaGrid.cell_to_world(cell)))


@rpc("authority", "call_local", "reliable")
func _rpc_power_up_taken(cell: Vector2i, peer_id: int, bomb_capacity: int, flame_range: int,
		speed_bonuses: int, glove: bool, skate: bool, item: int, item_uses: int) -> void:
	if _state.power_ups.has(cell):
		var kind := _state.power_ups[cell].kind
		var pan := _state.pan_at(ArenaGrid.cell_to_world(cell))
		if PowerUp.is_item(kind):
			Audio.play("item_pickup", 0.03, pan)
		else:
			Audio.play("powerup_pickup", 0.02, pan, PICKUP_PITCH.get(kind, 1.0))
		_state.power_ups[cell].take()
		_state.power_ups.erase(cell)
	if _state.stats.has(peer_id):
		var stats := _state.stats[peer_id]
		stats.bomb_capacity = bomb_capacity
		stats.flame_range = flame_range
		stats.speed_bonuses = speed_bonuses
		stats.glove = glove
		stats.skate = skate
	item_system.set_held(peer_id, item, item_uses)
	if _state.players.has(peer_id):
		_state.players[peer_id].set_skate(skate)


@rpc("authority", "call_local", "reliable")
func _rpc_player_died(peer_id: int) -> void:
	if not _state.players.has(peer_id):
		return
	if _state.players[peer_id].alive:
		Audio.play("player_death", 0.05, _state.pan_at(_state.players[peer_id].position))
		if peer_id == Net.my_id():
			Settings.vibrate(Settings.VIBRATION_DEATH_MS)
	_state.players[peer_id].die()
	_state.stats_of(peer_id).confused_left = 0.0
	_state.item_actions.erase(peer_id)
	_hud.set_alive(peer_id, false)
	if peer_id == Net.my_id():
		_hud.set_controls_active(false)
	print("[Match] player %d died at %.0f s" % [peer_id, _state.round_time])
	if Net.is_host():
		_host_check_round_end()


@rpc("authority", "call_local", "reliable")
func _rpc_round_over(round_number: int, winners: PackedInt32Array, scores: Dictionary,
		match_over: bool) -> void:
	if round_number != _state.round_number:
		return
	_state.phase = Phase.ROUND_OVER
	_hud.set_controls_active(false)
	item_system.stop()
	for bomb: Bomb in _state.bombs.values():
		bomb.set_process(false)
	_closing.stop(_state.closed)
	_scores.assign(scores)
	_hud.set_scores(_scores)
	var names := PackedStringArray()
	for peer_id: int in winners:
		names.append(Net.get_player_name(peer_id))
	var text := "Draw!"
	if names.size() == 1:
		text = "%s wins the %s!" % [names[0], "match" if match_over else "round"]
	elif names.size() > 1:
		text = "%s score!" % " & ".join(names)
	_hud.show_big_text(text, 52, 0.0, true)
	Audio.play("round_draw" if names.is_empty() else "match_win" if match_over else "round_win", 0.0)
	Audio.duck_music(STING_DUCK_TIME)
	if Net.my_id() in winners:
		Settings.vibrate(Settings.VIBRATION_WIN_MS)
	var winner_id := winners[0] if winners.size() == 1 else 0
	print("[Match] round %d over winner=%d winners=%s scores=%s after %.0f s" % [_state.round_number, winner_id,
			winners, _scores, _state.round_time])
	if not match_over:
		_after(Tuning.BANNER_TIME * _pace, _show_scoreboard)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_item(round_number: int, cell: Vector2i, direction: Vector2i) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if Net.is_host() and round_number == _state.round_number and _sender_is_player(sender):
		item_system.host_try_use(sender, cell, direction)


@rpc("authority", "call_local", "reliable")
func _rpc_bomb_placed(bomb_id: int, cell: Vector2i, owner_id: int, flame_range: int) -> void:
	bomb_system.place(bomb_id, cell, owner_id, flame_range)


@rpc("authority", "call_local", "reliable")
func _rpc_bomb_pushed(bomb_id: int, from: Vector2i, direction: Vector2i, end: Vector2i) -> void:
	bomb_system.apply_push(bomb_id, from, direction, end)


@rpc("authority", "call_local", "reliable")
func _rpc_bomb_drift(bomb_id: int, from: Vector2i, to: Vector2i) -> void:
	bomb_system.apply_drift(bomb_id, from, to)


@rpc("authority", "call_remote", "reliable")
func _rpc_bomb_stopped(bomb_id: int, cell: Vector2i) -> void:
	bomb_system.apply_stop(bomb_id, cell)


@rpc("authority", "call_local", "reliable")
func _rpc_explosion(flames: PackedInt32Array, bombs: PackedInt32Array, bricks: PackedInt32Array,
		trees: PackedInt32Array, lost_power_ups: PackedInt32Array, new_power_ups: PackedInt32Array) -> void:
	bomb_system.apply_explosion(flames, bombs, bricks, trees, lost_power_ups, new_power_ups)


@rpc("authority", "call_local", "reliable")
func _rpc_item_used(peer_id: int, kind: int, direction: Vector2i, item: int, uses: int) -> void:
	item_system.apply_used(peer_id, kind, direction, item, uses)


@rpc("authority", "call_remote", "reliable")
func _rpc_mine_buried(mine_id: int, cell: Vector2i) -> void:
	item_system.apply_mine_buried(mine_id, cell)


@rpc("authority", "call_local", "reliable")
func _rpc_dart_shot(dart_id: int, owner_id: int, from: Vector2, direction: Vector2i, start_time: float) -> void:
	item_system.apply_dart_shot(dart_id, owner_id, from, direction, start_time)


@rpc("authority", "call_local", "reliable")
func _rpc_dart_ended(dart_id: int, end: Vector2, victim_id: int) -> void:
	item_system.apply_dart_ended(dart_id, end, victim_id)


@rpc("authority", "call_local", "reliable")
func _rpc_pineapple_thrown(pineapple_id: int, owner_id: int, from: Vector2i, landing: Vector2i,
		flame_range: int, start_time: float) -> void:
	item_system.apply_pineapple_thrown(pineapple_id, owner_id, from, landing, flame_range, start_time)


@rpc("authority", "call_local", "reliable")
func _rpc_hammer_smash(peer_id: int, cell: Vector2i, smash: int, drop: int) -> void:
	item_system.apply_hammer_smash(peer_id, cell, smash, drop)


func _host_check_ready() -> void:
	for peer_id: int in Net.players:
		if not _ready_peers.has(peer_id) and not Net.is_bot(peer_id):
			return
	_host_start_first_round()


func _host_start_first_round() -> void:
	if _state.phase == Phase.WAITING and _state.round_number == 0 and is_inside_tree():
		_host_start_round()


func _host_start_round() -> void:
	var kind := MapGen.pick_kind(_state.rng, _map_kind if _state.round_number > 0 else -1)
	var forced := MapGen.NAMES.find(DevFlags.get_value("map").capitalize())
	if forced >= 0:
		kind = forced as MapGen.Kind
	var grid := MapGen.generate(kind, _state.rng)
	_rpc_start_round.rpc(_state.round_number + 1, kind, grid.to_array(), _scores.duplicate(), _target_score,
			_host_round_seconds())


func _host_round_seconds() -> float:
	var forced := float(DevFlags.get_value("sudden-death", "0"))
	if forced > 0.0:
		return forced
	return Tuning.FAST_ROUND_TIME if DevFlags.has("fast-rounds") else Tuning.ROUND_TIME


func _host_go() -> void:
	_rpc_go.rpc(_state.round_number, Time.get_ticks_msec())


# Wall clock, aligned to the host's: lost frames (a stall, the app paused) do not shift the closing.
func _sync_round_clock() -> void:
	if _sim_clock:
		_state.round_time = _sim_time
		return
	var host: Player = _state.players.get(Net.HOST_ID)
	if not Net.is_host() and host != null and host.clock_offset() != INF:
		_go_ms = minf(_go_ms, _host_go_ms + host.clock_offset())
	_state.round_time = maxf((Time.get_ticks_msec() - _go_ms) / 1000.0 * Engine.time_scale, 0.0)


func _advance_sudden_death() -> void:
	_hud.set_timer(_state.sudden_death_at - _state.round_time)
	_tick_timer(_state.sudden_death_at - _state.round_time)
	if not _hurried and _state.round_time >= _state.sudden_death_at:
		_hurried = true
		if _state.phase == Phase.PLAYING:
			_hud.show_hurry_up()
			Audio.play("hurry_up", 0.0)
			Audio.set_music_speed(HURRY_MUSIC_SPEED)
		print("[Match] hurry up at %.0f s" % _state.round_time)
	while _state.closed < _state.closing_order.size() \
			and _state.round_time >= SuddenDeath.land_time(_state.closed, _state.sudden_death_at):
		_close_cell(_state.closing_order[_state.closed])
		_state.closed += 1
		if _state.closed == _state.closing_order.size():
			print("[Match] arena closed")
	_closing.advance(_state.round_time)


func _close_cell(cell: Vector2i) -> void:
	var victims: Array[int] = []
	if Net.is_host():
		for peer_id: int in _state.players:
			var player := _state.players[peer_id]
			if player.alive and SuddenDeath.hit(player.latest_position, cell) == SuddenDeath.Hit.KILL:
				victims.append(peer_id)
	_arena.close_cell(cell)
	_state.tree_timers.erase(cell)
	Audio.play("block_land", 0.08, _state.pan_at(ArenaGrid.cell_to_world(cell)))
	pilot_controller.push_out(cell, victims)
	if Net.is_host():
		_host_clear_closed_cell(cell, victims)


func _host_clear_closed_cell(cell: Vector2i, victims: Array[int]) -> void:
	var mine_ids := PackedInt32Array()
	if _state.mines.has(cell):
		mine_ids.append(_state.mines[cell].id)
		_state.mines.erase(cell)
	var lost: Array[Vector2i] = []
	if _state.power_ups.has(cell):
		lost.append(cell)
	if not mine_ids.is_empty() or not lost.is_empty():
		_rpc_explosion.rpc(PackedInt32Array(), mine_ids, PackedInt32Array(), PackedInt32Array(),
				MatchState.pack_cells(lost), PackedInt32Array())
	var bomb: Bomb = _state.bombs.get(cell)
	if bomb != null:
		bomb.stop_slide()
		bomb.drifting = false
		bomb_system.host_explode([cell] as Array[Vector2i])
	for victim: int in victims:
		_rpc_player_died.rpc(victim)


func _host_tick(delta: float) -> void:
	bomb_system.host_tick(delta)
	item_system.host_tick_actions(delta)

	if not _state.tree_timers.is_empty():
		for cell: Vector2i in _state.tree_timers.keys():
			_state.tree_timers[cell] -= delta
			if _state.tree_timers[cell] <= 0.0:
				_state.tree_timers.erase(cell)
				_rpc_tree_regrown.rpc(cell)

	for peer_id: int in _state.players:
		var player := _state.players[peer_id]
		if not player.alive:
			continue
		var cell := ArenaGrid.world_to_cell(player.latest_position)
		if _state.flames.has(cell):
			_rpc_player_died.rpc(peer_id)
		elif _state.power_ups.has(cell):
			_state.stats[peer_id].apply(_state.power_ups[cell].kind)
			_host_send_stats(peer_id, cell)

	if _state.phase == Phase.ENDING:
		_end_timer -= delta
		if _end_timer <= 0.0:
			_host_finish_round()


func _host_send_stats(peer_id: int, cell: Vector2i) -> void:
	var stats := _state.stats[peer_id]
	_rpc_power_up_taken.rpc(cell, peer_id, stats.bomb_capacity, stats.flame_range,
			stats.speed_bonuses, stats.glove, stats.skate, stats.item, stats.item_uses)


func _host_give_dev_item() -> void:
	if DevFlags.has("give-skate"):
		for peer_id: int in _state.stats:
			_state.stats[peer_id].apply(PowerUp.Kind.SKATE)
			_host_send_stats(peer_id, Vector2i(-1, -1))
	var name_index := ["blowgun", "mine", "hammer", "pineapple"].find(DevFlags.get_value("give-item"))
	if name_index < 0:
		return
	var kind: PowerUp.Kind = [PowerUp.Kind.BLOWGUN, PowerUp.Kind.MINE, PowerUp.Kind.HAMMER,
			PowerUp.Kind.PINEAPPLE][name_index]
	for peer_id: int in _state.stats:
		_state.stats[peer_id].apply(kind)
		_host_send_stats(peer_id, Vector2i(-1, -1))


func _host_check_round_end() -> void:
	if _state.phase != Phase.PLAYING:
		return
	var humans: Array[int] = []
	for peer_id: int in _state.players:
		if not Net.is_bot(peer_id):
			humans.append(peer_id)
	if Scoring.round_over(_state.alive_ids(), humans, _state.round_player_count):
		_state.phase = Phase.ENDING
		_end_timer = Tuning.END_DELAY * _pace


func _host_finish_round() -> void:
	var winners := Scoring.round_winners(_state.alive_ids(), _state.round_player_count)
	for peer_id: int in winners:
		_scores[peer_id] = _scores.get(peer_id, 0) + 1
	var winner := Scoring.match_winner(_scores, _target_score)
	var match_over := winner != 0
	if not match_over and _started_with_several and Net.players.size() < 2:
		match_over = true
		winner = Net.get_player_ids()[0] if Net.players.size() == 1 else 0
	# Tests only: --max-rounds=N ends the match after round N; the leader wins, a tie is a draw.
	var max_rounds := int(DevFlags.get_value("max-rounds", "0"))
	if not match_over and max_rounds > 0 and _state.round_number >= max_rounds:
		match_over = true
		winner = Scoring.match_winner(_scores, 1)
	if match_over:
		winners.clear()
		if winner != 0:
			winners.append(winner)
	_rpc_round_over.rpc(_state.round_number, PackedInt32Array(winners), _scores.duplicate(), match_over)
	if match_over:
		_after((Tuning.BANNER_TIME + 1.0) * _pace, _host_end_match.bind(winner))
	else:
		_after((Tuning.BANNER_TIME + Tuning.SCOREBOARD_TIME) * _pace, _host_start_round)


func _host_end_match(winner_id: int) -> void:
	print("[Match] match over winner=%d" % winner_id)
	Net.end_match(_scores, winner_id)


func _update_aim() -> void:
	var me := _state.local_player()
	if me == null or not me.alive or not _state.is_live() \
			or _state.my_stats().item != PowerUp.Kind.PINEAPPLE:
		_aim.hide()
		return
	var cell := ArenaGrid.world_to_cell(me.position)
	_aim.aim(me.position, Items.pineapple_landing(_arena.grid, cell, Player.direction_of(me.facing)))


func _show_count(value: int) -> void:
	if _state.phase == Phase.COUNTDOWN:
		_hud.show_big_text(str(value), 140)
		Audio.play("countdown_beep", 0.0)


func _show_scoreboard() -> void:
	_hud.show_scoreboard(Net.get_player_ids(), _scores)


func _tick_timer(seconds_left: float) -> void:
	var whole := ceili(seconds_left)
	if _state.phase == Phase.PLAYING and whole > 0 and whole <= Tuning.TIMER_ALERT and whole != _last_tick:
		Audio.play("timer_tick", 0.0, 0.0, 1.08 if whole <= 3 else 1.0)
	_last_tick = whole


func _layout() -> void:
	if size.x <= 0.0 or size.y <= 0.0:
		return
	var safe := ScreenSafe.safe_rect(self, size)
	var shown_size := VIEW_RECT.size
	var side_scale := minf((safe.size.x - 2.0 * (SIDE_GUTTER + 2.0 * MARGIN)) / shown_size.x,
			safe.size.y / shown_size.y)
	var top_scale := minf(safe.size.x / shown_size.x,
			(safe.size.y - 2.0 * (TOP_GUTTER + 2.0 * MARGIN)) / shown_size.y)
	var side_mode := side_scale >= top_scale
	var zoom := maxf(maxf(side_scale, top_scale), 0.05)
	var shown := (shown_size * zoom).round()
	var origin := (safe.position + (safe.size - shown) / 2.0).round()
	_view.position = origin
	_view.size = shown
	_world.scale = Vector2.ONE * zoom
	_world.position = -VIEW_RECT.position * zoom
	_hud.place(Rect2(origin, shown), side_mode, safe, MARGIN)


func _on_player_left(peer_id: int) -> void:
	print("[Match] player %d left" % peer_id)
	if _state.players.has(peer_id):
		_state.players[peer_id].queue_free()
		_state.players.erase(peer_id)
	_state.stats.erase(peer_id)
	_scores.erase(peer_id)
	_state.item_actions.erase(peer_id)
	_hud.remove_player(peer_id)
	if not Net.is_host():
		return
	_ready_peers.erase(peer_id)
	if _state.phase == Phase.WAITING:
		_host_check_ready()
	else:
		_host_check_round_end()


func _clear_round() -> void:
	for layer: Node2D in [_state.power_up_layer, _state.mine_layer, _state.bomb_layer, _state.flame_layer,
			_state.player_layer, _state.dart_layer, _state.pineapple_layer]:
		for child: Node in layer.get_children():
			child.queue_free()
	_state.clear_round()
	bot_driver.clear()
	pilot_controller.clear()
	_hurried = false
	_last_tick = 0


func _after(seconds: float, callback: Callable) -> void:
	get_tree().create_timer(seconds).timeout.connect(_run_if_same_round.bind(_state.round_number, callback))


func _run_if_same_round(round_number: int, callback: Callable) -> void:
	if round_number == _state.round_number:
		callback.call()


func _sender_is_player(sender: int) -> bool:
	return _state.players.has(sender)
