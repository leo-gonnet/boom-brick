extends Control

enum Phase { WAITING, COUNTDOWN, PLAYING, ENDING, ROUND_OVER }

const PLAYER_SCENE := preload("res://scenes/match/player.tscn")
const BOMB_SCENE := preload("res://scenes/match/bomb.tscn")
const FLAME_SCENE := preload("res://scenes/match/flame.tscn")
const POWER_UP_SCENE := preload("res://scenes/match/power_up.tscn")

const DEFAULT_TARGET_SCORE := 3
const READY_TIMEOUT := 3.0
const COUNTDOWN_TIME := 3.0
const END_DELAY := 1.0
const BANNER_TIME := 1.6
const SCOREBOARD_TIME := 3.0
const SEND_RATE := 30.0
const MAX_BOMB_DISTANCE := 1
const MOVE_ACTIONS: Dictionary[StringName, Vector2i] = {
	&"move_up": Vector2i.UP,
	&"move_down": Vector2i.DOWN,
	&"move_left": Vector2i.LEFT,
	&"move_right": Vector2i.RIGHT,
}
const VIEW_RECT := Rect2(Vector2(0.0, ArenaGrid.CELL_SIZE / 2.0),
		Arena.PIXEL_SIZE - Vector2(0.0, ArenaGrid.CELL_SIZE))
const SIDE_GUTTER := 172.0
const TOP_GUTTER := 96.0
const MARGIN := 8.0
const BOMB_VIBRATION_MS := 30
const PUSH_REQUEST_INTERVAL := 0.25
const ITEM_REQUEST_WAIT := 0.3
const MINE_MARKER_TEXTURE := preload("res://assets/sprites/mine_marker.png")
const MINE_MARKER_ALPHA := 0.55
const HURRY_MUSIC_SPEED := 1.12
const STING_DUCK_TIME := 1.6
const PICKUP_PITCH: Dictionary[PowerUp.Kind, float] = {
	PowerUp.Kind.BOMB: 1.0,
	PowerUp.Kind.FLAME: 1.06,
	PowerUp.Kind.SPEED: 0.94,
	PowerUp.Kind.GLOVE: 0.89,
	PowerUp.Kind.SKATE: 1.12,
}

var _phase := Phase.WAITING
var _round := 0
var _map_kind := MapGen.Kind.JUNGLE
var _target_score := DEFAULT_TARGET_SCORE
var _scores: Dictionary[int, int] = {}
var _players: Dictionary[int, Player] = {}
var _stats: Dictionary[int, PlayerStats] = {}
var _bombs: Dictionary[Vector2i, Bomb] = {}
var _power_ups: Dictionary[Vector2i, PowerUpItem] = {}
var _flames: Dictionary[Vector2i, float] = {}
var _is_solid: Callable
var _peels: Dictionary[int, BananaPeel] = {}
var _mine_markers: Dictionary[int, Sprite2D] = {}

var _pilots: Dictionary[int, Pilot] = {}

var _held: Array[StringName] = []
var _send_cooldown := 0.0
var _brains: Dictionary[int, BotBrain] = {}
var _bot_send_cooldown := 0.0
var _shared: BotBrain.Snapshot
var _shared_frame := -1
var _round_time := 0.0
var _go_ms := 0.0
var _host_go_ms := 0.0

var _pace := 1.0

var _rng := RandomNumberGenerator.new()
var _ready_peers: Dictionary[int, bool] = {}
var _end_timer := 0.0
var _round_player_count := 0
var _started_with_several := false
var _next_bomb_id := 1
var _tree_timers: Dictionary[Vector2i, float] = {}
var _mines: Dictionary[Vector2i, Items.Mine] = {}
var _item_actions: Dictionary[int, ItemAction] = {}
var _next_peel_id := 1
var _pineapples: Dictionary[int, Items.Pineapple] = {}
var _pineapple_origins: Dictionary[int, Vector2i] = {}
var _next_pineapple_id := 1
var _closing_order := SuddenDeath.spiral()
var _sudden_death_at := INF
var _closed := 0
var _has_water := false
var _hurried := false
var _last_tick := 0
var _profiling := DevFlags.has("profile")
var _frame_us := PackedInt64Array()

@onready var _view: Control = $View
@onready var _world: Node2D = $View/World
@onready var _arena: Arena = $View/World/Arena
@onready var _power_up_layer: Node2D = $View/World/PowerUps
@onready var _mine_layer: Node2D = $View/World/Mines
@onready var _bomb_layer: Node2D = $View/World/Bombs
@onready var _flame_layer: Node2D = $View/World/Flames
@onready var _player_layer: Node2D = $View/World/Players
@onready var _peel_layer: Node2D = $View/World/Peels
@onready var _pineapple_layer: Node2D = $View/World/Pineapples
@onready var _aim: PineappleAim = $View/World/Aim
@onready var _closing: ClosingWalls = $View/World/ClosingWalls
@onready var _hud: Hud = $Hud


func _ready() -> void:
	resized.connect(_layout)
	_layout.call_deferred()
	_hud.leave_confirmed.connect(Net.leave)
	Net.player_left.connect(_on_player_left)
	_is_solid = Movement.solid_check(_arena.grid, _bombs)
	_closing.setup(_arena)
	if DevFlags.has("fast-rounds"):
		_pace = 0.3
	print("[Match] ready with %d players" % Net.players.size())
	if Net.is_host():
		_rng.randomize()
		_target_score = maxi(1, int(DevFlags.get_value("target-score", str(DEFAULT_TARGET_SCORE))))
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
	if _profiling and (_phase == Phase.PLAYING or _phase == Phase.ENDING):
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
	if not _flames.is_empty():
		for cell: Vector2i in _flames.keys():
			_flames[cell] -= delta
			if _flames[cell] <= 0.0:
				_flames.erase(cell)
	if _phase == Phase.PLAYING or _phase == Phase.ENDING:
		_tick_item_timers(delta)
	_control_local_player(delta)
	if _phase == Phase.PLAYING or _phase == Phase.ENDING:
		_sync_round_clock()
		_advance_sudden_death()
		if Net.is_host():
			_host_drive_bots(delta)
		_drift_pilots(delta)
		_advance_moving_bombs(delta)
		_advance_peels(delta)
		_advance_pineapples(delta)
		if Net.is_host():
			_host_drift_items()
			_host_tick(delta)
			_host_send_bot_states(delta)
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
	_round = round_number
	_map_kind = map_kind as MapGen.Kind
	_target_score = target_score
	_scores.assign(scores)
	_clear_round()
	_arena.build(grid, _map_kind)
	_has_water = _arena.has_water()
	_is_solid = Movement.solid_check(grid, _bombs)
	_sudden_death_at = maxf(round_seconds, 0.0)
	_closing.reset(_sudden_death_at)
	_hud.set_timer(_sudden_death_at)
	Audio.set_music_speed(1.0)
	Audio.play_music(MapGen.NAMES[_map_kind].to_lower())
	print("[Match] round %d grid hash=%s map=%s" % [_round, grid_data.hex_encode().md5_text().left(12),
			MapGen.NAMES[_map_kind]])

	var ids := Net.get_player_ids()
	var spawns := ArenaGrid.spawn_cells()
	for peer_id: int in ids:
		var color_index := Net.get_color_index(peer_id)
		var driven_here := peer_id == Net.my_id() or (Net.is_host() and Net.is_bot(peer_id))
		var player := PLAYER_SCENE.instantiate() as Player
		_player_layer.add_child(player)
		player.setup(peer_id, color_index, ArenaGrid.cell_to_world(spawns[color_index % spawns.size()]),
				driven_here)
		_players[peer_id] = player
		_stats[peer_id] = PlayerStats.new()
		if driven_here:
			_pilots[peer_id] = Pilot.new()
		if Net.is_host() and Net.is_bot(peer_id):
			_brains[peer_id] = BotBrain.new(Net.get_bot_level(peer_id) as BotBrain.Level)
		elif peer_id == Net.my_id() and DevFlags.has("bot"):
			_brains[peer_id] = BotBrain.new()
	_round_player_count = ids.size()

	_hud.set_players(ids, Net.my_id(), _target_score)
	_hud.set_scores(_scores)
	_hud.set_round(_round, MapGen.NAMES[_map_kind])
	_hud.set_local_stats(_my_stats())
	_hud.hide_overlays()
	_hud.set_controls_active(true)
	_phase = Phase.COUNTDOWN
	_show_count(3)
	_after(COUNTDOWN_TIME * _pace / 3.0, _show_count.bind(2))
	_after(COUNTDOWN_TIME * _pace * 2.0 / 3.0, _show_count.bind(1))
	if Net.is_host():
		_after(COUNTDOWN_TIME * _pace, _host_go)


@rpc("authority", "call_local", "reliable")
func _rpc_go(round_number: int, host_time_ms: int) -> void:
	if round_number != _round:
		return
	_phase = Phase.PLAYING
	_host_go_ms = float(host_time_ms)
	_go_ms = float(Time.get_ticks_msec())
	_sync_round_clock()
	_hud.show_big_text("GO!", 140, 0.35)
	Audio.play("countdown_go", 0.0)
	if Net.is_host():
		_host_give_dev_item()
		_host_check_round_end()


@rpc("any_peer", "call_remote", "unreliable_ordered")
func _rpc_position(round_number: int, player_position: Vector2, facing: int, time_ms: int) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if round_number != _round or not _players.has(sender) or sender == Net.my_id() \
			or not player_position.is_finite():
		return
	var player := _players[sender]
	if player.alive:
		player.push_snapshot(player_position.clamp(Vector2.ZERO, Arena.PIXEL_SIZE), facing, float(time_ms))


@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_bot_states(round_number: int, ids: PackedInt32Array, positions: PackedVector2Array,
		facings: PackedInt32Array, time_ms: int) -> void:
	if round_number != _round or ids.size() != positions.size() or ids.size() != facings.size():
		return
	for index: int in ids.size():
		var player: Player = _players.get(ids[index])
		if player != null and player.alive and Net.is_bot(ids[index]):
			player.push_snapshot(positions[index], facings[index], float(time_ms))


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_bomb(round_number: int, cell: Vector2i) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if Net.is_host() and round_number == _round and _sender_is_player(sender):
		_host_try_place_bomb(sender, cell)


@rpc("authority", "call_local", "reliable")
func _rpc_bomb_placed(bomb_id: int, cell: Vector2i, owner_id: int, flame_range: int) -> void:
	if _bombs.has(cell):
		return
	var bomb := BOMB_SCENE.instantiate() as Bomb
	_bomb_layer.add_child(bomb)
	bomb.setup(bomb_id, cell, owner_id, flame_range)
	_bombs[cell] = bomb
	_let_pilots_off(cell)
	Audio.play("bomb_place", 0.06, _pan_at(bomb.position))
	if owner_id == Net.my_id() and OS.has_feature("mobile"):
		Input.vibrate_handheld(BOMB_VIBRATION_MS)
	if Net.is_host():
		print("[Match] bomb placed cell=%s owner=%d" % [cell, owner_id])


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_push(round_number: int, cell: Vector2i, direction: Vector2i) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if Net.is_host() and round_number == _round and _sender_is_player(sender):
		_host_try_push(sender, cell, direction)


@rpc("authority", "call_local", "reliable")
func _rpc_bomb_pushed(bomb_id: int, from: Vector2i, direction: Vector2i, end: Vector2i) -> void:
	var bomb := _find_bomb(bomb_id)
	if bomb == null:
		return
	if bomb.cell != from:
		_move_bomb_key(bomb, from)
	for pilot: Pilot in _pilots.values():
		pilot.ignored.erase(from)
	bomb.start_slide(direction, end)
	Audio.play("bomb_kick", 0.06, _pan_at(bomb.position))
	if Net.is_host():
		print("[Match] bomb pushed from=%s dir=%s end=%s" % [from, direction, end])


@rpc("authority", "call_local", "reliable")
func _rpc_bomb_drift(bomb_id: int, from: Vector2i, to: Vector2i) -> void:
	var bomb := _find_bomb(bomb_id)
	if bomb == null:
		return
	var other: Bomb = _bombs.get(to)
	if other != null and other != bomb:
		# Client only: a glove slide shown late still holds the cell; it is further on.
		var ahead := other.cell + other.slide_direction
		if not other.sliding or _bombs.has(ahead) or _arena.grid.is_solid(ahead):
			return
		_move_bomb_key(other, ahead)
	if bomb.cell != from or bomb.sliding:
		_move_bomb_key(bomb, from)
		bomb.stop_slide()
	bomb.drifting = true
	_move_bomb_key(bomb, to)


@rpc("authority", "call_local", "reliable")
func _rpc_power_up_drift(from: Vector2i, to: Vector2i) -> void:
	var item: PowerUpItem = _power_ups.get(from)
	if item == null or _power_ups.has(to):
		return
	_power_ups.erase(from)
	_power_ups[to] = item
	item.drift_to(to)


@rpc("authority", "call_local", "reliable")
func _rpc_tree_regrown(cell: Vector2i) -> void:
	_arena.set_tree(cell, true)
	Audio.play("tree_ripe", 0.03, _pan_at(ArenaGrid.cell_to_world(cell)))


@rpc("authority", "call_remote", "reliable")
func _rpc_bomb_stopped(bomb_id: int, cell: Vector2i) -> void:
	var bomb := _find_bomb(bomb_id)
	if bomb == null or not bomb.sliding:
		return
	var offset := cell - bomb.cell
	if offset.x * bomb.slide_direction.x + offset.y * bomb.slide_direction.y >= 0:
		# Not reached yet (the usual case: clients run slightly behind the host).
		bomb.slide_end = cell
	else:
		_move_bomb_key(bomb, cell)
		_land_bomb(bomb)


@rpc("authority", "call_local", "reliable")
func _rpc_explosion(flames: PackedInt32Array, bombs: PackedInt32Array, bricks: PackedInt32Array,
		trees: PackedInt32Array, lost_power_ups: PackedInt32Array, new_power_ups: PackedInt32Array) -> void:
	for bomb_id: int in bombs:
		var bomb := _find_bomb(bomb_id)
		if bomb != null:
			_bombs.erase(bomb.cell)
			bomb.queue_free()
		elif _mine_markers.has(bomb_id):
			_mine_markers[bomb_id].queue_free()
			_mine_markers.erase(bomb_id)
	var burned: Array[Vector2i] = []
	for cell: Vector2i in _unpack_cells(lost_power_ups):
		if _power_ups.has(cell):
			burned.append(cell)
			_power_ups[cell].queue_free()
			_power_ups.erase(cell)
	var brick_cells := _unpack_cells(bricks)
	for cell: Vector2i in brick_cells:
		_arena.destroy_brick(cell)
	for cell: Vector2i in _unpack_cells(trees):
		_arena.set_tree(cell, false)
	for index: int in range(0, flames.size() - 2, 3):
		var cell := Vector2i(flames[index], flames[index + 1])
		var flame := FLAME_SCENE.instantiate() as FlameCell
		flame.position = ArenaGrid.cell_to_world(cell)
		_flame_layer.add_child(flame)
		flame.setup(flames[index + 2])
		_flames[cell] = FlameCell.LIFETIME
	for index: int in range(0, new_power_ups.size() - 2, 3):
		_spawn_power_up(Vector2i(new_power_ups[index], new_power_ups[index + 1]),
				new_power_ups[index + 2] as PowerUp.Kind)
	_play_explosion(flames, brick_cells, burned, not trees.is_empty())
	if Net.is_host():
		print("[Match] explosion bombs=%d flames=%d bricks=%d trees=%d" % [bombs.size(),
				floori(flames.size() / 3.0), brick_cells.size(), floori(trees.size() / 2.0)])


@rpc("authority", "call_local", "reliable")
func _rpc_power_up_taken(cell: Vector2i, peer_id: int, bomb_capacity: int, flame_range: int,
		speed_bonuses: int, glove: bool, skate: bool, item: int, item_uses: int) -> void:
	if _power_ups.has(cell):
		var kind := _power_ups[cell].kind
		var pan := _pan_at(ArenaGrid.cell_to_world(cell))
		if PowerUp.is_item(kind):
			Audio.play("item_pickup", 0.03, pan)
		else:
			Audio.play("powerup_pickup", 0.02, pan, PICKUP_PITCH.get(kind, 1.0))
		_power_ups[cell].take()
		_power_ups.erase(cell)
	if _stats.has(peer_id):
		var stats := _stats[peer_id]
		stats.bomb_capacity = bomb_capacity
		stats.flame_range = flame_range
		stats.speed_bonuses = speed_bonuses
		stats.glove = glove
		stats.skate = skate
	_set_held_item(peer_id, item, item_uses)
	if _players.has(peer_id):
		_players[peer_id].set_skate(skate)


@rpc("authority", "call_local", "reliable")
func _rpc_player_died(peer_id: int) -> void:
	if not _players.has(peer_id):
		return
	if _players[peer_id].alive:
		Audio.play("player_death", 0.05, _pan_at(_players[peer_id].position))
	_players[peer_id].die()
	_stats_of(peer_id).confused_left = 0.0
	_item_actions.erase(peer_id)
	_hud.set_alive(peer_id, false)
	if peer_id == Net.my_id():
		_hud.set_controls_active(false)
	print("[Match] player %d died at %.0f s" % [peer_id, _round_time])
	if Net.is_host():
		_host_check_round_end()


@rpc("authority", "call_local", "reliable")
func _rpc_round_over(round_number: int, winners: PackedInt32Array, scores: Dictionary,
		match_over: bool) -> void:
	if round_number != _round:
		return
	_phase = Phase.ROUND_OVER
	_hud.set_controls_active(false)
	_stop_items()
	for bomb: Bomb in _bombs.values():
		bomb.set_process(false)
	_closing.stop(_closed)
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
	var winner_id := winners[0] if winners.size() == 1 else 0
	print("[Match] round %d over winner=%d winners=%s scores=%s after %.0f s" % [_round, winner_id,
			winners, _scores, _round_time])
	if not match_over:
		_after(BANNER_TIME * _pace, _show_scoreboard)


@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_item(round_number: int, cell: Vector2i, direction: Vector2i) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if Net.is_host() and round_number == _round and _sender_is_player(sender):
		_host_try_use_item(sender, cell, direction)


@rpc("authority", "call_local", "reliable")
func _rpc_item_used(peer_id: int, kind: int, direction: Vector2i, item: int, uses: int) -> void:
	_set_held_item(peer_id, item, uses)
	var duration := _item_action_time(kind as PowerUp.Kind)
	if duration <= 0.0 or not _players.has(peer_id) or not _players[peer_id].alive:
		return
	_players[peer_id].start_item_action(kind as PowerUp.Kind, direction, duration)
	var pan := _pan_at(_players[peer_id].position)
	if kind == PowerUp.Kind.BANANA:
		Audio.play("banana_eat", 0.06, pan)
	elif kind == PowerUp.Kind.HAMMER:
		Audio.play("hammer_windup", 0.04, pan)
	if _pilots.has(peer_id):
		_pilots[peer_id].busy = duration


@rpc("authority", "call_remote", "reliable")
func _rpc_mine_buried(mine_id: int, cell: Vector2i) -> void:
	if _mine_markers.has(mine_id):
		return
	var marker := Sprite2D.new()
	marker.texture = MINE_MARKER_TEXTURE
	marker.position = ArenaGrid.cell_to_world(cell)
	marker.modulate.a = MINE_MARKER_ALPHA
	_mine_layer.add_child(marker)
	_mine_markers[mine_id] = marker
	Audio.play("mine_bury", 0.06, _pan_at(marker.position))


@rpc("authority", "call_local", "reliable")
func _rpc_peel_thrown(peel_id: int, owner_id: int, cell: Vector2i, direction: Vector2i) -> void:
	if _peels.has(peel_id):
		return
	var peel := BananaPeel.new()
	peel.setup(peel_id, owner_id, cell, direction)
	_peel_layer.add_child(peel)
	_peels[peel_id] = peel
	Audio.play("peel_throw", 0.08, _pan_at(ArenaGrid.cell_to_world(cell)))


@rpc("authority", "call_local", "reliable")
func _rpc_peel_ended(peel_id: int, end: Vector2, victim_id: int) -> void:
	var peel: BananaPeel = _peels.get(peel_id)
	if peel != null:
		_peels.erase(peel_id)
		peel.land(end)
	var victim: Player = _players.get(victim_id)
	if victim != null and victim.alive:
		_stats[victim_id].confused_left = Tuning.CONFUSE_TIME
		victim.set_confused(true)
		Audio.play("peel_hit", 0.05, _pan_at(victim.position))
	if Net.is_host():
		print("[Match] peel ended victim=%d" % victim_id)


@rpc("authority", "call_local", "reliable")
func _rpc_pineapple_thrown(pineapple_id: int, owner_id: int, from: Vector2i, landing: Vector2i,
		flame_range: int, start_time: float) -> void:
	if _pineapples.has(pineapple_id):
		return
	var elapsed := clampf(_round_time - start_time, 0.0, Tuning.PINEAPPLE_FLIGHT)
	var pineapple := Items.Pineapple.new()
	pineapple.id = pineapple_id
	pineapple.owner_id = owner_id
	pineapple.landing = landing
	pineapple.flame_range = flame_range
	pineapple.time_left = Tuning.PINEAPPLE_FLIGHT - elapsed
	_pineapples[pineapple_id] = pineapple
	_pineapple_origins[pineapple_id] = from
	var thrower: Player = _players.get(owner_id)
	var start := thrower.position if thrower != null else ArenaGrid.cell_to_world(from)
	var flying := FlyingPineapple.new()
	_pineapple_layer.add_child(flying)
	flying.setup(start, landing, elapsed)
	Audio.play("pineapple_throw", 0.06, _pan_at(start))
	if Net.is_host():
		print("[Match] pineapple thrown owner=%d from=%s landing=%s" % [owner_id, from, landing])


@rpc("authority", "call_local", "reliable")
func _rpc_hammer_smash(peer_id: int, cell: Vector2i, smash: int, drop: int) -> void:
	if _players.has(peer_id):
		_players[peer_id].smash()
	var pan := _pan_at(ArenaGrid.cell_to_world(cell))
	Audio.play("hammer_smash", 0.05, pan)
	match smash:
		Items.Smash.BREAK_BRICK:
			Audio.play("brick_break", 0.06, pan)
			_arena.destroy_brick(cell)
			_spawn_power_up(cell, drop as PowerUp.Kind)
		Items.Smash.CLEAR_BLOCK:
			_arena.clear_block(cell)
			_tree_timers.erase(cell)
	if Net.is_host():
		print("[Match] hammer smash cell=%s smash=%d" % [cell, smash])


func _host_check_ready() -> void:
	for peer_id: int in Net.players:
		if not _ready_peers.has(peer_id) and not Net.is_bot(peer_id):
			return
	_host_start_first_round()


func _host_start_first_round() -> void:
	if _phase == Phase.WAITING and _round == 0 and is_inside_tree():
		_host_start_round()


func _host_start_round() -> void:
	var kind := MapGen.pick_kind(_rng, _map_kind if _round > 0 else -1)
	var forced := MapGen.NAMES.find(DevFlags.get_value("map").capitalize())
	if forced >= 0:
		kind = forced as MapGen.Kind
	var grid := MapGen.generate(kind, _rng)
	_rpc_start_round.rpc(_round + 1, kind, grid.to_array(), _scores.duplicate(), _target_score,
			_host_round_seconds())


func _host_round_seconds() -> float:
	var forced := float(DevFlags.get_value("sudden-death", "0"))
	if forced > 0.0:
		return forced
	return Tuning.FAST_ROUND_TIME if DevFlags.has("fast-rounds") else Tuning.ROUND_TIME


func _host_go() -> void:
	_rpc_go.rpc(_round, Time.get_ticks_msec())


# Wall clock, aligned to the host's: lost frames (a stall, the app paused) do not shift the closing.
func _sync_round_clock() -> void:
	var host: Player = _players.get(Net.HOST_ID)
	if not Net.is_host() and host != null and host.clock_offset() != INF:
		_go_ms = minf(_go_ms, _host_go_ms + host.clock_offset())
	_round_time = maxf((Time.get_ticks_msec() - _go_ms) / 1000.0 * Engine.time_scale, 0.0)


func _advance_sudden_death() -> void:
	_hud.set_timer(_sudden_death_at - _round_time)
	_tick_timer(_sudden_death_at - _round_time)
	if not _hurried and _round_time >= _sudden_death_at:
		_hurried = true
		if _phase == Phase.PLAYING:
			_hud.show_hurry_up()
			Audio.play("hurry_up", 0.0)
			Audio.set_music_speed(HURRY_MUSIC_SPEED)
		print("[Match] hurry up at %.0f s" % _round_time)
	while _closed < _closing_order.size() \
			and _round_time >= SuddenDeath.land_time(_closed, _sudden_death_at):
		_close_cell(_closing_order[_closed])
		_closed += 1
		if _closed == _closing_order.size():
			print("[Match] arena closed")
	_closing.advance(_round_time)


func _close_cell(cell: Vector2i) -> void:
	var victims: Array[int] = []
	if Net.is_host():
		for peer_id: int in _players:
			var player := _players[peer_id]
			if player.alive and SuddenDeath.hit(player.latest_position, cell) == SuddenDeath.Hit.KILL:
				victims.append(peer_id)
	_arena.close_cell(cell)
	_tree_timers.erase(cell)
	Audio.play("block_land", 0.08, _pan_at(ArenaGrid.cell_to_world(cell)))
	for peer_id: int in _pilots:
		var player: Player = _players.get(peer_id)
		if player == null or not player.alive or victims.has(peer_id):
			continue
		var pilot := _pilots[peer_id]
		pilot.ignored.erase(cell)
		var pushed := SuddenDeath.push_out(player.position, cell, _is_solid)
		if pushed != player.position:
			pilot.ignored = Movement.still_overlapping(pushed, pilot.ignored)
			player.set_local_state(pushed, player.facing)
			player.reset_physics_interpolation()
	if Net.is_host():
		_host_clear_closed_cell(cell, victims)


func _host_clear_closed_cell(cell: Vector2i, victims: Array[int]) -> void:
	var mine_ids := PackedInt32Array()
	if _mines.has(cell):
		mine_ids.append(_mines[cell].id)
		_mines.erase(cell)
	var lost: Array[Vector2i] = []
	if _power_ups.has(cell):
		lost.append(cell)
	if not mine_ids.is_empty() or not lost.is_empty():
		_rpc_explosion.rpc(PackedInt32Array(), mine_ids, PackedInt32Array(), PackedInt32Array(),
				_pack_cells(lost), PackedInt32Array())
	var bomb: Bomb = _bombs.get(cell)
	if bomb != null:
		bomb.stop_slide()
		bomb.drifting = false
		_host_explode([cell] as Array[Vector2i])
	for victim: int in victims:
		_rpc_player_died.rpc(victim)


func _host_tick(delta: float) -> void:
	var expired: Array[Vector2i] = []
	for cell: Vector2i in _bombs:
		var bomb := _bombs[cell]
		bomb.fuse_left -= delta
		if bomb.fuse_left <= 0.0 and not bomb.is_moving():
			expired.append(cell)
	for cell: Vector2i in _host_triggered_mines():
		if not expired.has(cell):
			expired.append(cell)
	if not expired.is_empty():
		_host_explode(expired)
	_host_tick_item_actions(delta)

	if not _tree_timers.is_empty():
		for cell: Vector2i in _tree_timers.keys():
			_tree_timers[cell] -= delta
			if _tree_timers[cell] <= 0.0:
				_tree_timers.erase(cell)
				_rpc_tree_regrown.rpc(cell)

	for peer_id: int in _players:
		var player := _players[peer_id]
		if not player.alive:
			continue
		var cell := ArenaGrid.world_to_cell(player.latest_position)
		if _flames.has(cell):
			_rpc_player_died.rpc(peer_id)
		elif _power_ups.has(cell):
			_stats[peer_id].apply(_power_ups[cell].kind)
			_host_send_stats(peer_id, cell)

	if _phase == Phase.ENDING:
		_end_timer -= delta
		if _end_timer <= 0.0:
			_host_finish_round()


func _host_try_place_bomb(peer_id: int, cell: Vector2i) -> void:
	if _phase != Phase.PLAYING and _phase != Phase.ENDING:
		return
	var player: Player = _players.get(peer_id)
	if player == null or not player.alive:
		return
	if _bombs.has(cell) or _arena.grid.is_solid(cell) or _flames.has(cell) or _item_actions.has(peer_id):
		return
	if _count_bombs(peer_id) >= _stats[peer_id].bomb_capacity:
		return
	var known := ArenaGrid.world_to_cell(player.latest_position)
	if absi(known.x - cell.x) + absi(known.y - cell.y) > MAX_BOMB_DISTANCE:
		return
	_rpc_bomb_placed.rpc(_next_bomb_id, cell, peer_id, _stats[peer_id].flame_range)
	_next_bomb_id += 1


func _host_try_push(peer_id: int, cell: Vector2i, direction: Vector2i) -> void:
	if _phase != Phase.PLAYING and _phase != Phase.ENDING:
		return
	var player: Player = _players.get(peer_id)
	if player == null or not player.alive or not _stats[peer_id].glove:
		return
	var bomb: Bomb = _bombs.get(cell)
	if bomb == null or bomb.is_moving():
		return
	if not BombSlide.is_valid_push(ArenaGrid.world_to_cell(player.latest_position), cell, direction):
		return
	var end := BombSlide.end_cell(cell, direction, _host_slide_blocked)
	if end != cell:
		_rpc_bomb_pushed.rpc(bomb.id, cell, direction, end)


func _host_slide_blocked(cell: Vector2i) -> bool:
	return _arena.grid.is_solid(cell) or _bombs.has(cell)


func _host_explode(triggered: Array[Vector2i], extra: Dictionary[Vector2i, int] = {}) -> void:
	# Moving bombs stay out of the chain: a flame on their cell (or the one they just
	# left) burns their fuse out, so they explode on their next cell centre.
	var ranges: Dictionary[Vector2i, int] = {}
	for cell: Vector2i in _bombs:
		if not _bombs[cell].is_moving():
			ranges[cell] = _bombs[cell].flame_range
	# A bomb resting on a mine goes off with it, with the larger range.
	for cell: Vector2i in _mines:
		ranges[cell] = maxi(ranges.get(cell, 0), _mines[cell].flame_range)
	for cell: Vector2i in extra:
		ranges[cell] = maxi(ranges.get(cell, 0), extra[cell])
	var power_up_cells: Array[Vector2i] = []
	power_up_cells.assign(_power_ups.keys())
	var result := Explosion.compute(_arena.grid, ranges, triggered, power_up_cells)

	for bomb: Bomb in _bombs.values():
		if bomb.is_moving() and (result.has_flame(bomb.cell) or result.has_flame(bomb.previous_cell)):
			bomb.fuse_left = 0.0

	var flames := PackedInt32Array()
	for cell: Vector2i in result.flames:
		flames.append_array([cell.x, cell.y, result.flames[cell].links])
	var drops := PackedInt32Array()
	for cell: Vector2i in result.destroyed_bricks:
		var kind := PowerUp.roll(_rng)
		if kind != PowerUp.Kind.NONE:
			drops.append_array([cell.x, cell.y, kind])
	var shaken: Array[Vector2i] = []
	var taken: Dictionary[Vector2i, bool] = {}
	for cell: Vector2i in result.hit_trees:
		var spot := _host_banana_spot(cell, result, taken)
		if spot == cell:
			continue
		taken[spot] = true
		shaken.append(cell)
		drops.append_array([spot.x, spot.y, PowerUp.roll(_rng, 1.0)])
		_tree_timers[cell] = Tuning.TREE_REGROW_TIME
	var bomb_ids := PackedInt32Array()
	for cell: Vector2i in result.exploded_bombs:
		var bomb: Bomb = _bombs.get(cell)
		if bomb != null and not bomb.is_moving():
			bomb_ids.append(bomb.id)
		if _mines.has(cell):
			bomb_ids.append(_mines[cell].id)
			_mines.erase(cell)
	_rpc_explosion.rpc(flames, bomb_ids, _pack_cells(result.destroyed_bricks), _pack_cells(shaken),
			_pack_cells(result.destroyed_power_ups), drops)


func _host_triggered_mines() -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	if _mines.is_empty():
		return result
	var occupied: Array[Vector2i] = []
	for player: Player in _players.values():
		if player.alive:
			occupied.append(ArenaGrid.world_to_cell(player.latest_position))
	for mine: Items.Mine in _mines.values():
		var mine_owner: Player = _players.get(mine.owner_id)
		var owner_cell := Items.NO_CELL
		if mine_owner != null and mine_owner.alive:
			owner_cell = ArenaGrid.world_to_cell(mine_owner.latest_position)
		if mine.update(owner_cell, occupied):
			result.append(mine.cell)
			print("[Match] mine triggered owner=%d" % mine.owner_id)
	return result


func _host_try_use_item(peer_id: int, cell: Vector2i, direction: Vector2i) -> void:
	if _phase != Phase.PLAYING and _phase != Phase.ENDING:
		return
	var player: Player = _players.get(peer_id)
	var stats: PlayerStats = _stats.get(peer_id)
	if player == null or not player.alive or stats == null or not stats.has_item():
		return
	if _item_actions.has(peer_id) or absi(direction.x) + absi(direction.y) != 1:
		return
	var known := ArenaGrid.world_to_cell(player.latest_position)
	if absi(known.x - cell.x) + absi(known.y - cell.y) > MAX_BOMB_DISTANCE:
		return
	var kind := stats.item
	if kind == PowerUp.Kind.MINE:
		if not Items.can_bury(_arena.grid, cell, _bombs, _mines, _flames):
			return
		var mine := Items.Mine.new()
		mine.id = _next_bomb_id
		mine.cell = cell
		mine.owner_id = peer_id
		mine.flame_range = stats.flame_range
		_next_bomb_id += 1
		_mines[cell] = mine
		if peer_id == Net.my_id():
			_rpc_mine_buried(mine.id, cell)
		elif not Net.is_bot(peer_id):
			_rpc_mine_buried.rpc_id(peer_id, mine.id, cell)
		print("[Match] mine buried owner=%d" % peer_id)
	else:
		if kind == PowerUp.Kind.PINEAPPLE:
			_rpc_pineapple_thrown.rpc(_next_pineapple_id, peer_id, cell,
					Items.pineapple_landing(_arena.grid, cell, direction), stats.flame_range, _round_time)
			_next_pineapple_id += 1
		# The throw pose is an action too (it does nothing on expiry): no bomb or item meanwhile.
		var action := ItemAction.new()
		action.kind = kind
		action.direction = direction
		action.time_left = _item_action_time(kind)
		_item_actions[peer_id] = action
	stats.use_item()
	print("[Match] item used kind=%d owner=%d" % [kind, peer_id])
	_rpc_item_used.rpc(peer_id, kind, direction, stats.item, stats.item_uses)


func _host_tick_item_actions(delta: float) -> void:
	if _item_actions.is_empty():
		return
	for peer_id: int in _item_actions.keys():
		var action: ItemAction = _item_actions.get(peer_id)
		if action == null:
			continue
		action.time_left -= delta
		if action.time_left > 0.0:
			continue
		_item_actions.erase(peer_id)
		var player: Player = _players.get(peer_id)
		if player == null or not player.alive:
			continue
		var cell := ArenaGrid.world_to_cell(player.latest_position)
		if action.kind == PowerUp.Kind.BANANA:
			_rpc_peel_thrown.rpc(_next_peel_id, peer_id, cell, action.direction)
			_next_peel_id += 1
		elif action.kind == PowerUp.Kind.HAMMER:
			_host_smash(peer_id, Items.hammer_target(cell, action.direction))


func _host_smash(peer_id: int, target: Vector2i) -> void:
	var smash := Items.hammer_smash(_arena.grid, target)
	var drop := PowerUp.roll(_rng) if smash == Items.Smash.BREAK_BRICK else PowerUp.Kind.NONE
	_rpc_hammer_smash.rpc(peer_id, target, smash, drop)
	if smash == Items.Smash.SHAKE_TREE:
		_host_shake_tree(target)
	var bomb: Bomb = _bombs.get(target)
	if bomb != null or _mines.has(target):
		if bomb != null:
			bomb.stop_slide()
			bomb.drifting = false
		_host_explode([target] as Array[Vector2i])
	for victim: int in Items.hammer_victims(target, _alive_positions(peer_id)):
		_rpc_player_died.rpc(victim)


func _host_shake_tree(tree: Vector2i) -> void:
	var spot := _host_banana_spot(tree, Explosion.Result.new(), {})
	if spot == tree:
		return
	_tree_timers[tree] = Tuning.TREE_REGROW_TIME
	_rpc_explosion.rpc(PackedInt32Array(), PackedInt32Array(), PackedInt32Array(), _pack_cells([tree]),
			PackedInt32Array(), PackedInt32Array([spot.x, spot.y, PowerUp.roll(_rng, 1.0)]))


func _host_send_stats(peer_id: int, cell: Vector2i) -> void:
	var stats := _stats[peer_id]
	_rpc_power_up_taken.rpc(cell, peer_id, stats.bomb_capacity, stats.flame_range,
			stats.speed_bonuses, stats.glove, stats.skate, stats.item, stats.item_uses)


func _host_give_dev_item() -> void:
	if DevFlags.has("give-skate"):
		for peer_id: int in _stats:
			_stats[peer_id].apply(PowerUp.Kind.SKATE)
			_host_send_stats(peer_id, Vector2i(-1, -1))
	var name_index := ["banana", "mine", "hammer", "pineapple"].find(DevFlags.get_value("give-item"))
	if name_index < 0:
		return
	var kind: PowerUp.Kind = [PowerUp.Kind.BANANA, PowerUp.Kind.MINE, PowerUp.Kind.HAMMER,
			PowerUp.Kind.PINEAPPLE][name_index]
	for peer_id: int in _stats:
		_stats[peer_id].apply(kind)
		_host_send_stats(peer_id, Vector2i(-1, -1))


func _host_banana_spot(tree: Vector2i, result: Explosion.Result, taken: Dictionary[Vector2i, bool]) -> Vector2i:
	var calm: Array[Vector2i] = []
	var burning: Array[Vector2i] = []
	for direction: Vector2i in Explosion.DIRECTIONS:
		var cell := tree + direction
		if _arena.grid.is_solid(cell) or taken.has(cell):
			continue
		if _bombs.has(cell) and not result.exploded_bombs.has(cell):
			continue
		if _power_ups.has(cell) and not result.destroyed_power_ups.has(cell):
			continue
		if result.has_flame(cell):
			burning.append(cell)
		else:
			calm.append(cell)
	var spots := calm if not calm.is_empty() else burning
	if spots.is_empty():
		return tree
	return spots[_rng.randi_range(0, spots.size() - 1)]


func _host_check_round_end() -> void:
	if _phase != Phase.PLAYING:
		return
	var humans: Array[int] = []
	for peer_id: int in _players:
		if not Net.is_bot(peer_id):
			humans.append(peer_id)
	if Scoring.round_over(_alive_ids(), humans, _round_player_count):
		_phase = Phase.ENDING
		_end_timer = END_DELAY * _pace


func _host_finish_round() -> void:
	var winners := Scoring.round_winners(_alive_ids(), _round_player_count)
	for peer_id: int in winners:
		_scores[peer_id] = _scores.get(peer_id, 0) + 1
	var winner := Scoring.match_winner(_scores, _target_score)
	var match_over := winner != 0
	if not match_over and _started_with_several and Net.players.size() < 2:
		match_over = true
		winner = Net.get_player_ids()[0] if Net.players.size() == 1 else 0
	if match_over:
		winners.clear()
		if winner != 0:
			winners.append(winner)
	_rpc_round_over.rpc(_round, PackedInt32Array(winners), _scores.duplicate(), match_over)
	if match_over:
		_after((BANNER_TIME + 1.0) * _pace, _host_end_match.bind(winner))
	else:
		_after((BANNER_TIME + SCOREBOARD_TIME) * _pace, _host_start_round)


func _host_end_match(winner_id: int) -> void:
	print("[Match] match over winner=%d" % winner_id)
	Net.end_match(_scores, winner_id)


class Pilot:
	extends RefCounted
	var intent := MoveIntent.new()
	var ignored: Array[Vector2i] = []
	var push_cooldown := 0.0
	var busy := 0.0


class ItemAction:
	extends RefCounted
	var kind := PowerUp.Kind.NONE
	var direction := Vector2i.DOWN
	var time_left := 0.0


func _drive_player(peer_id: int, primary: Vector2i, secondary: Vector2i, delta: float) -> Vector2:
	var player: Player = _players.get(peer_id)
	var pilot: Pilot = _pilots.get(peer_id)
	if player == null or pilot == null or not player.alive:
		return Vector2.ZERO if player == null else player.position
	pilot.push_cooldown -= delta
	if pilot.busy > 0.0 or (primary == Vector2i.ZERO and pilot.intent.buffered() == Vector2i.ZERO):
		return player.position
	var distance := _stats_of(peer_id).speed_pixels() * delta
	var moved := pilot.intent.update(player.position, primary, secondary, distance, delta,
			_is_solid, pilot.ignored)
	_place_player(player, pilot, moved, pilot.intent.facing)
	if primary != Vector2i.ZERO:
		_push_if_pressing(peer_id, primary)
	return moved


func _drive_player_straight(peer_id: int, direction: Vector2i, max_distance: float, delta: float) -> void:
	var player: Player = _players.get(peer_id)
	var pilot: Pilot = _pilots.get(peer_id)
	if player == null or pilot == null or not player.alive or direction == Vector2i.ZERO:
		return
	pilot.push_cooldown -= delta
	if pilot.busy > 0.0:
		return
	var distance := minf(_stats_of(peer_id).speed_pixels() * delta, max_distance)
	var moved := Movement.move(player.position, direction, distance, _is_solid, pilot.ignored)
	_place_player(player, pilot, moved, direction)
	_push_if_pressing(peer_id, direction)


func _request_bomb_for(peer_id: int) -> void:
	var player: Player = _players.get(peer_id)
	var pilot: Pilot = _pilots.get(peer_id)
	if player == null or not player.alive or (pilot != null and pilot.busy > 0.0):
		return
	var cell := ArenaGrid.world_to_cell(player.position)
	if _bombs.has(cell) or _count_bombs(peer_id) >= _stats_of(peer_id).bomb_capacity:
		return
	if Net.is_host():
		_host_try_place_bomb(peer_id, cell)
	elif peer_id == Net.my_id():
		_rpc_request_bomb.rpc_id(Net.HOST_ID, _round, cell)


func _use_item_for(peer_id: int) -> void:
	var player: Player = _players.get(peer_id)
	var pilot: Pilot = _pilots.get(peer_id)
	var kind := _stats_of(peer_id).item
	if player == null or pilot == null or not player.alive or pilot.busy > 0.0 or kind == PowerUp.Kind.NONE:
		return
	var cell := ArenaGrid.world_to_cell(player.position)
	var direction := _direction_of(player.facing)
	if Net.is_host():
		_host_try_use_item(peer_id, cell, direction)
	elif peer_id == Net.my_id():
		if kind != PowerUp.Kind.MINE:
			pilot.busy = ITEM_REQUEST_WAIT
		_rpc_request_item.rpc_id(Net.HOST_ID, _round, cell, direction)


func _request_push_for(peer_id: int, direction: Vector2i) -> void:
	var player: Player = _players.get(peer_id)
	var pilot: Pilot = _pilots.get(peer_id)
	if player == null or pilot == null or not player.alive or pilot.push_cooldown > 0.0:
		return
	var cell := ArenaGrid.world_to_cell(player.position) + direction
	pilot.push_cooldown = PUSH_REQUEST_INTERVAL
	if Net.is_host():
		_host_try_push(peer_id, cell, direction)
	elif peer_id == Net.my_id():
		_rpc_request_push.rpc_id(Net.HOST_ID, _round, cell, direction)


func _push_if_pressing(peer_id: int, direction: Vector2i) -> void:
	if not _stats_of(peer_id).glove:
		return
	var player := _players[peer_id]
	var cell := ArenaGrid.world_to_cell(player.position) + direction
	var bomb: Bomb = _bombs.get(cell)
	if bomb == null or bomb.is_moving() or _pilots[peer_id].ignored.has(cell):
		return
	if BombSlide.is_pressing(player.position, direction, cell):
		_request_push_for(peer_id, direction)


func _place_player(player: Player, pilot: Pilot, new_position: Vector2, direction: Vector2i) -> void:
	pilot.ignored = Movement.still_overlapping(new_position, pilot.ignored)
	if new_position.distance_squared_to(player.position) > 0.01:
		player.mark_walking()
	player.set_local_state(new_position, _facing_of(direction))


func _control_local_player(delta: float) -> void:
	var me := _local_player()
	if me == null or not me.alive or _phase == Phase.WAITING or _phase == Phase.ROUND_OVER:
		return
	var can_act := (_phase == Phase.PLAYING or _phase == Phase.ENDING) and not _hud.is_leave_dialog_open()
	var my_id := Net.my_id()
	if can_act and _brains.has(my_id):
		_drive_by_brain(my_id, delta)
	elif can_act:
		var directions := _read_directions()
		_drive_player(my_id, directions[0], directions[1], delta)
		if Input.is_action_just_pressed(&"drop_bomb"):
			if _my_stats().has_item():
				_use_item_for(my_id)
			else:
				_request_bomb_for(my_id)

	_send_cooldown -= delta
	if _send_cooldown <= 0.0:
		_send_cooldown = maxf(_send_cooldown + 1.0 / SEND_RATE, 0.0)
		_rpc_position.rpc(_round, me.position, me.sync_facing(), Time.get_ticks_msec())


func _read_directions() -> Array[Vector2i]:
	for action: StringName in MOVE_ACTIONS:
		if Input.is_action_pressed(action):
			if not _held.has(action):
				_held.append(action)
		else:
			_held.erase(action)
	var primary := Vector2i.ZERO
	var secondary := Vector2i.ZERO
	for index: int in range(_held.size() - 1, -1, -1):
		var direction := MOVE_ACTIONS[_held[index]]
		if primary == Vector2i.ZERO:
			primary = direction
		elif direction.x * primary.x + direction.y * primary.y == 0:
			secondary = direction
			break
	return [primary, secondary]


func _host_drive_bots(delta: float) -> void:
	for peer_id: int in _brains:
		var player: Player = _players.get(peer_id)
		if peer_id != Net.my_id() and player != null and player.alive:
			_drive_by_brain(peer_id, delta)


func _drive_by_brain(peer_id: int, delta: float) -> void:
	var intent := _brains[peer_id].update(_brain_snapshot(peer_id), delta)
	if intent.direction != Vector2i.ZERO:
		_drive_player_straight(peer_id, intent.direction, intent.max_distance, delta)
	else:
		_pilots[peer_id].push_cooldown -= delta
	if intent.use_item:
		_turn_player(peer_id, intent.face)
		_use_item_for(peer_id)
	elif intent.drop_bomb and not _stats_of(peer_id).has_item():
		_request_bomb_for(peer_id)
	if intent.push_direction != Vector2i.ZERO:
		_request_push_for(peer_id, intent.push_direction)


func _turn_player(peer_id: int, direction: Vector2i) -> void:
	var pilot: Pilot = _pilots.get(peer_id)
	if direction == Vector2i.ZERO or pilot == null or pilot.busy > 0.0:
		return
	var player := _players[peer_id]
	_place_player(player, pilot, player.position, direction)


func _brain_snapshot(peer_id: int) -> BotBrain.Snapshot:
	var shared := _shared_snapshot()
	var snap := BotBrain.Snapshot.new()
	var stats := _stats_of(peer_id)
	snap.grid = shared.grid
	snap.bombs = shared.bombs
	snap.flames = shared.flames
	snap.power_ups = shared.power_ups
	snap.pineapples = shared.pineapples
	snap.closing = shared.closing
	snap.hurry = shared.hurry
	snap.me_id = peer_id
	snap.position = _players[peer_id].position
	snap.speed = stats.speed()
	snap.bombs_left = stats.bomb_capacity - _count_bombs(peer_id)
	snap.flame_range = stats.flame_range
	snap.can_push = stats.glove
	snap.item = stats.item
	snap.item_uses = stats.item_uses
	snap.confused = stats.is_confused()
	snap.frozen_left = _pilots[peer_id].busy if _pilots.has(peer_id) else 0.0
	for other_id: int in _players:
		var other := _players[other_id]
		if other_id != peer_id and other.alive:
			snap.add_enemy(other_id, other.latest_position, _direction_of(other.facing),
					_stats_of(other_id).item)
	var my_cell := ArenaGrid.world_to_cell(snap.position)
	if Net.is_host():
		for mine: Items.Mine in _mines.values():
			if mine.owner_id == peer_id:
				snap.add_mine(mine.cell, mine.flame_range, mine.armed)
	elif peer_id == Net.my_id():
		for marker: Sprite2D in _mine_markers.values():
			var cell := ArenaGrid.world_to_cell(marker.position)
			snap.add_mine(cell, stats.flame_range, cell != my_cell)
	return snap


# The part of a snapshot every bot sees alike, built once per physics frame. The brain only reads it.
func _shared_snapshot() -> BotBrain.Snapshot:
	var frame := Engine.get_physics_frames()
	if _shared != null and _shared_frame == frame:
		return _shared
	_shared_frame = frame
	var snap := BotBrain.Snapshot.new()
	snap.grid = _arena.grid
	snap.flames = _flames.duplicate()
	for cell: Vector2i in _power_ups:
		snap.power_ups[cell] = _power_ups[cell].kind
	for bomb: Bomb in _bombs.values():
		# Clients do not count fuses; the bomb's age gives the same value.
		var left := bomb.fuse_left if Net.is_host() else Bomb.FUSE_TIME - bomb.age()
		var cell := bomb.slide_end if bomb.sliding else bomb.cell
		var drift_left := 0.0
		if bomb.drifting:
			drift_left = bomb.position.distance_to(ArenaGrid.cell_to_world(bomb.cell)) / Conveyor.SPEED_PIXELS
		snap.add_bomb(bomb.id, cell, bomb.flame_range, maxf(left, 0.0), bomb.owner_id, drift_left)
	for pineapple: Items.Pineapple in _pineapples.values():
		snap.add_pineapple(pineapple.landing, pineapple.flame_range, pineapple.time_left)
	if _round_time >= _sudden_death_at - BotBrain.CLOSING_HORIZON:
		snap.hurry = _round_time >= _sudden_death_at
		for index: int in range(_closed, _closing_order.size()):
			snap.closing[_closing_order[index]] = SuddenDeath.land_time(index, _sudden_death_at) - _round_time
	_shared = snap
	return snap


func _host_send_bot_states(delta: float) -> void:
	_bot_send_cooldown -= delta
	if _bot_send_cooldown > 0.0:
		return
	_bot_send_cooldown = maxf(_bot_send_cooldown + 1.0 / SEND_RATE, 0.0)
	var ids := PackedInt32Array()
	var positions := PackedVector2Array()
	var facings := PackedInt32Array()
	for peer_id: int in _players:
		var player := _players[peer_id]
		if Net.is_bot(peer_id) and player.alive:
			ids.append(peer_id)
			positions.append(player.position)
			facings.append(player.sync_facing())
	if not ids.is_empty():
		_rpc_bot_states.rpc(_round, ids, positions, facings, Time.get_ticks_msec())


func _advance_moving_bombs(delta: float) -> void:
	var to_explode: Array[Vector2i] = []
	for bomb: Bomb in _bombs.values():
		if bomb.drifting:
			var centre := ArenaGrid.cell_to_world(bomb.cell)
			bomb.position = bomb.position.move_toward(centre, Conveyor.SPEED_PIXELS * delta)
			if bomb.position == centre:
				bomb.drifting = false
				if Net.is_host() and _flames.has(bomb.cell):
					bomb.fuse_left = 0.0
			continue
		var budget := BombSlide.SPEED_PIXELS * delta
		while bomb.sliding and budget > 0.0:
			var target := ArenaGrid.cell_to_world(bomb.cell)
			var gap := bomb.position.distance_to(target)
			if gap > budget:
				bomb.position = bomb.position.move_toward(target, budget)
				break
			bomb.position = target
			budget -= gap
			if not _on_bomb_centre(bomb, to_explode):
				break
	if not to_explode.is_empty():
		_host_explode(to_explode)


func _on_bomb_centre(bomb: Bomb, to_explode: Array[Vector2i]) -> bool:
	if Net.is_host() and (bomb.fuse_left <= 0.0 or _flames.has(bomb.cell)):
		bomb.stop_slide()
		to_explode.append(bomb.cell)
		return false
	if bomb.cell == bomb.slide_end:
		_land_bomb(bomb)
		return false
	var next := bomb.cell + bomb.slide_direction
	if Net.is_host():
		if _host_slide_blocked(next):
			_land_bomb(bomb)
			_rpc_bomb_stopped.rpc(bomb.id, bomb.cell)
			return false
	elif _bombs.has(next) or _arena.grid.is_solid(next):
		return false
	_move_bomb_key(bomb, next)
	return true


func _move_bomb_key(bomb: Bomb, cell: Vector2i) -> void:
	if bomb.cell == cell:
		return
	if _bombs.get(bomb.cell) == bomb:
		_bombs.erase(bomb.cell)
	for pilot: Pilot in _pilots.values():
		pilot.ignored.erase(bomb.cell)
	bomb.previous_cell = bomb.cell
	bomb.cell = cell
	_bombs[cell] = bomb
	_let_pilots_off(cell)


func _let_pilots_off(cell: Vector2i) -> void:
	for peer_id: int in _pilots:
		var pilot := _pilots[peer_id]
		var player: Player = _players.get(peer_id)
		if player != null and Movement.overlapping_cells(player.position).has(cell) \
				and not pilot.ignored.has(cell):
			pilot.ignored.append(cell)


func _drift_pilots(delta: float) -> void:
	if not _has_water:
		return
	for peer_id: int in _pilots:
		var player: Player = _players.get(peer_id)
		if player == null or not player.alive:
			continue
		var pilot := _pilots[peer_id]
		var drifted := Conveyor.drift(_arena.grid, player.position, delta, _is_solid, pilot.ignored)
		if drifted != player.position:
			pilot.ignored = Movement.still_overlapping(drifted, pilot.ignored)
			player.set_local_state(drifted, player.facing)


func _host_drift_items() -> void:
	if not _has_water:
		return
	var is_bomb := _bombs.has
	for bomb: Bomb in _bombs.values():
		if bomb.is_moving() or bomb.fuse_left <= 0.0 or not _arena.grid.is_water(bomb.cell):
			continue
		var next := Conveyor.next_cell(_arena.grid, bomb.cell, is_bomb)
		if next != bomb.cell:
			_rpc_bomb_drift.rpc(bomb.id, bomb.cell, next)
	var is_item := _power_ups.has
	for item: PowerUpItem in _power_ups.values():
		if item.is_drifting() or not _arena.grid.is_water(item.cell):
			continue
		var next := Conveyor.next_cell(_arena.grid, item.cell, is_item)
		if next != item.cell:
			_rpc_power_up_drift.rpc(item.cell, next)


func _advance_peels(delta: float) -> void:
	for peel: BananaPeel in _peels.values():
		if not peel.flying:
			continue
		var targets: Dictionary[int, Vector2] = {}
		if Net.is_host():
			targets = _alive_positions(peel.owner_id)
		var hit := Items.trace_peel(_arena.grid, peel.position, peel.direction,
				Items.PEEL_SPEED_PIXELS * delta, _bombs, targets, peel.start_cell)
		peel.position += Vector2(peel.direction) * hit.travelled
		if not hit.is_over():
			continue
		if Net.is_host():
			_rpc_peel_ended.rpc(peel.id, peel.position, hit.victim)
		else:
			_peels.erase(peel.id)
			peel.land(peel.position)


func _advance_pineapples(delta: float) -> void:
	for pineapple: Items.Pineapple in _pineapples.values():
		pineapple.time_left -= delta
		if pineapple.time_left > 0.0:
			continue
		_pineapples.erase(pineapple.id)
		var origin: Vector2i = _pineapple_origins.get(pineapple.id, pineapple.landing)
		_pineapple_origins.erase(pineapple.id)
		if Net.is_host():
			var landing := pineapple.landing
			if _arena.grid.is_solid(landing):
				# Sudden death closed the cell in flight: land as near the thrower as at the throw.
				var direction := Vector2i(signi(landing.x - origin.x), signi(landing.y - origin.y))
				landing = Items.pineapple_landing(_arena.grid, origin, direction)
			print("[Match] pineapple exploded owner=%d landing=%s" % [pineapple.owner_id, landing])
			_host_explode([landing] as Array[Vector2i], {landing: pineapple.flame_range})


func _update_aim() -> void:
	var me := _local_player()
	if me == null or not me.alive or (_phase != Phase.PLAYING and _phase != Phase.ENDING) \
			or _my_stats().item != PowerUp.Kind.PINEAPPLE:
		_aim.hide()
		return
	var cell := ArenaGrid.world_to_cell(me.position)
	_aim.aim(me.position, Items.pineapple_landing(_arena.grid, cell, _direction_of(me.facing)))


func _tick_item_timers(delta: float) -> void:
	for peer_id: int in _stats:
		var stats := _stats[peer_id]
		if stats.confused_left > 0.0:
			stats.confused_left = maxf(stats.confused_left - delta, 0.0)
			if not stats.is_confused() and _players.has(peer_id):
				_players[peer_id].set_confused(false)
	for pilot: Pilot in _pilots.values():
		pilot.busy = maxf(pilot.busy - delta, 0.0)


func _stop_items() -> void:
	for peer_id: int in _players:
		_players[peer_id].stop_item_action()
		_players[peer_id].set_confused(false)
		_stats_of(peer_id).confused_left = 0.0
	for pilot: Pilot in _pilots.values():
		pilot.busy = 0.0
	for peel: BananaPeel in _peels.values():
		peel.land(peel.position)
	_peels.clear()
	for flying: FlyingPineapple in _pineapple_layer.get_children():
		flying.cancel()
	_pineapples.clear()
	_pineapple_origins.clear()
	_item_actions.clear()


func _set_held_item(peer_id: int, item: int, uses: int) -> void:
	var kind := item as PowerUp.Kind if PowerUp.is_item(item as PowerUp.Kind) else PowerUp.Kind.NONE
	if _stats.has(peer_id):
		_stats[peer_id].item = kind
		_stats[peer_id].item_uses = uses if kind != PowerUp.Kind.NONE else 0
	if _players.has(peer_id):
		_players[peer_id].set_held_item(kind, uses)
	if peer_id == Net.my_id():
		_hud.set_local_stats(_my_stats())


static func _item_action_time(kind: PowerUp.Kind) -> float:
	match kind:
		PowerUp.Kind.BANANA:
			return Tuning.EAT_TIME
		PowerUp.Kind.HAMMER:
			return Tuning.HAMMER_WINDUP
		PowerUp.Kind.PINEAPPLE:
			return Tuning.THROW_TIME
	return 0.0


func _find_bomb(bomb_id: int) -> Bomb:
	for bomb: Bomb in _bombs.values():
		if bomb.id == bomb_id:
			return bomb
	return null


func _show_count(value: int) -> void:
	if _phase == Phase.COUNTDOWN:
		_hud.show_big_text(str(value), 140)
		Audio.play("countdown_beep", 0.0)


func _show_scoreboard() -> void:
	_hud.show_scoreboard(Net.get_player_ids(), _scores)


func _land_bomb(bomb: Bomb) -> void:
	bomb.stop_slide()
	Audio.play("bomb_stop", 0.06, _pan_at(bomb.position))


func _play_explosion(flames: PackedInt32Array, bricks: Array[Vector2i], burned: Array[Vector2i],
		shaken: bool) -> void:
	if flames.size() >= 3:
		var total := 0.0
		for index: int in range(0, flames.size() - 2, 3):
			total += flames[index]
		var centre_x := total / floorf(flames.size() / 3.0) + 0.5
		Audio.play("explosion", 0.07, Audio.pan_for(centre_x / ArenaGrid.WIDTH))
		if not burned.is_empty():
			Audio.play("powerup_burn", 0.06, _pan_at(ArenaGrid.cell_to_world(burned[0])))
	if not bricks.is_empty():
		Audio.play("brick_break", 0.06, _pan_at(ArenaGrid.cell_to_world(bricks[0])))
	if shaken:
		Audio.play("tree_shake", 0.05)


func _tick_timer(seconds_left: float) -> void:
	var whole := ceili(seconds_left)
	if _phase == Phase.PLAYING and whole > 0 and whole <= Tuning.TIMER_ALERT and whole != _last_tick:
		Audio.play("timer_tick", 0.0, 0.0, 1.08 if whole <= 3 else 1.0)
	_last_tick = whole


func _pan_at(world_position: Vector2) -> float:
	return Audio.pan_for(world_position.x / Arena.PIXEL_SIZE.x)


func _spawn_power_up(cell: Vector2i, kind: PowerUp.Kind) -> void:
	if kind == PowerUp.Kind.NONE or _power_ups.has(cell):
		return
	var item := POWER_UP_SCENE.instantiate() as PowerUpItem
	_power_up_layer.add_child(item)
	item.setup(cell, kind)
	_power_ups[cell] = item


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
	if _players.has(peer_id):
		_players[peer_id].queue_free()
		_players.erase(peer_id)
	_stats.erase(peer_id)
	_scores.erase(peer_id)
	_item_actions.erase(peer_id)
	_hud.remove_player(peer_id)
	if not Net.is_host():
		return
	_ready_peers.erase(peer_id)
	if _phase == Phase.WAITING:
		_host_check_ready()
	else:
		_host_check_round_end()


func _clear_round() -> void:
	for layer: Node2D in [_power_up_layer, _mine_layer, _bomb_layer, _flame_layer, _player_layer, _peel_layer,
			_pineapple_layer]:
		for child: Node in layer.get_children():
			child.queue_free()
	_players.clear()
	_stats.clear()
	_bombs.clear()
	_power_ups.clear()
	_flames.clear()
	_tree_timers.clear()
	_mines.clear()
	_mine_markers.clear()
	_peels.clear()
	_pineapples.clear()
	_pineapple_origins.clear()
	_item_actions.clear()
	_pilots.clear()
	_brains.clear()
	_shared = null
	_held.clear()
	_round_time = 0.0
	_closed = 0
	_hurried = false
	_last_tick = 0


func _after(seconds: float, callback: Callable) -> void:
	get_tree().create_timer(seconds).timeout.connect(_run_if_same_round.bind(_round, callback))


func _run_if_same_round(round_number: int, callback: Callable) -> void:
	if round_number == _round:
		callback.call()


func _sender_is_player(sender: int) -> bool:
	return _players.has(sender)


func _local_player() -> Player:
	return _players.get(Net.my_id())


func _my_stats() -> PlayerStats:
	return _stats_of(Net.my_id())


func _stats_of(peer_id: int) -> PlayerStats:
	var stats: PlayerStats = _stats.get(peer_id)
	return stats if stats != null else PlayerStats.new()


func _alive_ids() -> Array[int]:
	var result: Array[int] = []
	for peer_id: int in _players:
		if _players[peer_id].alive:
			result.append(peer_id)
	return result


func _alive_positions(except_id: int) -> Dictionary[int, Vector2]:
	var result: Dictionary[int, Vector2] = {}
	for peer_id: int in _players:
		if peer_id != except_id and _players[peer_id].alive:
			result[peer_id] = _players[peer_id].latest_position
	return result


func _count_bombs(peer_id: int) -> int:
	var total := 0
	for cell: Vector2i in _bombs:
		if _bombs[cell].owner_id == peer_id:
			total += 1
	return total


static func _facing_of(direction: Vector2i) -> Player.Facing:
	match direction:
		Vector2i.UP:
			return Player.Facing.UP
		Vector2i.LEFT:
			return Player.Facing.LEFT
		Vector2i.RIGHT:
			return Player.Facing.RIGHT
	return Player.Facing.DOWN


static func _direction_of(facing: Player.Facing) -> Vector2i:
	return Player.DIRECTIONS[facing]


static func _pack_cells(cells: Array[Vector2i]) -> PackedInt32Array:
	var data := PackedInt32Array()
	for cell: Vector2i in cells:
		data.append_array([cell.x, cell.y])
	return data


static func _unpack_cells(data: PackedInt32Array) -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for index: int in range(0, data.size() - 1, 2):
		cells.append(Vector2i(data[index], data[index + 1]))
	return cells
