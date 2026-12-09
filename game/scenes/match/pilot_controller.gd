class_name PilotController
extends RefCounted
## Drives the players this peer controls: the local one, and the bots when this peer is the host.

const MOVE_ACTIONS: Dictionary[StringName, Vector2i] = {
	&"move_up": Vector2i.UP,
	&"move_down": Vector2i.DOWN,
	&"move_left": Vector2i.LEFT,
	&"move_right": Vector2i.RIGHT,
}
const ITEM_REQUEST_WAIT := 0.3

var _match: Match
var _state: MatchState
var _held: Array[StringName] = []
var _send_cooldown := 0.0


func _init(match_node: Match, state: MatchState) -> void:
	_match = match_node
	_state = state


func clear() -> void:
	_held.clear()


func drive(peer_id: int, primary: Vector2i, secondary: Vector2i, delta: float) -> Vector2:
	var player: Player = _state.players.get(peer_id)
	var pilot: PilotController.Pilot = _state.pilots.get(peer_id)
	if player == null or pilot == null or not player.alive:
		return Vector2.ZERO if player == null else player.position
	pilot.push_cooldown -= delta
	if pilot.slide != Vector2i.ZERO:
		return player.position
	if pilot.busy > 0.0 or (primary == Vector2i.ZERO and pilot.intent.buffered() == Vector2i.ZERO):
		pilot.intent.stop()
		return player.position
	var distance := _state.stats_of(peer_id).speed_pixels() * delta
	var moved := pilot.intent.update(player.position, primary, secondary, distance, delta,
			_state.is_solid, pilot.ignored)
	_place_player(player, pilot, moved, pilot.intent.facing)
	if primary != Vector2i.ZERO:
		_push_if_pressing(peer_id, primary)
	return moved


func drive_straight(peer_id: int, direction: Vector2i, max_distance: float, delta: float) -> void:
	var player: Player = _state.players.get(peer_id)
	var pilot: PilotController.Pilot = _state.pilots.get(peer_id)
	if player == null or pilot == null or not player.alive or direction == Vector2i.ZERO:
		return
	pilot.push_cooldown -= delta
	if pilot.busy > 0.0 or pilot.slide != Vector2i.ZERO:
		return
	var distance := minf(_state.stats_of(peer_id).speed_pixels() * delta, max_distance)
	var moved := Movement.move(player.position, direction, distance, _state.is_solid, pilot.ignored)
	_place_player(player, pilot, moved, direction)
	_push_if_pressing(peer_id, direction)


func request_bomb(peer_id: int) -> void:
	var player: Player = _state.players.get(peer_id)
	var pilot: PilotController.Pilot = _state.pilots.get(peer_id)
	if player == null or not player.alive or (pilot != null and pilot.busy > 0.0):
		return
	var cell := ArenaGrid.world_to_cell(player.position)
	if _state.bombs.has(cell) or _state.count_bombs(peer_id) >= _state.stats_of(peer_id).bomb_capacity:
		return
	if Net.is_host():
		_match.bomb_system.host_try_place(peer_id, cell)
	elif peer_id == Net.my_id():
		_match._rpc_request_bomb.rpc_id(Net.HOST_ID, _state.round_number, cell)


func use_item(peer_id: int) -> void:
	var player: Player = _state.players.get(peer_id)
	var pilot: PilotController.Pilot = _state.pilots.get(peer_id)
	var kind := _state.stats_of(peer_id).item
	if player == null or pilot == null or not player.alive or pilot.busy > 0.0 or kind == PowerUp.Kind.NONE:
		return
	var cell := ArenaGrid.world_to_cell(player.position)
	var direction := Player.direction_of(player.facing)
	if kind == PowerUp.Kind.BLOWGUN and not Items.can_shoot(_state.arena.grid, cell, direction, _state.bombs):
		return
	if Net.is_host():
		_match.item_system.host_try_use(peer_id, cell, direction)
	elif peer_id == Net.my_id():
		if kind != PowerUp.Kind.MINE:
			pilot.busy = ITEM_REQUEST_WAIT
		_match._rpc_request_item.rpc_id(Net.HOST_ID, _state.round_number, cell, direction)


func request_push(peer_id: int, direction: Vector2i) -> void:
	var player: Player = _state.players.get(peer_id)
	var pilot: PilotController.Pilot = _state.pilots.get(peer_id)
	if player == null or pilot == null or not player.alive or pilot.push_cooldown > 0.0:
		return
	var cell := ArenaGrid.world_to_cell(player.position) + direction
	pilot.push_cooldown = Tuning.PUSH_REQUEST_INTERVAL
	if Net.is_host():
		_match.bomb_system.host_try_push(peer_id, cell, direction)
	elif peer_id == Net.my_id():
		_match._rpc_request_push.rpc_id(Net.HOST_ID, _state.round_number, cell, direction)


func _push_if_pressing(peer_id: int, direction: Vector2i) -> void:
	if not _state.stats_of(peer_id).glove:
		return
	var player := _state.players[peer_id]
	var cell := ArenaGrid.world_to_cell(player.position) + direction
	var bomb: Bomb = _state.bombs.get(cell)
	if bomb == null or bomb.is_moving() or _state.pilots[peer_id].ignored.has(cell):
		return
	if BombSlide.is_pressing(player.position, direction, cell):
		request_push(peer_id, direction)


func _place_player(player: Player, pilot: PilotController.Pilot, new_position: Vector2, direction: Vector2i) -> void:
	pilot.ignored = Movement.still_overlapping(new_position, pilot.ignored)
	if new_position.distance_squared_to(player.position) > 0.01:
		player.mark_walking()
		if _state.has_ice and direction != Vector2i.ZERO and Ice.is_on_ice(_state.arena.grid, new_position):
			# Slide the way the player pressed: the move itself may be a corner nudge.
			pilot.slide = direction
			pilot.intent.stop()
	player.set_local_state(new_position, Player.facing_of(direction))


func control_local(delta: float) -> void:
	var me := _state.local_player()
	if me == null or not me.alive or _state.phase == MatchState.Phase.WAITING or _state.phase == MatchState.Phase.ROUND_OVER \
			or _state.awaiting_handover:
		return
	var can_act := _state.is_live() and not _state.hud.is_leave_dialog_open()
	var my_id := Net.my_id()
	if can_act and _match.bot_driver.has_brain(my_id):
		_match.bot_driver.drive(my_id, delta)
	elif can_act:
		var directions := _read_directions()
		drive(my_id, directions[0], directions[1], delta)
		if Input.is_action_just_pressed(&"drop_bomb"):
			if _state.my_stats().has_item():
				use_item(my_id)
			else:
				request_bomb(my_id)

	_send_cooldown -= delta
	if _send_cooldown <= 0.0:
		_send_cooldown = maxf(_send_cooldown + 1.0 / Match.SEND_RATE, 0.0)
		_match._rpc_position.rpc(_state.round_number, me.position, me.sync_facing(), Time.get_ticks_msec())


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


func turn(peer_id: int, direction: Vector2i) -> void:
	var pilot: PilotController.Pilot = _state.pilots.get(peer_id)
	if direction == Vector2i.ZERO or pilot == null or pilot.busy > 0.0:
		return
	var player := _state.players[peer_id]
	_place_player(player, pilot, player.position, direction)


func let_off(cell: Vector2i) -> void:
	for peer_id: int in _state.pilots:
		var pilot := _state.pilots[peer_id]
		var player: Player = _state.players.get(peer_id)
		if player != null and Movement.overlapping_cells(player.position).has(cell) \
				and not pilot.ignored.has(cell):
			pilot.ignored.append(cell)


func drift(delta: float) -> void:
	if not _state.has_water:
		return
	for peer_id: int in _state.pilots:
		var player: Player = _state.players.get(peer_id)
		if player == null or not player.alive:
			continue
		var pilot := _state.pilots[peer_id]
		var drifted := Conveyor.drift(_state.arena.grid, player.position, delta, _state.is_solid, pilot.ignored)
		if drifted != player.position:
			pilot.ignored = Movement.still_overlapping(drifted, pilot.ignored)
			player.set_local_state(drifted, player.facing)


## Christmas: players on ice slide on until blocked or off the ice (see Ice).
func slide(delta: float) -> void:
	if not _state.has_ice:
		return
	var distance := Ice.SPEED_PIXELS * delta
	for peer_id: int in _state.pilots:
		var pilot := _state.pilots[peer_id]
		var player: Player = _state.players.get(peer_id)
		if pilot.slide == Vector2i.ZERO or player == null or not player.alive:
			continue
		var slid := Ice.slide(player.position, pilot.slide, distance, _state.is_solid, pilot.ignored)
		var direction := pilot.slide
		if Ice.slide_ended(_state.arena.grid, player.position, slid, direction, distance):
			pilot.slide = Vector2i.ZERO
		pilot.ignored = Movement.still_overlapping(slid, pilot.ignored)
		if slid.distance_squared_to(player.position) > 0.01:
			player.mark_walking()
		player.set_local_state(slid, Player.facing_of(direction))


# Sudden death: a block lands on a cell; pilots standing near it are pushed out (but not the dead).
func push_out(cell: Vector2i, victims: Array[int]) -> void:
	for peer_id: int in _state.pilots:
		var player: Player = _state.players.get(peer_id)
		if player == null or not player.alive or victims.has(peer_id):
			continue
		var pilot := _state.pilots[peer_id]
		pilot.ignored.erase(cell)
		var pushed := SuddenDeath.push_out(player.position, cell, _state.is_solid)
		if pushed != player.position:
			pilot.slide = Vector2i.ZERO
			pilot.ignored = Movement.still_overlapping(pushed, pilot.ignored)
			player.set_local_state(pushed, player.facing)
			player.reset_physics_interpolation()


class Pilot:
	extends RefCounted
	var intent := MoveIntent.new()
	var ignored: Array[Vector2i] = []
	var push_cooldown := 0.0
	var busy := 0.0
	## Christmas ice: the direction this player slides in, or ZERO.
	var slide := Vector2i.ZERO
