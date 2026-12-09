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
## Host: a round break waits for phones joining the match until then (see READY_TIMEOUT).
var _ready_deadline := 0
## Anyone may hold the round break (scoreboard) with Hold; anyone ends it with Next round.
var _hold := false
var _holder := 0
var _match_over := false
## Host: Time.get_ticks_msec() when the round break ends on its own.
var _break_ends_ms := 0
## Time.get_ticks_msec() when the match froze (single player pause, or the host away); 0 = running.
var _frozen_since := 0
var _end_timer := 0.0
## Host: a death asked for a round end check; it runs once all deaths of the frame are applied.
var _round_check_pending := false
var _started_with_several := false
var _hurried := false
## Showdown: no human alive, the bots fight it out in sudden death at Tuning.SHOWDOWN_SPEED.
var _showdown := false
var _showdown_at := 0.0
## Wall clock (ms) when the showdown started, aligned to the host's; `_showdown_real` counts the
## same real seconds in physics steps for --sim-clock.
var _showdown_ms := 0.0
var _showdown_real := 0.0
## Host only: seconds left before the showdown starts (-1 = not waiting), so players see the last death.
var _showdown_wait := -1.0
var _base_time_scale := Engine.time_scale
var _last_tick := 0
var _profiling := DevFlags.has("profile")
var _frame_us := PackedInt64Array()
var _cannons := CannonView.new()
var _zoo := ZooView.new()

@onready var _view: Control = %View
@onready var _world: Node2D = %World
@onready var _arena: Arena = %Arena
@onready var _aim: PineappleAim = %Aim
@onready var _closing: ClosingWalls = %ClosingWalls
@onready var _hud: Hud = %Hud
@onready var _frames: Array[ArenaFrame] = [%FrameBack, %FrameFront]


func _init() -> void:
	bot_driver = BotDriver.new(self, _state)
	pilot_controller = PilotController.new(self, _state)
	bomb_system = BombSystem.new(self, _state)
	item_system = ItemSystem.new(self, _state)


func _ready() -> void:
	# Pausing stops the world; the HUD (pause dialog, notices) and this node's input keep running.
	process_mode = Node.PROCESS_MODE_ALWAYS
	_view.process_mode = Node.PROCESS_MODE_PAUSABLE
	resized.connect(_layout)
	_hud.safe_area_changed.connect(_layout)
	_layout.call_deferred()
	_hud.leave_confirmed.connect(Net.leave)
	Net.player_left.connect(_on_player_left)
	Net.player_away_changed.connect(_on_player_away_changed)
	Net.player_rekeyed.connect(_on_player_rekeyed)
	Net.host_away_changed.connect(_on_host_away_changed)
	Net.app_paused.connect(_on_app_paused)
	Net.app_resumed.connect(_on_app_resumed)
	_hud.leave_dialog_toggled.connect(_on_leave_dialog_toggled)
	_hud.hold_pressed.connect(_on_hold_pressed)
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
	_cannons.name = "Cannons"
	_cannons.setup(_arena, _state.bombs)
	_world.add_child(_cannons)
	_world.move_child(_cannons, _arena.get_index() + 1)
	_zoo.name = "Zoo"
	_zoo.setup(_arena, _state.bombs)
	_world.add_child(_zoo)
	_world.move_child(_zoo, _cannons.get_index() + 1)
	_world.add_child(_arena.rock_cover)
	_world.move_child(_arena.rock_cover, _state.flame_layer.get_index() + 1)
	if DevFlags.has("fast-rounds"):
		_pace = Tuning.FAST_ROUNDS_PACE
	print("[Match] ready with %d players" % Net.players.size())
	if Net.is_host():
		# One seed drives the maps, drops and host bots: --seed=N replays a single player match exactly.
		_state.rng.seed = int(DevFlags.get_value("seed", str(randi())))
		print("[Match] seed=%d (single player: add --seed=%d to the same flags to replay)" % [_state.rng.seed, _state.rng.seed])
		_target_score = maxi(1, int(DevFlags.get_value("target-score", str(Net.target_score))))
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
	if get_tree().paused:
		return
	var start_us := Time.get_ticks_usec()
	_tick(delta)
	if _profiling and _state.is_live():
		_frame_us.append(Time.get_ticks_usec() - start_us)


func _exit_tree() -> void:
	get_tree().paused = false
	_end_showdown()
	Net.admit_now = false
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
		if _showdown:
			_showdown_real += delta / Engine.time_scale
		_sync_round_clock()
		_advance_sudden_death()
		if _state.has_cannons:
			_advance_cannons()
		if _state.has_keeper:
			_advance_keeper()
		if Net.is_host():
			bot_driver.drive_bots(delta)
		pilot_controller.drift(delta)
		pilot_controller.slide(delta)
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
	# A phone back during the round break sees the break (scores, Hold), not an empty screen.
	if _state.phase == Phase.ROUND_OVER and _state.round_number > 0 and not _match_over:
		var left_ms := maxi(_break_ends_ms - Time.get_ticks_msec(), 0)
		_rpc_round_break.rpc_id(sender, _state.round_number, _scores.duplicate(), _target_score, _hold, _holder,
				left_ms / 1000.0 * Engine.time_scale)


## Host -> a phone that joined the match during the round break.
@rpc("authority", "call_remote", "reliable")
func _rpc_round_break(round_number: int, scores: Dictionary, target_score: int, holding: bool, holder: int,
		seconds_left: float) -> void:
	if _state.phase != Phase.WAITING:
		return
	_state.round_number = round_number
	_state.phase = Phase.ROUND_OVER
	_target_score = target_score
	_scores.assign(scores)
	_hold = holding
	_holder = holder
	var ids := Net.get_player_ids()
	_hud.set_players(ids, Net.my_id(), _target_score)
	_hud.set_scores(_scores)
	_hud.set_round(round_number + 1, "Soon")
	_hud.show_scoreboard(ids, _scores, not Net.solo, _hold, Net.get_player_name(_holder),
			Tuning.SCOREBOARD_TIME * _pace, clampf(seconds_left, 0.0, Tuning.SCOREBOARD_TIME * _pace))
	print("[Match] joined at the round break after round %d (held=%s)" % [round_number, holding])


@rpc("authority", "call_local", "reliable")
func _rpc_start_round(round_number: int, map_kind: int, grid_data: PackedByteArray, scores: Dictionary,
		target_score: int, round_seconds: float, closing: PackedInt32Array, corners: PackedByteArray) -> void:
	var grid := ArenaGrid.from_array(grid_data)
	if grid == null or map_kind < 0 or map_kind >= MapGen.NAMES.size():
		push_error("[Match] invalid arena data")
		return
	# Sudden death layout: final area (x, y), start corner, clockwise (1) or not (0).
	var final_area := Rect2i(closing[0], closing[1], Tuning.FINAL_AREA, Tuning.FINAL_AREA) \
			if closing.size() == 4 else Rect2i()
	if not SuddenDeath.is_valid_area(final_area) or closing[2] < 0 or closing[2] >= SuddenDeath.Corner.size() \
			or closing[3] < 0 or closing[3] > 1:
		push_error("[Match] invalid sudden death layout")
		return
	# Start corners: one per color slot, drawn by the host each round.
	if not Seats.valid_corners(corners, Net.MAX_PLAYERS):
		push_error("[Match] invalid start corners")
		return
	_state.round_number = round_number
	# Back from a pause the host has not seen yet: its autopilot plays this round until the handover.
	_state.awaiting_handover = not Net.is_host() and Net.is_away(Net.my_id())
	_hold = false
	_holder = 0
	_match_over = false
	_ready_deadline = 0
	if Net.is_host():
		Net.admit_now = false
	else:
		Net.mark_rejoin_point()
	_map_kind = map_kind as MapGen.Kind
	_target_score = target_score
	_scores.assign(scores)
	_clear_round()
	_arena.build(grid, _map_kind)
	for frame: ArenaFrame in _frames:
		frame.set_map(_map_kind)
	_state.has_water = _arena.has_water()
	_state.has_ice = grid.has_ice()
	_state.has_cannons = _map_kind == MapGen.Kind.PIRATE
	_cannons.reset(_state.has_cannons)
	_state.has_keeper = _map_kind == MapGen.Kind.ZOO
	_zoo.reset(_state.has_keeper)
	_state.is_solid = Movement.solid_check(grid, _state.bombs)
	_state.sudden_death_at = maxf(round_seconds, 0.0)
	# Changed in place: the closing walls hold the same array.
	_state.closing_order.assign(SuddenDeath.closing_order(final_area, closing[2], closing[3] == 1))
	_closing.reset(_state.sudden_death_at)
	_hud.set_timer(_state.sudden_death_at)
	Audio.set_music_speed(1.0)
	Audio.play_music(MapGen.NAMES[_map_kind].to_lower())
	print("[Match] round %d grid hash=%s map=%s final area=%s" % [_state.round_number,
			grid_data.hex_encode().md5_text().left(12), MapGen.NAMES[_map_kind], final_area.position])

	var ids := Net.get_player_ids()
	var spawns := ArenaGrid.spawn_cells()
	var leader := Scoring.leader(_scores, ids)
	if Net.is_host():
		_state.record.start_round(ids)
	for peer_id: int in ids:
		var color_index := Net.get_color_index(peer_id)
		# The host drives its bots and the seats of away players (autopilot).
		var host_driven := Net.is_bot(peer_id) or Net.is_away(peer_id)
		var driven_here := peer_id == Net.my_id() or (Net.is_host() and host_driven)
		var player := PLAYER_SCENE.instantiate() as Player
		_state.player_layer.add_child(player)
		var spawn := ArenaGrid.cell_to_world(spawns[Seats.corner_of(corners, color_index)])
		player.setup(peer_id, color_index, Net.get_look_level(peer_id), spawn, driven_here)
		if peer_id == Net.my_id():
			player.show_you_marker(Net.get_color(peer_id))
		_state.players[peer_id] = player
		_state.stats[peer_id] = PlayerStats.new()
		player.set_crown(peer_id == leader)
		if driven_here:
			_state.pilots[peer_id] = PilotController.Pilot.new()
		var brain: BotBrain = null
		if Net.is_host() and Net.is_bot(peer_id):
			brain = BotBrain.new(Net.get_bot_level(peer_id) as BotBrain.Level)
		elif Net.is_host() and Net.is_away(peer_id):
			brain = BotBrain.new(Tuning.AUTOPILOT_LEVEL as BotBrain.Level)
			print("[Match] autopilot on for %d" % peer_id)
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
	_show_match_point(ids)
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
	_hud.show_round_tag("")
	_hud.show_big_text("GO!", 140, 0.35)
	Audio.play("countdown_go", 0.0)
	if _state.players.has(Net.my_id()):
		_state.players[Net.my_id()].fade_you_marker()
	if Net.is_host():
		_host_give_dev_item()
		_host_check_round_end()
	# Tests: --fake-pause=AT:SECONDS pauses the app AT seconds (game time) after round 1's Go.
	var fake_pause := DevFlags.get_value("fake-pause")
	if _state.round_number == 1 and not fake_pause.is_empty():
		get_tree().create_timer(float(fake_pause.get_slice(":", 0))).timeout.connect(
				Net.fake_pause.bind(float(fake_pause.get_slice(":", 1))))


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _rpc_position(round_number: int, player_position: Vector2, facing: int, time_ms: int) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if round_number != _state.round_number or not _state.players.has(sender) or sender == Net.my_id() \
			or Net.is_away(sender) or not player_position.is_finite():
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
		var host_driven := Net.is_bot(ids[index]) or Net.is_away(ids[index])
		if player != null and player.alive and host_driven and ids[index] != Net.my_id():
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
	item.drift_to(to, Ice.SPEED_PIXELS if _state.arena.grid.is_ice(from) else Conveyor.SPEED_PIXELS)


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


## killer_id: 0 when nobody (a wall, a cannon), the victim for an own goal; cause: a MatchRecord.Cause.
@rpc("authority", "call_local", "reliable")
func _rpc_player_died(peer_id: int, killer_id: int, cause: int) -> void:
	if not _state.players.has(peer_id):
		return
	if _state.players[peer_id].alive:
		Audio.play("player_death", 0.05, _state.pan_at(_state.players[peer_id].position))
		if peer_id == Net.my_id():
			Settings.vibrate(Settings.VIBRATION_DEATH_MS)
		var known_cause := clampi(cause, 0, MatchRecord.Cause.size() - 1) as MatchRecord.Cause
		var zoo := _state.has_keeper
		_hud.add_kill(killer_id, peer_id, known_cause, "bad monkey!" if zoo else "oops!")
		if Net.is_host():
			_state.record.add_death(peer_id, killer_id, known_cause, _state.round_time, _state.sudden_death_at)
	_state.players[peer_id].die()
	_state.stats_of(peer_id).confused_left = 0.0
	_state.stats_of(peer_id).sleep_left = 0.0
	_state.item_actions.erase(peer_id)
	_hud.set_alive(peer_id, false)
	if peer_id == Net.my_id():
		_hud.set_controls_active(false)
	print("[Match] player %d died at %.0f s killer=%d cause=%d" % [peer_id, _state.round_time, killer_id, cause])
	# Players hit by the same blast die one by one: judge the round (or a showdown) after all of them.
	if Net.is_host() and not _round_check_pending:
		_round_check_pending = true
		_host_check_round_end_after_deaths.call_deferred()


func _host_check_round_end_after_deaths() -> void:
	_round_check_pending = false
	_host_check_round_end()


@rpc("authority", "call_local", "reliable")
func _rpc_round_over(round_number: int, winners: PackedInt32Array, scores: Dictionary,
		match_over: bool) -> void:
	if round_number != _state.round_number:
		return
	_end_showdown()
	_state.phase = Phase.ROUND_OVER
	_match_over = match_over
	_hud.set_controls_active(false)
	item_system.stop()
	for bomb: Bomb in _state.bombs.values():
		bomb.set_process(false)
	_closing.stop(_state.closed)
	_cannons.stop()
	_zoo.stop()
	_scores.assign(scores)
	_hud.set_scores(_scores)
	var names := PackedStringArray()
	for peer_id: int in winners:
		names.append(Net.get_player_name(peer_id))
	var text := "Draw!"
	if names.size() == 1 and _state.has_keeper and not match_over:
		text = "%s is the star of the zoo!" % names[0]
	elif names.size() == 1:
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
func _rpc_dart_ended(dart_id: int, end: Vector2, victim_id: int, from_keeper: bool) -> void:
	item_system.apply_dart_ended(dart_id, end, victim_id, from_keeper)


@rpc("authority", "call_local", "reliable")
func _rpc_pineapple_thrown(pineapple_id: int, owner_id: int, from: Vector2i, landing: Vector2i,
		flame_range: int, start_time: float) -> void:
	item_system.apply_pineapple_thrown(pineapple_id, owner_id, from, landing, flame_range, start_time)


@rpc("authority", "call_local", "reliable")
func _rpc_hammer_smash(peer_id: int, cell: Vector2i, smash: int, drop: int) -> void:
	item_system.apply_hammer_smash(peer_id, cell, smash, drop)


func _host_check_ready() -> void:
	for peer_id: int in Seats.active_humans(Net.players, Net.get_player_ids()):
		if not _ready_peers.has(peer_id):
			return
	_host_start_first_round()


func _host_start_first_round() -> void:
	if _state.phase == Phase.WAITING and _state.round_number == 0 and is_inside_tree() and not _match_over:
		# Everyone else left before round 1: the match ends rather than a round for one.
		if _host_too_few_players():
			_match_over = true
			_host_end_match(_host_last_player())
			return
		_host_start_round()


func _host_start_round() -> void:
	var kind := MapGen.pick_kind(_state.rng, _map_kind if _state.round_number > 0 else -1, Net.map_kinds)
	var forced := MapGen.NAMES.find(DevFlags.get_value("map").capitalize())
	if forced >= 0:
		kind = forced as MapGen.Kind
	var grid := MapGen.generate(kind, _state.rng)
	var final_area := SuddenDeath.pick_final_area(grid, _state.rng)
	var closing := PackedInt32Array([final_area.position.x, final_area.position.y,
			_state.rng.randi_range(0, SuddenDeath.Corner.size() - 1), _state.rng.randi_range(0, 1)])
	var colors: Array[int] = []
	for peer_id: int in Net.get_player_ids():
		colors.append(Net.get_color_index(peer_id))
	var corners := Seats.spawn_corners(colors, Net.MAX_PLAYERS, _state.rng)
	_rpc_start_round.rpc(_state.round_number + 1, kind, grid.to_array(), _scores.duplicate(), _target_score,
			_host_round_seconds(), closing, corners)


func _host_round_seconds() -> float:
	var forced := float(DevFlags.get_value("sudden-death", "0"))
	if forced > 0.0:
		return forced
	return Tuning.FAST_ROUND_TIME if DevFlags.has("fast-rounds") else Tuning.ROUND_TIME


func _host_go() -> void:
	_rpc_go.rpc(_state.round_number, Time.get_ticks_msec())


# Wall clock, aligned to the host's: lost frames (a stall, the app paused) do not shift the closing.
func _sync_round_clock() -> void:
	if _showdown:
		# The game speeds up step by step: the clock follows the same curve on every phone.
		var elapsed := _showdown_elapsed()
		Engine.time_scale = _base_time_scale * SuddenDeath.showdown_speed(elapsed)
		if not _sim_clock:
			_state.round_time = _showdown_at + _base_time_scale * SuddenDeath.showdown_time(elapsed)
			return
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


# Pirate map: every phone runs the warning and recoil from the round clock; the host fires.
func _advance_cannons() -> void:
	var fired := Cannons.fired_by(_state.round_time)
	while _state.cannon_shots < fired:
		if Net.is_host() and _state.phase == Phase.PLAYING:
			bomb_system.host_fire_cannon(Cannons.cell(_state.cannon_shots))
		_state.cannon_shots += 1
	# Once the round is decided (ENDING) nothing fires: no boom or recoil without a flame.
	if _state.phase == Phase.PLAYING:
		_cannons.advance(_state.round_time)


# Zoo map: the host announces each keeper visit a warning ahead, then lands its bananas or fires
# its darts on the round clock; every phone shows the keeper from the same clock.
func _advance_keeper() -> void:
	if Net.is_host() and _state.phase == Phase.PLAYING:
		var planned := Keeper.planned_by(_state.round_time)
		while _state.keeper_planned < planned:
			var visit := _state.keeper_planned
			_state.keeper_planned += 1
			# The clock jumped past this whole warning (a stall, the app paused): skip the visit.
			if _state.round_time - Keeper.plan_time(visit) <= Tuning.KEEPER_WARNING:
				_host_plan_keeper_visit(visit)
		_host_keeper_act()
	if _state.phase == Phase.PLAYING:  # no throw or dart the host will not make
		_zoo.advance(_state.round_time)


func _host_plan_keeper_visit(visit: int) -> void:
	var mood := Keeper.pick_mood(_state.rng)
	var post := Keeper.pick_post(_arena.grid, _state.rng)
	var cells: Array[Vector2i] = []
	if mood == Keeper.Mood.FEED:
		cells = Keeper.pick_feed_cells(_arena.grid, _state.bombs, _state.power_ups, _state.rng)
	_rpc_keeper_visit.rpc(_state.round_number, visit, mood, post, MatchState.pack_cells(cells))


func _host_keeper_act() -> void:
	var visit := _state.keeper_visit
	if visit < 0:
		return
	if _state.keeper_mood == Keeper.Mood.MAD:
		while _state.keeper_shots < Tuning.KEEPER_DARTS \
				and _state.round_time >= Keeper.shot_time(visit, _state.keeper_shots):
			_state.keeper_shots += 1
			_rpc_dart_shot.rpc(_state.next_dart_id, Keeper.OWNER_ID, Keeper.dart_start(_state.keeper_post),
					Keeper.direction(_state.keeper_post), _state.round_time)
			_state.next_dart_id += 1
		return
	if _state.keeper_fed or _state.round_time < Keeper.land_time(visit):
		return
	_state.keeper_fed = true
	var drops := PackedInt32Array()
	for cell: Vector2i in _state.keeper_cells:
		# A bomb, a power-up or a closing wall got there first: that banana is lost.
		if Keeper.can_land(_arena.grid, cell, _state.bombs, _state.power_ups):
			drops.append_array([cell.x, cell.y, PowerUp.roll(_state.rng, 1.0)])
	_rpc_keeper_fed.rpc(_state.round_number, drops)


## Host -> all: the keeper's next visit, a warning before it acts. cells: where bananas land (feeding).
@rpc("authority", "call_local", "reliable")
func _rpc_keeper_visit(round_number: int, visit: int, mood: int, post: Vector2i, cells: PackedInt32Array) -> void:
	if round_number != _state.round_number or not _state.has_keeper or mood < 0 or mood >= Keeper.Mood.size() \
			or not Keeper.is_valid_post(post) or cells.size() > 2 * Tuning.KEEPER_FEED_MAX:
		return
	_state.keeper_visit = visit
	_state.keeper_mood = mood as Keeper.Mood
	_state.keeper_post = post
	_state.keeper_cells = MatchState.unpack_cells(cells)
	_state.keeper_shots = 0
	_state.keeper_fed = _state.keeper_mood == Keeper.Mood.MAD
	_zoo.show_visit(visit, _state.keeper_mood, post, _state.keeper_cells)
	if Net.is_host():
		print("[Match] keeper visit %d mood=%d post=%s" % [visit, mood, post])


## Host -> all: the keeper's bananas land as power-ups (x, y, kind per banana).
@rpc("authority", "call_local", "reliable")
func _rpc_keeper_fed(round_number: int, drops: PackedInt32Array) -> void:
	if round_number != _state.round_number:
		return
	_zoo.bananas_landed()
	for index: int in range(0, drops.size() - 2, 3):
		var cell := Vector2i(drops[index], drops[index + 1])
		var kind := drops[index + 2]
		if ArenaGrid.is_inside(cell) and kind != PowerUp.Kind.NONE and PowerUp.Kind.values().has(kind):
			_state.spawn_power_up(cell, kind as PowerUp.Kind)
			Audio.play("banana_land", 0.06, _state.pan_at(ArenaGrid.cell_to_world(cell)))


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
		_rpc_player_died.rpc(victim, 0, MatchRecord.Cause.WALL)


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
			var credit: MatchState.FlameCredit = _state.flame_credits.get(cell)
			if credit != null:
				_rpc_player_died.rpc(peer_id, credit.owner_id, credit.cause)
			else:
				_rpc_player_died.rpc(peer_id, 0, MatchRecord.Cause.BOMB)
			continue
		# Where the power-up is drawn: a drifting one is keyed on the cell it heads to.
		var item_cell := bomb_system.power_up_at(cell)
		if item_cell != Items.NO_CELL:
			_state.stats[peer_id].apply(_state.power_ups[item_cell].kind)
			_state.record.line(peer_id).power_ups += 1
			_host_send_stats(peer_id, item_cell)

	if _showdown_wait > 0.0:
		_showdown_wait = maxf(_showdown_wait - delta, 0.0)
		if _showdown_wait == 0.0:
			_host_check_round_end()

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
	# Away seats play on autopilot: like bots, they do not keep a round going.
	var ids: Array[int] = []
	ids.assign(_state.players.keys())
	var humans := Seats.active_humans(Net.players, ids)
	if Scoring.round_over(_state.alive_ids(), _state.round_player_count):
		_end_timer = Tuning.END_DELAY * _pace
		_rpc_round_ending.rpc(_state.round_number)
		return
	var showdown := Scoring.showdown(_state.alive_ids(), humans, _state.round_player_count)
	if showdown and not _showdown:
		if _showdown_wait < 0.0:
			_showdown_wait = Tuning.SHOWDOWN_DELAY * _pace
		if _showdown_wait > 0.0:
			return
	_showdown_wait = -1.0
	if showdown != _showdown:
		_sync_round_clock()
		_rpc_showdown.rpc(_state.round_number, showdown, _state.round_time, Time.get_ticks_msec())


## Host -> all: the showdown starts (no human alive, 2+ players left) or stops (an away player
## is back in control) at `round_time`, which is `host_ms` on the host's clock.
## Host -> all: the round is decided; it ends after END_DELAY. Nothing fires meanwhile (cannons, keeper).
@rpc("authority", "call_local", "reliable")
func _rpc_round_ending(round_number: int) -> void:
	if round_number == _state.round_number and _state.phase == Phase.PLAYING:
		_state.phase = Phase.ENDING


@rpc("authority", "call_local", "reliable")
func _rpc_showdown(round_number: int, on: bool, round_time: float, host_ms: int) -> void:
	if round_number != _state.round_number or _state.phase != Phase.PLAYING or on == _showdown \
			or not is_finite(round_time):
		return
	var now := float(Time.get_ticks_msec())
	var host: Player = _state.players.get(Net.HOST_ID)
	# When the switch happened on this phone's clock (received a bit late at most).
	var switch_ms := float(host_ms) if Net.is_host() else now
	if not Net.is_host() and host != null and host.clock_offset() != INF:
		switch_ms = minf(now, host_ms + host.clock_offset())
	if on:
		if round_time < _state.sudden_death_at:
			_state.sudden_death_at = maxf(round_time, 0.0)
			_closing.reset(_state.sudden_death_at)
		_showdown_at = round_time
		_showdown_ms = switch_ms
		_showdown_real = (now - switch_ms) / 1000.0
		_hurried = true
		_hud.show_big_text("SHOWDOWN!", 110, 0.6, true)
		Audio.play("hurry_up", 0.0)
		Audio.set_music_speed(HURRY_MUSIC_SPEED)
	else:
		# Back to normal speed: the round clock goes on from the same time.
		_go_ms = switch_ms - round_time * 1000.0 / _base_time_scale
		_host_go_ms = host_ms - round_time * 1000.0 / _base_time_scale
	_showdown = on
	Engine.time_scale = _base_time_scale
	_sync_round_clock()
	print("[Match] showdown %s at %.0f s" % ["on" if on else "off", round_time])


# Real seconds since the showdown started.
func _showdown_elapsed() -> float:
	if _sim_clock:
		return _showdown_real
	return (Time.get_ticks_msec() - _showdown_ms) / 1000.0


func _end_showdown() -> void:
	if _showdown:
		_showdown = false
		Engine.time_scale = _base_time_scale


func _host_finish_round() -> void:
	var winners := Scoring.round_winners(_state.alive_ids(), _state.round_player_count)
	for peer_id: int in winners:
		_scores[peer_id] = _scores.get(peer_id, 0) + 1
	_state.record.end_round(winners, _state.round_time, _state.sudden_death_at, _scores)
	var winner := Scoring.match_winner(_scores, _target_score)
	var match_over := winner != 0
	if not match_over and _host_too_few_players():
		match_over = true
		winner = _host_last_player()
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
		# The round break: phones waiting to join the match come in now and play the next round.
		Net.admit_now = true
		Net.admit_held()
		_break_ends_ms = Time.get_ticks_msec() + int((Tuning.BANNER_TIME + Tuning.SCOREBOARD_TIME) * _pace * 1000.0
				/ Engine.time_scale)
		_after((Tuning.BANNER_TIME + Tuning.SCOREBOARD_TIME) * _pace, _host_next_round)


func _host_next_round() -> void:
	if _hold or _state.phase != Phase.ROUND_OVER or _match_over:
		return
	# Everyone else left during the round break: the match ends rather than a round for one.
	if _host_too_few_players():
		_match_over = true
		_host_end_match(_host_last_player())
		return
	if not _all_ready():
		if _ready_deadline == 0:
			_ready_deadline = Time.get_ticks_msec() + int(READY_TIMEOUT * 1000.0)
		if Time.get_ticks_msec() < _ready_deadline:
			_after(0.1, _host_next_round)
			return
	_host_start_round()


# A match that started with several players ends when fewer than 2 are left.
func _host_too_few_players() -> bool:
	return _started_with_several and Net.players.size() < 2


func _host_last_player() -> int:
	return Net.get_player_ids()[0] if Net.players.size() == 1 else 0


# Every phone that plays the next round has its match screen loaded.
func _all_ready() -> bool:
	if Net.has_pending_joins():
		return false
	for peer_id: int in Seats.active_humans(Net.players, Net.get_player_ids()):
		if not _ready_peers.has(peer_id):
			return false
	return true


func _host_end_match(winner_id: int) -> void:
	var summary := _state.record.summary(Net.get_player_ids(), winner_id)
	var awarded := PackedStringArray()
	for award: Dictionary in summary["awards"]:
		awarded.append("%s=%d" % [award["id"], award["peer_id"]])
	print("[Match] match over winner=%d awards=%s" % [winner_id, ",".join(awarded)])
	Net.end_match(_scores, winner_id, summary)


func _update_aim() -> void:
	var me := _state.local_player()
	if me == null or not me.alive or not _state.is_live() \
			or _state.my_stats().item != PowerUp.Kind.PINEAPPLE:
		_aim.hide()
		return
	var cell := ArenaGrid.world_to_cell(me.position)
	_aim.aim(me.position, Items.pineapple_landing(_arena.grid, cell, Player.direction_of(me.facing)))


# Before Go: "MATCH POINT" and the names of the players who can win the match this round.
func _show_match_point(ids: Array[int]) -> void:
	var ready := Scoring.match_point_ids(_scores, ids, _target_score)
	if ready.is_empty():
		return
	var names := PackedStringArray()
	for peer_id: int in ready:
		names.append(Net.get_player_name(peer_id))
	_hud.show_round_tag("MATCH POINT\n%s" % " & ".join(names))
	print("[Match] match point for %s" % [ready])


func _show_count(value: int) -> void:
	if _state.phase == Phase.COUNTDOWN:
		_hud.show_big_text(str(value), 140)
		Audio.play("countdown_beep", 0.0)


func _show_scoreboard() -> void:
	_hud.show_scoreboard(Net.get_player_ids(), _scores, not Net.solo, _hold, Net.get_player_name(_holder),
			Tuning.SCOREBOARD_TIME * _pace)
	# Tests: --hold-break=SECONDS presses Hold at the first round break, then Next round SECONDS later.
	var hold_break := float(DevFlags.get_value("hold-break", "0"))
	if hold_break > 0.0 and _state.round_number == 1 and not _hold:
		_on_hold_pressed()
		_after(hold_break, _on_hold_pressed)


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
	# Fit the arena with its frame, so the corner posts and outline are never cut by the screen edge.
	var framed := shown_size + Vector2.ONE * 2.0 * ArenaFrame.POST_OUT
	var side_scale := minf((safe.size.x - 2.0 * (SIDE_GUTTER + 2.0 * MARGIN)) / framed.x,
			safe.size.y / framed.y)
	var top_scale := minf(safe.size.x / framed.x,
			(safe.size.y - 2.0 * (TOP_GUTTER + 2.0 * MARGIN)) / framed.y)
	var side_mode := side_scale >= top_scale
	var zoom := maxf(maxf(side_scale, top_scale), 0.05)
	var shown := (shown_size * zoom).round()
	var origin := (safe.position + (safe.size - shown) / 2.0).round()
	_view.position = origin
	_view.size = shown
	_world.scale = Vector2.ONE * zoom
	_world.position = -VIEW_RECT.position * zoom
	for frame: ArenaFrame in _frames:
		frame.place(Rect2(origin, shown), zoom)
	_hud.place(Rect2(origin, shown), side_mode, safe, MARGIN)


func _on_player_left(peer_id: int) -> void:
	print("[Match] player %d left" % peer_id)
	_remove_round_player(peer_id)
	_scores.erase(peer_id)
	if not Net.is_host():
		return
	_ready_peers.erase(peer_id)
	if _state.phase == Phase.WAITING:
		_host_check_ready()
	else:
		_host_check_round_end()


func _remove_round_player(peer_id: int) -> void:
	bot_driver.remove_brain(peer_id)
	_state.pilots.erase(peer_id)
	if _state.players.has(peer_id):
		_state.players[peer_id].queue_free()
		_state.players.erase(peer_id)
	_state.stats.erase(peer_id)
	_state.item_actions.erase(peer_id)
	_hud.remove_player(peer_id)


# Host: an away player's seat is played by the autopilot; when the phone is back, it takes over again
# where the autopilot left the player.
func _on_player_away_changed(peer_id: int, away: bool) -> void:
	_hud.set_away(peer_id, away)
	var player: Player = _state.players.get(peer_id)
	if player != null:
		player.set_bot_level(Net.get_look_level(peer_id))
	if not Net.is_host():
		if player != null and peer_id != Net.my_id():
			player.reset_snapshots()
		return
	var playing := _state.phase == Phase.COUNTDOWN or _state.is_live()
	if away and player != null and player.alive and playing:
		_start_autopilot(peer_id)
	elif not away:
		_stop_autopilot(peer_id)
		if multiplayer.get_peers().has(peer_id):
			var at := player.position if player != null else Vector2.ZERO
			var facing := int(player.facing) if player != null else 0
			_rpc_handover.rpc_id(peer_id, _state.round_number if player != null else 0, at, facing)
	if _state.phase == Phase.WAITING:
		_host_check_ready()
	else:
		_host_check_round_end()


func _start_autopilot(peer_id: int) -> void:
	if bot_driver.has_brain(peer_id):
		return
	var player := _state.players[peer_id]
	player.set_driven_here(true)
	var pilot := PilotController.Pilot.new()
	pilot.ignored = _bombs_under(player.position)
	pilot.busy = _state.stats_of(peer_id).sleep_left  # a sleeping monkey stays asleep
	_state.pilots[peer_id] = pilot
	var brain := BotBrain.new(Tuning.AUTOPILOT_LEVEL as BotBrain.Level)
	brain.set_seed(_state.rng.randi())
	bot_driver.add_brain(peer_id, brain)
	print("[Match] autopilot on for %d" % peer_id)


func _stop_autopilot(peer_id: int) -> void:
	if not bot_driver.has_brain(peer_id):
		return
	bot_driver.remove_brain(peer_id)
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


## Host -> a phone back from away: its player is where the autopilot left it.
@rpc("authority", "call_remote", "reliable")
func _rpc_handover(round_number: int, at: Vector2, facing: int) -> void:
	_state.awaiting_handover = false
	var me := _state.local_player()
	if round_number != _state.round_number or me == null or not me.alive or not at.is_finite():
		return
	var place := at.clamp(Vector2.ZERO, Arena.PIXEL_SIZE)
	me.set_local_state(place, clampi(facing, 0, Player.Facing.size() - 1) as Player.Facing)
	me.reset_physics_interpolation()
	var pilot: PilotController.Pilot = _state.pilots.get(Net.my_id())
	if pilot != null:
		pilot.ignored = _bombs_under(place)
		# A slide or move from before the pause would carry the player off on its own.
		pilot.slide = Vector2i.ZERO
		pilot.intent.stop()
	print("[Match] back in control")


# Host: a phone came back to its seat. The score follows; the phone plays from the next round.
func _on_player_rekeyed(old_id: int, new_id: int) -> void:
	print("[Match] seat %d now played by %d" % [old_id, new_id])
	if _scores.has(old_id):
		_scores[new_id] = _scores[old_id]
		_scores.erase(old_id)
	_state.record.rekey(old_id, new_id)
	_ready_peers.erase(old_id)
	if _state.players.has(old_id) and _state.phase != Phase.ROUND_OVER:
		_remove_round_player(old_id)
		_host_check_round_end()
	for peer_id: int in _ready_remote_peers():
		_rpc_sync_scores.rpc_id(peer_id, _scores.duplicate())


@rpc("authority", "call_remote", "reliable")
func _rpc_sync_scores(scores: Dictionary) -> void:
	_scores.assign(scores)
	_hud.set_scores(_scores)
	if _hud.is_scoreboard_visible():
		_hud.update_scoreboard(Net.get_player_ids(), _scores)


func _on_hold_pressed() -> void:
	if Net.solo or _state.phase != Phase.ROUND_OVER:
		return
	if Net.is_host():
		_host_set_hold(not _hold, Net.my_id())
	else:
		_rpc_request_hold.rpc_id(Net.HOST_ID, _state.round_number, not _hold)


## A player taps Hold or Next round. Host only.
@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_hold(round_number: int, holding: bool) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if Net.is_host() and round_number == _state.round_number and Net.players.has(sender) and not Net.is_bot(sender):
		_host_set_hold(holding, sender)


func _host_set_hold(holding: bool, by_id: int) -> void:
	if _state.phase != Phase.ROUND_OVER or _match_over or holding == _hold:
		return
	for peer_id: int in _ready_remote_peers():
		_rpc_hold.rpc_id(peer_id, _state.round_number, holding, by_id)
	_rpc_hold(_state.round_number, holding, by_id)


# Peers whose match screen is loaded: a phone that just joined has none until it says it is ready.
func _ready_remote_peers() -> Array[int]:
	var result: Array[int] = []
	for peer_id: int in multiplayer.get_peers():
		if _ready_peers.has(peer_id):
			result.append(peer_id)
	return result


## Host -> all: the round break is held by `by_id`, or released (the next round starts at once).
@rpc("authority", "call_local", "reliable")
func _rpc_hold(round_number: int, holding: bool, by_id: int) -> void:
	if round_number != _state.round_number or _state.phase != Phase.ROUND_OVER:
		return
	_hold = holding
	_holder = by_id if holding else 0
	_hud.set_hold(holding, Net.get_player_name(by_id))
	print("[Match] round break %s by %d" % ["held" if holding else "released", by_id])
	if Net.is_host() and not holding:
		_host_next_round()


# Single player: the leave dialog is a pause menu.
func _on_leave_dialog_toggled(open: bool) -> void:
	if not Net.solo:
		return
	if open:
		_freeze()
	else:
		_unfreeze()


func _on_app_paused() -> void:
	if Net.solo:
		_hud.open_leave_dialog()


# The host's own round clock skips the time its app was paused; a client waits for its handover.
func _on_app_resumed(paused_ms: int) -> void:
	if Net.solo:
		return
	if Net.is_host():
		_shift_round_clock(paused_ms)
		return
	var me := _state.local_player()
	var playing := _state.phase == Phase.COUNTDOWN or _state.is_live()
	_state.awaiting_handover = me != null and me.alive and playing


# Clients: the host's app is paused, so the match stands still until it is back.
func _on_host_away_changed(away: bool, paused_ms: int) -> void:
	if away:
		_freeze()
		_hud.show_host_away(Net.AWAY_TIMEOUT_MS / 1000.0)
	else:
		_unfreeze(paused_ms)
		_hud.hide_notice()


func _freeze() -> void:
	if _frozen_since != 0:
		return
	_frozen_since = Time.get_ticks_msec()
	get_tree().paused = true
	print("[Match] paused")


## The round clock skips the freeze as timed here. host_paused_ms: the host's own count of its pause
## (-1: none). Its clock can stop while the phone sleeps, so it only moves the host's clock, and its
## positions are timed afresh (see _sync_round_clock).
func _unfreeze(host_paused_ms: int = -1) -> void:
	if _frozen_since == 0:
		return
	var frozen := Time.get_ticks_msec() - _frozen_since
	_frozen_since = 0
	get_tree().paused = false
	_shift_round_clock(frozen, frozen if host_paused_ms < 0 else host_paused_ms)
	if host_paused_ms >= 0:
		# Everyone the host drives (itself, bots, autopilot seats) is stamped with its clock.
		for peer_id: int in _state.players:
			if peer_id == Net.HOST_ID or Net.is_bot(peer_id) or Net.is_away(peer_id):
				_state.players[peer_id].reset_snapshots()
	print("[Match] resumed after %d ms" % frozen)


# The round clock follows the wall clock (see _sync_round_clock): skip a pause so no time is lost.
func _shift_round_clock(paused_ms: int, host_paused_ms: int = paused_ms) -> void:
	_go_ms += paused_ms
	_host_go_ms += host_paused_ms
	_showdown_ms += paused_ms


func _clear_round() -> void:
	for layer: Node2D in [_state.power_up_layer, _state.mine_layer, _state.bomb_layer, _state.flame_layer,
			_state.player_layer, _state.dart_layer, _state.pineapple_layer]:
		for child: Node in layer.get_children():
			child.queue_free()
	_state.clear_round()
	bot_driver.clear()
	pilot_controller.clear()
	_end_showdown()
	_showdown_wait = -1.0
	_hurried = false
	_last_tick = 0


# Stops while the match is paused.
func _after(seconds: float, callback: Callable) -> void:
	get_tree().create_timer(seconds, false).timeout.connect(_run_if_same_round.bind(_state.round_number, callback))


func _run_if_same_round(round_number: int, callback: Callable) -> void:
	if round_number == _state.round_number:
		callback.call()


# The seat of an away player is driven by the host: a late request from its phone is ignored.
func _sender_is_player(sender: int) -> bool:
	return _state.players.has(sender) and not Net.is_away(sender)
