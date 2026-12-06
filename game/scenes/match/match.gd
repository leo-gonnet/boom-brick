extends Control
## The match: round flow, the network protocol, local player control and HUD wiring.
##
## Authority (see docs/design-v1.md): each peer moves its own player and streams its
## position; the host decides everything else (arena, bombs, explosions, power-ups,
## stats, deaths, scores, rounds) and tells every peer with the RPCs below. All RPCs
## live in this script; the node is at /root/Main/Screen/Match on every peer.
##
## Round flow: clients report ready -> host sends the map (start round) -> 3-2-1
## countdown -> host sends GO -> play -> when at most one player is left alive, the
## host waits [constant END_DELAY] s, sends the round result -> banner, scoreboard ->
## next round, or [method Net.end_match] when someone reached the target score.
##
## Driving a player from code (host): every player this peer moves has a [Pilot]
## (movement state). [method _drive_player] applies a movement intent to one,
## [method _request_bomb_for] and [method _request_push_for] ask for a bomb or a
## push (the host validates them like any client request).
##
## Bots (see Net "Slots and bots"): the host simulates them. Each bot has a Pilot and
## a [BotBrain]; every frame the brain gets a snapshot and returns an intent, applied
## with the same movement, bomb and push rules as a human. The host sends all bot
## positions to the clients with [method _rpc_bot_states]. Dev flag --bot drives the
## local player with a BotBrain the same way (smoke tests).
##
## Maps (see [MapGen]): a new one each round, never the same kind twice in a row.
## Water cells carry everything on them along the loop ([Conveyor]): each peer drifts
## the players it moves; the host drifts bombs and power-ups one cell at a time and
## tells everyone ([method _rpc_bomb_drift], [method _rpc_power_up_drift]). Banana
## trees hit by a flame drop a power-up and regrow later ([method _rpc_tree_regrown]).
##
## Items (see [Items]): a held item turns the bomb button into "use item"
## ([method _use_item_for]). The host checks the use, spends it and tells everyone
## ([method _rpc_item_used]); the user is frozen while eating or winding up, then the
## host throws the peel ([method _rpc_peel_thrown], [method _rpc_peel_ended]) or smashes
## ([method _rpc_hammer_smash]). Mines live on the host only; only the owner is told
## where ([method _rpc_mine_buried]) until they explode (their ids share the bomb ids).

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
## Part of the arena shown on screen (world units): the full left and right border
## columns, and half of the top and bottom border rows.
const VIEW_RECT := Rect2(Vector2(0.0, ArenaGrid.CELL_SIZE / 2.0),
		Arena.PIXEL_SIZE - Vector2(0.0, ArenaGrid.CELL_SIZE))
## HUD layout, in design pixels: smallest panel width beside the arena (side mode),
## panel height above and below it (top mode, narrow screens), gap around panels.
const SIDE_GUTTER := 172.0
const TOP_GUTTER := 96.0
const MARGIN := 8.0
## Vibration when the local player's bomb is placed (phones only), in ms.
const BOMB_VIBRATION_MS := 30
## Seconds between two push requests of one player (avoids flooding the host).
const PUSH_REQUEST_INTERVAL := 0.25
## A client stays frozen this long after asking to eat or swing, until the host answers.
const ITEM_REQUEST_WAIT := 0.3
const MINE_MARKER_TEXTURE := preload("res://assets/sprites/mine_marker.png")
const MINE_MARKER_ALPHA := 0.55

var _phase := Phase.WAITING
var _round := 0
var _map_kind := MapGen.Kind.JUNGLE
var _target_score := DEFAULT_TARGET_SCORE
## peer id -> points. Owned by the host, mirrored to clients.
var _scores: Dictionary[int, int] = {}
var _players: Dictionary[int, Player] = {}
## Owned by the host, mirrored to clients (speed, HUD, bot).
var _stats: Dictionary[int, PlayerStats] = {}
## Bombs by logical cell (see [member Bomb.cell]); a sliding bomb is re-keyed as it moves.
var _bombs: Dictionary[Vector2i, Bomb] = {}
var _power_ups: Dictionary[Vector2i, PowerUpItem] = {}
## Burning cell -> seconds left. The host kills players standing in these.
var _flames: Dictionary[Vector2i, float] = {}
var _is_solid: Callable
var _peels: Dictionary[int, BananaPeel] = {}
## The local player's own mines: mine id -> marker (only the owner knows where they are).
var _mine_markers: Dictionary[int, Sprite2D] = {}

## peer id -> movement state, for every player this peer moves (its own player;
## on the host, later also bots).
var _pilots: Dictionary[int, Pilot] = {}

# Local player.
## Held move actions, most recently pressed last.
var _held: Array[StringName] = []
var _send_cooldown := 0.0
## Player id -> brain, for every player this peer drives by code: bots on the host,
## and the local player with the dev flag --bot.
var _brains: Dictionary[int, BotBrain] = {}
var _bot_send_cooldown := 0.0
## Seconds of play in the current round (for the logs).
var _round_time := 0.0

## Dev flag --fast-rounds: countdown, banners and scoreboard are shorter (tests).
var _pace := 1.0

# Host only.
var _rng := RandomNumberGenerator.new()
var _ready_peers: Dictionary[int, bool] = {}
var _end_timer := 0.0
var _round_player_count := 0
var _started_with_several := false
var _next_bomb_id := 1
## Shaken banana tree cell -> seconds before its bananas grow back.
var _tree_timers: Dictionary[Vector2i, float] = {}
var _mines: Dictionary[Vector2i, Items.Mine] = {}
## peer id -> item use waiting for its effect (peel throw, hammer smash).
var _item_actions: Dictionary[int, ItemAction] = {}
var _next_peel_id := 1

@onready var _view: Control = $View
@onready var _world: Node2D = $View/World
@onready var _arena: Arena = $View/World/Arena
@onready var _power_up_layer: Node2D = $View/World/PowerUps
@onready var _mine_layer: Node2D = $View/World/Mines
@onready var _bomb_layer: Node2D = $View/World/Bombs
@onready var _flame_layer: Node2D = $View/World/Flames
@onready var _player_layer: Node2D = $View/World/Players
@onready var _peel_layer: Node2D = $View/World/Peels
@onready var _hud: Hud = $Hud


func _ready() -> void:
	resized.connect(_layout)
	_layout.call_deferred()
	_hud.leave_confirmed.connect(Net.leave)
	Net.player_left.connect(_on_player_left)
	_is_solid = Movement.solid_check(_arena.grid, _bombs)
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
	if _phase == Phase.PLAYING or _phase == Phase.ENDING:
		_tick_item_timers(delta)
	_control_local_player(delta)
	if _phase == Phase.PLAYING or _phase == Phase.ENDING:
		_round_time += delta
		if Net.is_host():
			_host_drive_bots(delta)
		_drift_pilots(delta)
		_advance_moving_bombs(delta)
		_advance_peels(delta)
		if Net.is_host():
			_host_drift_items()
			_host_tick(delta)
	if Net.is_host():
		_host_send_bot_states(delta)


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


## Host -> all, reliable. New round: map kind (MapGen.Kind), arena (ArenaGrid.to_array),
## scores (peer id -> points) and the target score. Every player respawns with base stats.
@rpc("authority", "call_local", "reliable")
func _rpc_start_round(round_number: int, map_kind: int, grid_data: PackedByteArray, scores: Dictionary,
		target_score: int) -> void:
	var grid := ArenaGrid.from_array(grid_data)
	if grid == null or map_kind < 0 or map_kind >= MapGen.NAMES.size():
		push_error("[Match] invalid arena data")
		return
	_round = round_number
	_map_kind = map_kind as MapGen.Kind
	_target_score = target_score
	_scores.assign(scores)
	_clear_round()
	_arena.build(grid)
	_is_solid = Movement.solid_check(grid, _bombs)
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


## Host -> all, reliable. Countdown over: players may move and drop bombs.
@rpc("authority", "call_local", "reliable")
func _rpc_go(round_number: int) -> void:
	if round_number != _round:
		return
	_phase = Phase.PLAYING
	_hud.show_big_text("GO!", 140, 0.35)
	if Net.is_host():
		_host_give_dev_item()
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


## Host -> clients, unreliable ordered, ~30 Hz. Every bot's position and facing
## (same meaning as [method _rpc_position]), in matching arrays, with the host's
## clock in ms. Only bot players are moved.
@rpc("authority", "call_remote", "unreliable_ordered")
func _rpc_bot_states(round_number: int, ids: PackedInt32Array, positions: PackedVector2Array,
		facings: PackedInt32Array, time_ms: int) -> void:
	if round_number != _round or ids.size() != positions.size() or ids.size() != facings.size():
		return
	for index: int in ids.size():
		var player: Player = _players.get(ids[index])
		if player != null and player.alive and Net.is_bot(ids[index]):
			player.push_snapshot(positions[index], facings[index], float(time_ms))


## Client -> host, reliable. Asks to drop a bomb on [param cell]. The host checks it.
@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_bomb(round_number: int, cell: Vector2i) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if Net.is_host() and round_number == _round and _sender_is_player(sender):
		_host_try_place_bomb(sender, cell)


## Host -> all, reliable. Bomb [param bomb_id] appears on [param cell], owned by
## [param owner_id], with the owner's flame range at drop time.
@rpc("authority", "call_local", "reliable")
func _rpc_bomb_placed(bomb_id: int, cell: Vector2i, owner_id: int, flame_range: int) -> void:
	if _bombs.has(cell):
		return
	var bomb := BOMB_SCENE.instantiate() as Bomb
	_bomb_layer.add_child(bomb)
	bomb.setup(bomb_id, cell, owner_id, flame_range)
	_bombs[cell] = bomb
	_let_pilots_off(cell)
	if owner_id == Net.my_id() and OS.has_feature("mobile"):
		Input.vibrate_handheld(BOMB_VIBRATION_MS)
	if Net.is_host():
		print("[Match] bomb placed cell=%s owner=%d" % [cell, owner_id])


## Client -> host, reliable. Asks to push the bomb on [param cell] in
## [param direction] (the sender presses against it). The host checks it.
@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_push(round_number: int, cell: Vector2i, direction: Vector2i) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if Net.is_host() and round_number == _round and _sender_is_player(sender):
		_host_try_push(sender, cell, direction)


## Host -> all, reliable. Bomb [param bomb_id], resting on [param from], starts
## sliding in [param direction] at [constant BombSlide.SPEED] and plans to stop on
## [param end]. Every peer animates it the same way; the host may stop it earlier
## (see [method _rpc_bomb_stopped]) or blow it up on a cell centre.
@rpc("authority", "call_local", "reliable")
func _rpc_bomb_pushed(bomb_id: int, from: Vector2i, direction: Vector2i, end: Vector2i) -> void:
	var bomb := _find_bomb(bomb_id)
	if bomb == null:
		return
	if bomb.cell != from:
		_move_bomb_key(bomb, from)
	# The pushed bomb is no longer one a player may stand on.
	for pilot: Pilot in _pilots.values():
		pilot.ignored.erase(from)
	bomb.start_slide(direction, end)
	if Net.is_host():
		print("[Match] bomb pushed from=%s dir=%s end=%s" % [from, direction, end])


## Host -> all, reliable. Bomb [param bomb_id], resting on the water cell [param from],
## drifts to the next cell [param to] at [constant Conveyor.SPEED]. The host sends the
## next step when it reaches the centre of [param to].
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


## Host -> all, reliable. The power-up on the water cell [param from] drifts to [param to].
@rpc("authority", "call_local", "reliable")
func _rpc_power_up_drift(from: Vector2i, to: Vector2i) -> void:
	var item: PowerUpItem = _power_ups.get(from)
	if item == null or _power_ups.has(to):
		return
	_power_ups.erase(from)
	_power_ups[to] = item
	item.drift_to(to)


## Host -> all, reliable. The banana tree on [param cell] has bananas again.
@rpc("authority", "call_local", "reliable")
func _rpc_tree_regrown(cell: Vector2i) -> void:
	_arena.set_tree(cell, true)


## Host -> clients, reliable. Sliding bomb [param bomb_id] stops on [param cell],
## before its planned end (something moved into its way).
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
		bomb.stop_slide()


## Host -> all, reliable. One whole explosion chain, already applied by the host:
## [param flames] = x, y, Explosion links triples; [param bombs] = ids of the exploded
## bombs and mines; [param bricks], [param trees], [param lost_power_ups] = x, y pairs of
## destroyed bricks, shaken banana trees and burnt power-ups;
## [param new_power_ups] = x, y, PowerUp.Kind triples dropped by bricks and trees.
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
	for cell: Vector2i in _unpack_cells(lost_power_ups):
		if _power_ups.has(cell):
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
	if Net.is_host():
		print("[Match] explosion bombs=%d flames=%d bricks=%d trees=%d" % [bombs.size(),
				floori(flames.size() / 3.0), brick_cells.size(), floori(trees.size() / 2.0)])


## Host -> all, reliable. [param peer_id] picked up the power-up on [param cell] (a cell
## off the arena: given without a pickup); the player's new stats follow, held item
## (PowerUp.Kind) and its uses included (see [PlayerStats]).
@rpc("authority", "call_local", "reliable")
func _rpc_power_up_taken(cell: Vector2i, peer_id: int, bomb_capacity: int, flame_range: int,
		speed_bonuses: int, glove: bool, skate: bool, item: int, item_uses: int) -> void:
	if _power_ups.has(cell):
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


## Host -> all, reliable. [param peer_id] was caught by a flame.
@rpc("authority", "call_local", "reliable")
func _rpc_player_died(peer_id: int) -> void:
	if not _players.has(peer_id):
		return
	_players[peer_id].die()
	_stats_of(peer_id).confused_left = 0.0
	_item_actions.erase(peer_id)
	_hud.set_alive(peer_id, false)
	if peer_id == Net.my_id():
		_hud.set_controls_active(false)
	print("[Match] player %d died at %.0f s" % [peer_id, _round_time])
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
	_stop_items()
	_scores.assign(scores)
	_hud.set_scores(_scores)
	var text := "Draw!"
	if winner_id != 0:
		var what := "match" if match_over else "round"
		text = "%s wins the %s!" % [Net.get_player_name(winner_id), what]
	_hud.show_big_text(text, 52, 0.0, true)
	print("[Match] round %d over winner=%d scores=%s after %.0f s" % [_round, winner_id, _scores,
			_round_time])
	if not match_over:
		_after(BANNER_TIME * _pace, _show_scoreboard)


## Client -> host, reliable. Asks to use the held item from [param cell], facing
## [param direction]. The host checks it.
@rpc("any_peer", "call_remote", "reliable")
func _rpc_request_item(round_number: int, cell: Vector2i, direction: Vector2i) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if Net.is_host() and round_number == _round and _sender_is_player(sender):
		_host_try_use_item(sender, cell, direction)


## Host -> all, reliable. [param peer_id] used one [param kind] (PowerUp.Kind) facing
## [param direction]; [param item] and [param uses] are what it holds now. Banana and
## Hammer start the eating or wind-up: the player is frozen meanwhile.
@rpc("authority", "call_local", "reliable")
func _rpc_item_used(peer_id: int, kind: int, direction: Vector2i, item: int, uses: int) -> void:
	_set_held_item(peer_id, item, uses)
	var duration := _item_action_time(kind as PowerUp.Kind)
	if duration <= 0.0 or not _players.has(peer_id) or not _players[peer_id].alive:
		return
	_players[peer_id].start_item_action(kind as PowerUp.Kind, direction, duration)
	if _pilots.has(peer_id):
		_pilots[peer_id].busy = duration


## Host -> the mine's owner only, reliable. Mine [param mine_id] is buried on
## [param cell]; nobody else learns where until it explodes.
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


## Host -> all, reliable. [param owner_id] throws peel [param peel_id] from the centre
## of [param cell] in [param direction]. Every peer flies it; the host ends it.
@rpc("authority", "call_local", "reliable")
func _rpc_peel_thrown(peel_id: int, owner_id: int, cell: Vector2i, direction: Vector2i) -> void:
	if _peels.has(peel_id):
		return
	var peel := BananaPeel.new()
	peel.setup(peel_id, owner_id, cell, direction)
	_peel_layer.add_child(peel)
	_peels[peel_id] = peel


## Host -> all, reliable. Peel [param peel_id] stops at [param end]. [param victim_id]
## (0 = none) is confused for [constant Tuning.CONFUSE_TIME] s.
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
	if Net.is_host():
		print("[Match] peel ended victim=%d" % victim_id)


## Host -> all, reliable. [param peer_id]'s hammer hits [param cell]: [param smash]
## (Items.Smash) says what breaks; [param drop] is the PowerUp.Kind a broken brick
## drops (NONE for none). Players killed by it get their own death message.
@rpc("authority", "call_local", "reliable")
func _rpc_hammer_smash(peer_id: int, cell: Vector2i, smash: int, drop: int) -> void:
	if _players.has(peer_id):
		_players[peer_id].smash()
	match smash:
		Items.Smash.BREAK_BRICK:
			_arena.destroy_brick(cell)
			_spawn_power_up(cell, drop as PowerUp.Kind)
		Items.Smash.CLEAR_BLOCK:
			_arena.clear_block(cell)
			_tree_timers.erase(cell)
	if Net.is_host():
		print("[Match] hammer smash cell=%s smash=%d" % [cell, smash])


# --- Host logic ------------------------------------------------------------------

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
	_rpc_start_round.rpc(_round + 1, kind, grid.to_array(), _scores.duplicate(), _target_score)


func _host_go() -> void:
	_rpc_go.rpc(_round)


## Fuses, deaths and pickups, every physics frame while the round runs.
func _host_tick(delta: float) -> void:
	var expired: Array[Vector2i] = []
	for cell: Vector2i in _bombs:
		var bomb := _bombs[cell]
		bomb.fuse_left -= delta
		# A moving bomb waits for its next cell centre.
		if bomb.fuse_left <= 0.0 and not bomb.is_moving():
			expired.append(cell)
	for cell: Vector2i in _host_triggered_mines():
		if not expired.has(cell):
			expired.append(cell)
	if not expired.is_empty():
		_host_explode(expired)
	_host_tick_item_actions(delta)

	for cell: Vector2i in _tree_timers.keys():
		_tree_timers[cell] -= delta
		if _tree_timers[cell] <= 0.0:
			_tree_timers.erase(cell)
			_rpc_tree_regrown.rpc(cell)

	for peer_id: int in _players.keys():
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


## Pushes the bomb on [param cell] in [param direction] if [param peer_id] may:
## glove owned, bomb at rest, player's cell right behind it, room to slide.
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


## What stops a sliding bomb: solid cells and other bombs. It passes under players and
## over power-ups.
func _host_slide_blocked(cell: Vector2i) -> bool:
	return _arena.grid.is_solid(cell) or _bombs.has(cell)


func _host_explode(triggered: Array[Vector2i]) -> void:
	# Moving bombs stay out of the chain: a flame on their cell (or the one they just
	# left) burns their fuse out, so they explode on their next cell centre.
	var ranges: Dictionary[Vector2i, int] = {}
	for cell: Vector2i in _bombs:
		if not _bombs[cell].is_moving():
			ranges[cell] = _bombs[cell].flame_range
	# A bomb resting on a mine goes off with it, with the larger range.
	for cell: Vector2i in _mines:
		ranges[cell] = maxi(ranges.get(cell, 0), _mines[cell].flame_range)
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


## Cells of the armed mines a living player's centre is on (see [Items.Mine]).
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


## Uses the item of [param peer_id] from [param cell] (its centre cell, as the user
## saw it) facing [param direction], if it may: same checks as a bomb drop, item held,
## not already eating or winding up.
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
		var action := ItemAction.new()
		action.kind = kind
		action.direction = direction
		action.time_left = _item_action_time(kind)
		_item_actions[peer_id] = action
	stats.use_item()
	print("[Match] item used kind=%d owner=%d" % [kind, peer_id])
	_rpc_item_used.rpc(peer_id, kind, direction, stats.item, stats.item_uses)


## Peel throws and hammer smashes whose eating or wind-up is over. They start from the
## user's cell at that moment (the river may have moved them).
func _host_tick_item_actions(delta: float) -> void:
	for peer_id: int in _item_actions.keys():
		var action := _item_actions[peer_id]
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
	for victim: int in Items.hammer_victims(target, _alive_positions(peer_id)):
		_rpc_player_died.rpc(victim)


## Sends the stats of [param peer_id] to everyone, after a pickup on [param cell].
func _host_send_stats(peer_id: int, cell: Vector2i) -> void:
	var stats := _stats[peer_id]
	_rpc_power_up_taken.rpc(cell, peer_id, stats.bomb_capacity, stats.flame_range,
			stats.speed_bonuses, stats.glove, stats.skate, stats.item, stats.item_uses)


## Dev flag --give-item=KIND: every player starts each round holding that item.
func _host_give_dev_item() -> void:
	var name_index := ["banana", "mine", "hammer"].find(DevFlags.get_value("give-item"))
	if name_index < 0:
		return
	var kind: PowerUp.Kind = [PowerUp.Kind.BANANA, PowerUp.Kind.MINE, PowerUp.Kind.HAMMER][name_index]
	for peer_id: int in _stats:
		_stats[peer_id].apply(kind)
		_host_send_stats(peer_id, Vector2i(-1, -1))


## A random free cell next to the banana tree [param tree] for its power-up, avoiding
## this explosion's flames when possible; [param tree] itself when there is none.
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


# --- Players moved by this peer -------------------------------------------------

## Movement state of a player this peer moves: the local player, and on the host
## any player driven by code (bots).
class Pilot:
	extends RefCounted
	## Turns held directions into moves (buffered turns, corner assist).
	var intent := MoveIntent.new()
	## Own-bomb protocol of Movement: solid cells this player may still overlap.
	var ignored: Array[Vector2i] = []
	## Seconds before this player may ask for another push.
	var push_cooldown := 0.0
	## Seconds left frozen by an item use (eating, wind-up, waiting for the host).
	var busy := 0.0


## Host: an item use waiting for its effect.
class ItemAction:
	extends RefCounted
	var kind := PowerUp.Kind.NONE
	var direction := Vector2i.DOWN
	var time_left := 0.0


## Moves player [param peer_id] (which needs a [Pilot]) for one frame, like held
## keys would: [param primary] and [param secondary] as in [MoveIntent]. With the
## Glove, pressing against a bomb also asks to push it. Returns the new position.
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


## Moves player [param peer_id] straight in [param direction] by up to
## [param max_distance] world units this frame (no turn assist besides corners).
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


## Asks to drop a bomb under player [param peer_id] (host: placed at once if valid).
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


## Asks to use the held item of player [param peer_id] (which needs a [Pilot]) from its
## cell, facing its facing direction (host: used at once if valid).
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


## Asks to push the bomb next to player [param peer_id] in [param direction]
## (host: pushed at once if valid). Needs the Glove.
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
	player.set_local_state(new_position, _facing_of(direction))


# --- Local player ----------------------------------------------------------------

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
		_send_cooldown += 1.0 / SEND_RATE
		_rpc_position.rpc(_round, me.position, me.facing, Time.get_ticks_msec())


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


# --- Players driven by a BotBrain ------------------------------------------------

## Host: one frame of every living bot.
func _host_drive_bots(delta: float) -> void:
	for peer_id: int in _brains:
		var player: Player = _players.get(peer_id)
		if peer_id != Net.my_id() and player != null and player.alive:
			_drive_by_brain(peer_id, delta)


## Asks the brain of [param peer_id] what to do and does it, through the same
## movement, bomb and push paths as a human player.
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


## Turns player [param peer_id] to [param direction] without moving it (ZERO: no turn).
func _turn_player(peer_id: int, direction: Vector2i) -> void:
	var pilot: Pilot = _pilots.get(peer_id)
	if direction == Vector2i.ZERO or pilot == null or pilot.busy > 0.0:
		return
	var player := _players[peer_id]
	_place_player(player, pilot, player.position, direction)


## What the brain of [param peer_id] knows this frame. Mines: only its own (the host
## knows them all; a client only where its own markers are).
func _brain_snapshot(peer_id: int) -> BotBrain.Snapshot:
	var snap := BotBrain.Snapshot.new()
	var stats := _stats_of(peer_id)
	snap.grid = _arena.grid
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
	snap.flames = _flames.duplicate()
	for cell: Vector2i in _power_ups:
		snap.power_ups[cell] = _power_ups[cell].kind
	for bomb: Bomb in _bombs.values():
		# Clients do not count fuses; the bomb's age gives the same value.
		var left := bomb.fuse_left if Net.is_host() else Bomb.FUSE_TIME - bomb.age()
		# A sliding bomb is expected where it stops.
		var cell := bomb.slide_end if bomb.sliding else bomb.cell
		var drift_left := 0.0
		if bomb.drifting:
			drift_left = bomb.position.distance_to(ArenaGrid.cell_to_world(bomb.cell)) / Conveyor.SPEED_PIXELS
		snap.add_bomb(bomb.id, cell, bomb.flame_range, maxf(left, 0.0), bomb.owner_id, drift_left)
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


## Host: sends the bots' positions to the clients, [constant SEND_RATE] times a second.
func _host_send_bot_states(delta: float) -> void:
	_bot_send_cooldown -= delta
	if _bot_send_cooldown > 0.0:
		return
	_bot_send_cooldown += 1.0 / SEND_RATE
	var ids := PackedInt32Array()
	var positions := PackedVector2Array()
	var facings := PackedInt32Array()
	for peer_id: int in _players:
		var player := _players[peer_id]
		if Net.is_bot(peer_id) and player.alive:
			ids.append(peer_id)
			positions.append(player.position)
			facings.append(player.facing)
	if not ids.is_empty():
		_rpc_bot_states.rpc(_round, ids, positions, facings, Time.get_ticks_msec())


# --- Moving bombs and the river (every peer) ----------------------------------------

## Moves every sliding or drifting bomb toward the centre of its logical cell. Each
## time a sliding one reaches a centre, [method _on_bomb_centre] decides what comes
## next; a drifting one stops there and waits for the host's next step.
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


## A sliding bomb is on the centre of [member Bomb.cell]. Returns true if it moves
## on to the next cell (re-keyed now), false if it stops or waits here.
## Host: a burnt-out fuse or a burning cell makes it explode here (added to
## [param to_explode]); something in the next cell stops it (clients are told).
func _on_bomb_centre(bomb: Bomb, to_explode: Array[Vector2i]) -> bool:
	if Net.is_host() and (bomb.fuse_left <= 0.0 or _flames.has(bomb.cell)):
		bomb.stop_slide()
		to_explode.append(bomb.cell)
		return false
	if bomb.cell == bomb.slide_end:
		bomb.stop_slide()
		return false
	var next := bomb.cell + bomb.slide_direction
	if Net.is_host():
		if _host_slide_blocked(next):
			bomb.stop_slide()
			_rpc_bomb_stopped.rpc(bomb.id, bomb.cell)
			return false
	elif _bombs.has(next):
		# Clients follow the host: wait here for its stop (or for the way to clear).
		return false
	_move_bomb_key(bomb, next)
	return true


## Re-keys [param bomb] to [param cell] in the bomb table (collisions follow).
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


## Own-bomb rule: every player this peer moves that overlaps the new bomb on
## [param cell] may walk off it (see [Movement]).
func _let_pilots_off(cell: Vector2i) -> void:
	for peer_id: int in _pilots:
		var pilot := _pilots[peer_id]
		var player: Player = _players.get(peer_id)
		if player != null and Movement.overlapping_cells(player.position).has(cell) \
				and not pilot.ignored.has(cell):
			pilot.ignored.append(cell)


## The river carries every living player this peer moves.
func _drift_pilots(delta: float) -> void:
	for peer_id: int in _pilots:
		var player: Player = _players.get(peer_id)
		if player == null or not player.alive:
			continue
		var pilot := _pilots[peer_id]
		var drifted := Conveyor.drift(_arena.grid, player.position, delta, _is_solid, pilot.ignored)
		if drifted != player.position:
			pilot.ignored = Movement.still_overlapping(drifted, pilot.ignored)
			player.set_local_state(drifted, player.facing)


## Host: bombs and power-ups resting on water drift on to the next cell when it is free.
func _host_drift_items() -> void:
	var is_bomb := func(cell: Vector2i) -> bool: return _bombs.has(cell)
	for bomb: Bomb in _bombs.values().duplicate():
		if bomb.is_moving() or bomb.fuse_left <= 0.0 or not _arena.grid.is_water(bomb.cell):
			continue
		var next := Conveyor.next_cell(_arena.grid, bomb.cell, is_bomb)
		if next != bomb.cell:
			_rpc_bomb_drift.rpc(bomb.id, bomb.cell, next)
	var is_item := func(cell: Vector2i) -> bool: return _power_ups.has(cell)
	for item: PowerUpItem in _power_ups.values().duplicate():
		if item.is_drifting() or not _arena.grid.is_water(item.cell):
			continue
		var next := Conveyor.next_cell(_arena.grid, item.cell, is_item)
		if next != item.cell:
			_rpc_power_up_drift.rpc(item.cell, next)


## Flies every peel. The host checks bombs, walls and players and ends it for
## everyone; a client only stops it on walls and bombs, waiting for the host's word.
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


## Counts down confusion (every player) and item freezes (players moved here).
func _tick_item_timers(delta: float) -> void:
	for peer_id: int in _stats:
		var stats := _stats[peer_id]
		if stats.confused_left > 0.0:
			stats.confused_left = maxf(stats.confused_left - delta, 0.0)
			if not stats.is_confused() and _players.has(peer_id):
				_players[peer_id].set_confused(false)
	for pilot: Pilot in _pilots.values():
		pilot.busy = maxf(pilot.busy - delta, 0.0)


## Round over: every item animation, freeze, flight and pending effect stops.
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


## Seconds a use of [param kind] freezes its user (0: none).
static func _item_action_time(kind: PowerUp.Kind) -> float:
	match kind:
		PowerUp.Kind.BANANA:
			return Tuning.EAT_TIME
		PowerUp.Kind.HAMMER:
			return Tuning.HAMMER_WINDUP
	return 0.0


func _find_bomb(bomb_id: int) -> Bomb:
	for bomb: Bomb in _bombs.values():
		if bomb.id == bomb_id:
			return bomb
	return null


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
	for layer: Node2D in [_power_up_layer, _mine_layer, _bomb_layer, _flame_layer, _player_layer, _peel_layer]:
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
	_item_actions.clear()
	_pilots.clear()
	_brains.clear()
	_held.clear()
	_round_time = 0.0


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


## Positions of the living players, [param except_id] left out.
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
