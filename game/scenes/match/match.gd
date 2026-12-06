extends Control
## The match: round flow, the network protocol, local player control and HUD wiring.
##
## Authority (see docs/design-v1.md): each peer moves its own player and streams its
## position; the host decides everything else (arena, bombs, explosions, power-ups,
## stats, deaths, scores, rounds) and tells every peer with the RPCs below. All RPCs
## live in this script; the node is at /root/Main/Screen/Match on every peer.
##
## Round flow: clients report ready -> host sends the arena (start round) -> 3-2-1
## countdown -> host sends GO -> play -> when at most one player is left alive, the
## host waits [constant END_DELAY] s, sends the round result -> banner, scoreboard ->
## next round, or [method Net.end_match] when someone reached the target score.

enum Phase { WAITING, COUNTDOWN, PLAYING, ENDING, ROUND_OVER }

const PLAYER_SCENE := preload("res://scenes/match/player.tscn")
const BOMB_SCENE := preload("res://scenes/match/bomb.tscn")
const FLAME_SCENE := preload("res://scenes/match/flame.tscn")
const POWER_UP_SCENE := preload("res://scenes/match/power_up.tscn")

const DEFAULT_TARGET_SCORE := 3
## Host: longest wait for clients to load the match before starting anyway.
const READY_TIMEOUT := 3.0
const COUNTDOWN_TIME := 3.0
## Delay between the last death and the round result, so the blast is seen.
const END_DELAY := 1.0
const BANNER_TIME := 1.6
const SCOREBOARD_TIME := 3.0
## Position updates per second sent by each peer for its own player.
const SEND_RATE := 30.0
## Bomb requests further than this (in cells) from the player's last known cell are refused.
const MAX_BOMB_DISTANCE := 1
const MOVE_ACTIONS: Dictionary[StringName, Vector2i] = {
	&"move_up": Vector2i.UP,
	&"move_down": Vector2i.DOWN,
	&"move_left": Vector2i.LEFT,
	&"move_right": Vector2i.RIGHT,
}
## Part of the arena shown on screen (world units): the inner cells plus half of
## the indestructible border ring on every side.
const VIEW_RECT := Rect2(Vector2.ONE * ArenaGrid.CELL_SIZE / 2.0,
		Arena.PIXEL_SIZE - Vector2.ONE * ArenaGrid.CELL_SIZE)
## HUD layout, in design pixels: smallest panel width beside the arena (side mode),
## panel height above and below it (top mode, narrow screens), gap around panels.
const SIDE_GUTTER := 172.0
const TOP_GUTTER := 96.0
const MARGIN := 8.0
## Vibration when the local player's bomb is placed (phones only), in ms.
const BOMB_VIBRATION_MS := 30

var _phase := Phase.WAITING
var _round := 0
var _target_score := DEFAULT_TARGET_SCORE
## peer id -> points. Owned by the host, mirrored to clients.
var _scores: Dictionary[int, int] = {}
var _players: Dictionary[int, Player] = {}
## Owned by the host, mirrored to clients (speed, HUD, bot).
var _stats: Dictionary[int, PlayerStats] = {}
var _bombs: Dictionary[Vector2i, Bomb] = {}
var _power_ups: Dictionary[Vector2i, PowerUpItem] = {}
## Burning cell -> seconds left. The host kills players standing in these.
var _flames: Dictionary[Vector2i, float] = {}
var _is_solid: Callable

# Local player.
## Own-bomb protocol of Movement: solid cells the local player may still overlap.
var _ignored: Array[Vector2i] = []
## Held move actions, most recently pressed last.
var _held: Array[StringName] = []
var _intent := MoveIntent.new()
var _send_cooldown := 0.0
var _bot: Bot

## Dev flag --fast-rounds: countdown, banners and scoreboard are shorter (tests).
var _pace := 1.0

# Host only.
var _rng := RandomNumberGenerator.new()
var _ready_peers: Dictionary[int, bool] = {}
var _end_timer := 0.0
var _round_player_count := 0
var _started_with_several := false

@onready var _view: Control = $View
@onready var _world: Node2D = $View/World
@onready var _arena: Arena = $View/World/Arena
@onready var _power_up_layer: Node2D = $View/World/PowerUps
@onready var _bomb_layer: Node2D = $View/World/Bombs
@onready var _flame_layer: Node2D = $View/World/Flames
@onready var _player_layer: Node2D = $View/World/Players
@onready var _hud: Hud = $Hud


func _ready() -> void:
	resized.connect(_layout)
	_layout.call_deferred()
	_hud.leave_confirmed.connect(Net.leave)
	Net.player_left.connect(_on_player_left)
	_is_solid = Movement.solid_check(_arena.grid, _bombs)
	if DevFlags.has("bot"):
		_bot = Bot.new()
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
	for cell: Vector2i in _flames.keys():
		_flames[cell] -= delta
		if _flames[cell] <= 0.0:
			_flames.erase(cell)
	_control_local_player(delta)
	if Net.is_host() and (_phase == Phase.PLAYING or _phase == Phase.ENDING):
		_host_tick(delta)


# --- RPCs ----------------------------------------------------------------------
# Host -> everyone RPCs are "authority" + "call_local": the host runs them too.
# Client -> host RPCs are "any_peer" and checked with _sender_is_player().

## Client -> host, reliable. The match scene is loaded; the host starts the first
## round when every player is ready (or after READY_TIMEOUT).
@rpc("any_peer", "call_remote", "reliable")
func _rpc_client_ready() -> void:
	var sender := multiplayer.get_remote_sender_id()
	if not Net.is_host() or not Net.players.has(sender):
		return
	_ready_peers[sender] = true
	_host_check_ready()


## Host -> all, reliable. New round: arena cells (ArenaGrid.to_array), scores
## (peer id -> points) and the target score. Every player respawns with base stats.
@rpc("authority", "call_local", "reliable")
func _rpc_start_round(round_number: int, grid_data: PackedByteArray, scores: Dictionary,
		target_score: int) -> void:
	var grid := ArenaGrid.from_array(grid_data)
	if grid == null:
		push_error("[Match] invalid arena data")
		return
	_round = round_number
	_target_score = target_score
	_scores.assign(scores)
	_clear_round()
	_arena.build(grid)
	_is_solid = Movement.solid_check(grid, _bombs)
	print("[Match] round %d grid hash=%s" % [_round, grid_data.hex_encode().md5_text().left(12)])

	var ids := Net.get_player_ids()
	var spawns := ArenaGrid.spawn_cells()
	for peer_id: int in ids:
		var color_index := Net.get_color_index(peer_id)
		var player := PLAYER_SCENE.instantiate() as Player
		_player_layer.add_child(player)
		player.setup(peer_id, color_index, ArenaGrid.cell_to_world(spawns[color_index % spawns.size()]),
				peer_id == Net.my_id())
		_players[peer_id] = player
		_stats[peer_id] = PlayerStats.new()
	_round_player_count = ids.size()

	_hud.set_players(ids, Net.my_id(), _target_score)
	_hud.set_scores(_scores)
	_hud.set_round(_round)
	_hud.set_local_stats(_my_stats())
	_hud.hide_overlays()
	_hud.set_controls_active(true)
	_phase = Phase.COUNTDOWN
	_show_count(3)
	_after(COUNTDOWN_TIME * _pace / 3.0, _show_count.bind(2))
	_after(COUNTDOWN_TIME * _pace * 2.0 / 3.0, _show_count.bind(1))
	if Net.is_host():
		_after(COUNTDOWN_TIME * _pace, _host_go)


## Host -> all, reliable. Countdown over: players may move and drop bombs.
@rpc("authority", "call_local", "reliable")
func _rpc_go(round_number: int) -> void:
	if round_number != _round:
		return
	_phase = Phase.PLAYING
	_hud.show_big_text("GO!", 140, 0.35)
	if Net.is_host():
		_host_check_round_end()


## Any peer -> all others, unreliable ordered, ~30 Hz. The sender's own player:
## position, facing (Player.Facing) and the sender's clock in ms (for interpolation).
## Only ever moves the sender's own player.
@rpc("any_peer", "call_remote", "unreliable_ordered")
func _rpc_position(round_number: int, player_position: Vector2, facing: int, time_ms: int) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if round_number != _round or not _players.has(sender) or sender == Net.my_id():
		return
	var player := _players[sender]
	if player.alive:
		player.push_snapshot(player_position, facing, float(time_ms))


## Client -> host, reliable. Asks to drop a bomb on [param cell]. The host checks it.
@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_bomb(round_number: int, cell: Vector2i) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if Net.is_host() and round_number == _round and _sender_is_player(sender):
		_host_try_place_bomb(sender, cell)


## Host -> all, reliable. A bomb appears on [param cell], owned by [param owner_id],
## with the owner's flame range at drop time.
@rpc("authority", "call_local", "reliable")
func _rpc_bomb_placed(cell: Vector2i, owner_id: int, flame_range: int) -> void:
	if _bombs.has(cell):
		return
	var bomb := BOMB_SCENE.instantiate() as Bomb
	_bomb_layer.add_child(bomb)
	bomb.setup(cell, owner_id, flame_range)
	_bombs[cell] = bomb
	# Own-bomb protocol: the local player may walk off a bomb it overlaps.
	var me := _local_player()
	if me != null and Movement.overlapping_cells(me.position).has(cell) and not _ignored.has(cell):
		_ignored.append(cell)
	if owner_id == Net.my_id() and OS.has_feature("mobile"):
		Input.vibrate_handheld(BOMB_VIBRATION_MS)
	if Net.is_host():
		print("[Match] bomb placed cell=%s owner=%d" % [cell, owner_id])


## Host -> all, reliable. One whole explosion chain, already applied by the host:
## [param flames] = 6 ints per burning cell (x, y, Explosion.Piece, direction x,
## direction y, links); [param bombs], [param bricks], [param lost_power_ups] = x, y
## pairs of exploded bombs, destroyed bricks and burnt power-ups;
## [param new_power_ups] = x, y, PowerUp.Kind triples dropped by the bricks.
@rpc("authority", "call_local", "reliable")
func _rpc_explosion(flames: PackedInt32Array, bombs: PackedInt32Array, bricks: PackedInt32Array,
		lost_power_ups: PackedInt32Array, new_power_ups: PackedInt32Array) -> void:
	for cell: Vector2i in _unpack_cells(bombs):
		if _bombs.has(cell):
			_bombs[cell].queue_free()
			_bombs.erase(cell)
	for cell: Vector2i in _unpack_cells(lost_power_ups):
		if _power_ups.has(cell):
			_power_ups[cell].queue_free()
			_power_ups.erase(cell)
	var brick_cells := _unpack_cells(bricks)
	for cell: Vector2i in brick_cells:
		_arena.destroy_brick(cell)
	for index: int in range(0, flames.size() - 5, 6):
		var cell := Vector2i(flames[index], flames[index + 1])
		var flame := FLAME_SCENE.instantiate() as FlameCell
		flame.position = ArenaGrid.cell_to_world(cell)
		_flame_layer.add_child(flame)
		flame.setup(flames[index + 2] as Explosion.Piece, Vector2i(flames[index + 3], flames[index + 4]))
		_flames[cell] = FlameCell.LIFETIME
	for index: int in range(0, new_power_ups.size() - 2, 3):
		_spawn_power_up(Vector2i(new_power_ups[index], new_power_ups[index + 1]),
				new_power_ups[index + 2] as PowerUp.Kind)
	if Net.is_host():
		print("[Match] explosion bombs=%d flames=%d bricks=%d" % [bombs.size() / 2, flames.size() / 6,
				brick_cells.size()])


## Host -> all, reliable. [param peer_id] picked up the power-up on [param cell];
## the player's new stats follow.
@rpc("authority", "call_local", "reliable")
func _rpc_power_up_taken(cell: Vector2i, peer_id: int, bomb_capacity: int, flame_range: int,
		speed_bonuses: int) -> void:
	if _power_ups.has(cell):
		_power_ups[cell].take()
		_power_ups.erase(cell)
	if _stats.has(peer_id):
		var stats := _stats[peer_id]
		stats.bomb_capacity = bomb_capacity
		stats.flame_range = flame_range
		stats.speed_bonuses = speed_bonuses
	if peer_id == Net.my_id():
		_hud.set_local_stats(_my_stats())


## Host -> all, reliable. [param peer_id] was caught by a flame.
@rpc("authority", "call_local", "reliable")
func _rpc_player_died(peer_id: int) -> void:
	if not _players.has(peer_id):
		return
	_players[peer_id].die()
	_hud.set_alive(peer_id, false)
	if peer_id == Net.my_id():
		_hud.set_controls_active(false)
	print("[Match] player %d died" % peer_id)
	if Net.is_host():
		_host_check_round_end()


## Host -> all, reliable. Round result: winner (0 = draw), new scores, and whether
## the match is over (the host then calls Net.end_match shortly after).
@rpc("authority", "call_local", "reliable")
func _rpc_round_over(round_number: int, winner_id: int, scores: Dictionary, match_over: bool) -> void:
	if round_number != _round:
		return
	_phase = Phase.ROUND_OVER
	_hud.set_controls_active(false)
	_scores.assign(scores)
	_hud.set_scores(_scores)
	var text := "Draw!"
	if winner_id != 0:
		var what := "match" if match_over else "round"
		text = "%s wins the %s!" % [Net.get_player_name(winner_id), what]
	_hud.show_big_text(text, 52, 0.0, true)
	print("[Match] round %d over winner=%d scores=%s" % [_round, winner_id, _scores])
	if not match_over:
		_after(BANNER_TIME * _pace, _show_scoreboard)


# --- Host logic ------------------------------------------------------------------

func _host_check_ready() -> void:
	for peer_id: int in Net.players:
		if not _ready_peers.has(peer_id):
			return
	_host_start_first_round()


func _host_start_first_round() -> void:
	if _phase == Phase.WAITING and _round == 0 and is_inside_tree():
		_host_start_round()


func _host_start_round() -> void:
	var grid := ArenaGrid.generate(_rng)
	_rpc_start_round.rpc(_round + 1, grid.to_array(), _scores.duplicate(), _target_score)


func _host_go() -> void:
	_rpc_go.rpc(_round)


## Fuses, deaths and pickups, every physics frame while the round runs.
func _host_tick(delta: float) -> void:
	var expired: Array[Vector2i] = []
	for cell: Vector2i in _bombs:
		var bomb := _bombs[cell]
		bomb.fuse_left -= delta
		if bomb.fuse_left <= 0.0:
			expired.append(cell)
	if not expired.is_empty():
		_host_explode(expired)

	for peer_id: int in _players.keys():
		var player := _players[peer_id]
		if not player.alive:
			continue
		var cell := ArenaGrid.world_to_cell(player.latest_position)
		if _flames.has(cell):
			_rpc_player_died.rpc(peer_id)
		elif _power_ups.has(cell):
			var stats := _stats[peer_id]
			stats.apply(_power_ups[cell].kind)
			_rpc_power_up_taken.rpc(cell, peer_id, stats.bomb_capacity, stats.flame_range,
					stats.speed_bonuses)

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
	if _bombs.has(cell) or _arena.grid.is_solid(cell) or _flames.has(cell):
		return
	if _count_bombs(peer_id) >= _stats[peer_id].bomb_capacity:
		return
	var known := ArenaGrid.world_to_cell(player.latest_position)
	if absi(known.x - cell.x) + absi(known.y - cell.y) > MAX_BOMB_DISTANCE:
		return
	_rpc_bomb_placed.rpc(cell, peer_id, _stats[peer_id].flame_range)


func _host_explode(triggered: Array[Vector2i]) -> void:
	var ranges: Dictionary[Vector2i, int] = {}
	for cell: Vector2i in _bombs:
		ranges[cell] = _bombs[cell].flame_range
	var power_up_cells: Array[Vector2i] = []
	power_up_cells.assign(_power_ups.keys())
	var result := Explosion.compute(_arena.grid, ranges, triggered, power_up_cells)

	var flames := PackedInt32Array()
	for cell: Vector2i in result.flames:
		var flame := result.flames[cell]
		flames.append_array([cell.x, cell.y, flame.piece, flame.direction.x, flame.direction.y,
				flame.links])
	var drops := PackedInt32Array()
	for cell: Vector2i in result.destroyed_bricks:
		var kind := PowerUp.roll(_rng)
		if kind != PowerUp.Kind.NONE:
			drops.append_array([cell.x, cell.y, kind])
	_rpc_explosion.rpc(flames, _pack_cells(result.exploded_bombs), _pack_cells(result.destroyed_bricks),
			_pack_cells(result.destroyed_power_ups), drops)


func _host_check_round_end() -> void:
	if _phase != Phase.PLAYING:
		return
	var limit := 1 if _round_player_count > 1 else 0
	if _alive_ids().size() <= limit:
		_phase = Phase.ENDING
		_end_timer = END_DELAY * _pace


func _host_finish_round() -> void:
	var alive := _alive_ids()
	var winner := alive[0] if alive.size() == 1 and _round_player_count > 1 else 0
	if winner != 0:
		_scores[winner] = _scores.get(winner, 0) + 1
	var match_over := winner != 0 and _scores[winner] >= _target_score
	if not match_over and _started_with_several and Net.players.size() < 2:
		# Everyone else left: the last player wins.
		match_over = true
		winner = Net.get_player_ids()[0] if Net.players.size() == 1 else 0
	_rpc_round_over.rpc(_round, winner, _scores.duplicate(), match_over)
	if match_over:
		_after((BANNER_TIME + 1.0) * _pace, _host_end_match.bind(winner))
	else:
		_after((BANNER_TIME + SCOREBOARD_TIME) * _pace, _host_start_round)


func _host_end_match(winner_id: int) -> void:
	print("[Match] match over winner=%d" % winner_id)
	Net.end_match(_scores, winner_id)


# --- Local player ----------------------------------------------------------------

func _control_local_player(delta: float) -> void:
	var me := _local_player()
	if me == null or not me.alive or _phase == Phase.WAITING or _phase == Phase.ROUND_OVER:
		return
	var can_act := (_phase == Phase.PLAYING or _phase == Phase.ENDING) and not _hud.is_leave_dialog_open()
	var distance := _my_stats().speed_pixels() * delta
	var drop := false
	if can_act and _bot != null:
		# The bot steers cell by cell itself: plain moves, no intent.
		_update_bot(delta, me)
		drop = _bot.wants_bomb
		if _bot.direction != Vector2i.ZERO:
			var moved := Movement.move(me.position, _bot.direction, minf(distance, _bot.step_limit),
					_is_solid, _ignored)
			_apply_local_move(me, moved, _bot.direction)
	elif can_act:
		var directions := _read_directions()
		drop = Input.is_action_just_pressed(&"drop_bomb")
		if directions[0] != Vector2i.ZERO or _intent.buffered() != Vector2i.ZERO:
			var moved := _intent.update(me.position, directions[0], directions[1], distance, delta,
					_is_solid, _ignored)
			_apply_local_move(me, moved, _intent.facing)
	if drop:
		_request_bomb(ArenaGrid.world_to_cell(me.position))

	_send_cooldown -= delta
	if _send_cooldown <= 0.0:
		_send_cooldown += 1.0 / SEND_RATE
		_rpc_position.rpc(_round, me.position, me.facing, Time.get_ticks_msec())


func _apply_local_move(me: Player, new_position: Vector2, direction: Vector2i) -> void:
	_ignored = Movement.still_overlapping(new_position, _ignored)
	me.set_local_state(new_position, _facing_of(direction))


## [primary, secondary]: the most recently pressed move action still held, and the
## most recent other held one perpendicular to it (ZERO when none). See [MoveIntent].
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


func _request_bomb(cell: Vector2i) -> void:
	if _bombs.has(cell) or _count_bombs(Net.my_id()) >= _my_stats().bomb_capacity:
		return
	if Net.is_host():
		_host_try_place_bomb(Net.HOST_ID, cell)
	else:
		_rpc_request_bomb.rpc_id(Net.HOST_ID, _round, cell)


func _update_bot(delta: float, me: Player) -> void:
	var ranges: Dictionary[Vector2i, int] = {}
	for cell: Vector2i in _bombs:
		ranges[cell] = _bombs[cell].flame_range
	var enemies: Array[Vector2i] = []
	for peer_id: int in _players:
		var other := _players[peer_id]
		if peer_id != Net.my_id() and other.alive:
			enemies.append(ArenaGrid.world_to_cell(other.latest_position))
	var stats := _my_stats()
	_bot.update(delta, me.position, _arena.grid, ranges, _flames, enemies,
			stats.bomb_capacity - _count_bombs(Net.my_id()), stats.flame_range)


# --- Display helpers -------------------------------------------------------------

func _show_count(value: int) -> void:
	if _phase == Phase.COUNTDOWN:
		_hud.show_big_text(str(value), 140)


func _show_scoreboard() -> void:
	_hud.show_scoreboard(Net.get_player_ids(), _scores)


func _spawn_power_up(cell: Vector2i, kind: PowerUp.Kind) -> void:
	if kind == PowerUp.Kind.NONE or _power_ups.has(cell):
		return
	var item := POWER_UP_SCENE.instantiate() as PowerUpItem
	_power_up_layer.add_child(item)
	item.setup(cell, kind)
	_power_ups[cell] = item


## Fits the shown part of the arena (VIEW_RECT) in the safe screen area, as large as
## possible, with the HUD panels beside it (or above and below it on narrow screens).
## The shown arena may touch the screen edges: only half border cells are there.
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


# --- Events and small helpers ----------------------------------------------------

func _on_player_left(peer_id: int) -> void:
	print("[Match] player %d left" % peer_id)
	if _players.has(peer_id):
		_players[peer_id].queue_free()
		_players.erase(peer_id)
	_stats.erase(peer_id)
	_scores.erase(peer_id)
	_hud.remove_player(peer_id)
	if not Net.is_host():
		return
	_ready_peers.erase(peer_id)
	if _phase == Phase.WAITING:
		_host_check_ready()
	else:
		_host_check_round_end()


func _clear_round() -> void:
	for layer: Node2D in [_power_up_layer, _bomb_layer, _flame_layer, _player_layer]:
		for child: Node in layer.get_children():
			child.queue_free()
	_players.clear()
	_stats.clear()
	_bombs.clear()
	_power_ups.clear()
	_flames.clear()
	_ignored.clear()
	_held.clear()
	_intent.reset()
	if _bot != null:
		_bot = Bot.new()


## Calls [param callback] after [param seconds], unless a new round started meanwhile.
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
	var stats: PlayerStats = _stats.get(Net.my_id())
	return stats if stats != null else PlayerStats.new()


func _alive_ids() -> Array[int]:
	var result: Array[int] = []
	for peer_id: int in _players:
		if _players[peer_id].alive:
			result.append(peer_id)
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
