extends "res://tests/test_case.gd"

const Vent := Tunnels.Vent
const NEVER := INF
const FIRST := Tuning.VENT_FIRST
const INTERVAL := Tuning.VENT_INTERVAL
const WARNING := Tuning.VENT_WARNING
const WEST := Vector2i(2, 5)
const EAST := Vector2i(10, 5)
const NORTH := Vector2i(6, 2)
const SOUTH := Vector2i(6, 8)
const CENTRE := Vector2i(6, 5)
const RIGHT_END := Vector2i(11, 5)


func test_vents_sit_on_the_mirror_axes() -> void:
	var far_corner := Vector2i(ArenaGrid.WIDTH - 1, ArenaGrid.HEIGHT - 1)
	check_eq(far_corner - WEST, EAST, "west and east mirror")
	check_eq(far_corner - NORTH, SOUTH, "north and south mirror")
	check_eq(Tunnels.CELLS, [WEST, EAST, NORTH, SOUTH] as Array[Vector2i], "vent order")


func test_each_vent_leads_to_its_partner() -> void:
	check_eq(Tunnels.exit_of(WEST), EAST, "west to east")
	check_eq(Tunnels.exit_of(NORTH), SOUTH, "north to south")
	for vent: int in Tunnels.CELLS.size():
		var cell := Tunnels.CELLS[vent]
		check(Tunnels.is_vent(cell), "%s is a vent" % cell)
		check_eq(Tunnels.exit_of(Tunnels.exit_of(cell)), cell, "%s and back" % cell)
		check_eq(Tunnels.pair_of(Tunnels.CELLS.find(Tunnels.exit_of(cell))), Tunnels.pair_of(vent), "same pair")
	check_eq(Tunnels.exit_of(CENTRE), Tunnels.NO_CELL, "no vent, no exit")
	check(not Tunnels.is_vent(CENTRE), "the centre is sand")


func test_pairs_open_and_swap_on_the_round_clock() -> void:
	check_eq(Tunnels.active_pair(0.0), -1, "nothing open at go")
	check_eq(Tunnels.active_pair(FIRST), 0, "west and east first")
	check_eq(Tunnels.active_pair(FIRST + INTERVAL), 1, "then north and south")
	check_eq(Tunnels.active_pair(FIRST + 2.0 * INTERVAL), 0, "and back")
	check_near(Tunnels.next_swap(0.0), FIRST, "first opening")
	check_near(Tunnels.next_swap(FIRST), FIRST + INTERVAL, "first swap")
	for time: float in [-1.0, 0.0, FIRST - WARNING - 0.01]:
		for vent: int in Tunnels.CELLS.size():
			check_eq(Tunnels.vent_state(vent, time, NEVER), Vent.OFF, "vent %d off at %.1f s" % [vent, time])


func test_vents_warn_before_they_change() -> void:
	check_eq(Tunnels.vent_state(0, FIRST - 1.0, NEVER), Vent.STARTING, "west starts before the first opening")
	check_eq(Tunnels.vent_state(2, FIRST - 1.0, NEVER), Vent.OFF, "north does not")
	check_eq(Tunnels.vent_state(1, FIRST, NEVER), Vent.ON, "east opens")
	var swap := FIRST + INTERVAL
	check_eq(Tunnels.vent_state(0, swap - WARNING - 0.01, NEVER), Vent.ON, "west still on before the warning")
	check_eq(Tunnels.vent_state(0, swap - 1.0, NEVER), Vent.SPUTTERING, "west sputters")
	check_eq(Tunnels.vent_state(3, swap - 1.0, NEVER), Vent.STARTING, "south starts")
	check_eq(Tunnels.vent_state(0, swap, NEVER), Vent.OFF, "west closes at the swap")
	check_eq(Tunnels.vent_state(3, swap, NEVER), Vent.ON, "south opens at the swap")
	check(Tunnels.is_open_at(WEST, swap - 0.1, NEVER), "a sputtering vent still carries")
	check(not Tunnels.is_open_at(SOUTH, swap - 0.1, NEVER), "a starting vent does not")
	check(not Tunnels.is_open_at(CENTRE, FIRST, NEVER), "no vent, never open")


func test_sudden_death_closes_every_vent() -> void:
	var sudden := FIRST + INTERVAL - 1.0
	check_eq(Tunnels.vent_state(0, sudden - 0.5, sudden), Vent.SPUTTERING, "sputters before sudden death")
	check_eq(Tunnels.vent_state(2, sudden - 0.5, sudden), Vent.OFF, "nothing starts that never opens")
	for time: float in [sudden, sudden + INTERVAL]:
		for vent: int in Tunnels.CELLS.size():
			check_eq(Tunnels.vent_state(vent, time, sudden), Vent.OFF, "vent %d off at %.0f s" % [vent, time])


func test_window_is_only_what_players_see() -> void:
	var hidden := Vector2(INF, INF)
	check_eq(Tunnels.shown_window(0, 0.0, NEVER), hidden, "nothing to see at go")
	check_eq(Tunnels.shown_window(0, FIRST - 1.0, NEVER), Vector2(1.0, 1.0 + INTERVAL), "starting")
	check_eq(Tunnels.shown_window(0, FIRST + 1.0, NEVER), Vector2(0.0, INTERVAL - 1.0), "open until the swap")
	check_eq(Tunnels.shown_window(2, FIRST + 1.0, NEVER), hidden, "the next pair does not show yet")
	var sudden := FIRST + 5.0
	check_eq(Tunnels.shown_window(0, FIRST - 1.0, sudden), Vector2(1.0, 6.0), "opens until sudden death")
	check_eq(Tunnels.shown_window(0, FIRST + 1.0, sudden), Vector2(0.0, 4.0), "closes at sudden death")
	check_eq(Tunnels.shown_window(0, sudden, sudden), hidden, "nothing after it")


func test_an_open_vent_catches_near_its_centre() -> void:
	var centre := ArenaGrid.cell_to_world(WEST)
	check(_catches(centre), "on the centre")
	check(_catches(centre + Vector2(Tunnels.CATCH_PIXELS - 0.1, 0.0)), "near it")
	check(not _catches(centre + Vector2(Tunnels.CATCH_PIXELS + 0.1, 0.0)), "at the edge of the cell")
	check(not _catches(ArenaGrid.cell_to_world(CENTRE)), "off the vents")
	check(not _catches(centre, [], FIRST - 0.1), "still closed")
	check(not _catches(ArenaGrid.cell_to_world(NORTH)), "the other pair is closed")


func test_a_cork_on_either_side_closes_the_pair() -> void:
	for cork: Vector2i in [WEST, EAST]:
		check(not _catches(ArenaGrid.cell_to_world(WEST), [cork]), "cork on %s" % cork)
	check(_catches(ArenaGrid.cell_to_world(WEST), [NORTH]), "a cork on the other pair changes nothing")


func test_a_pushed_bomb_stops_on_an_open_vent() -> void:
	check_eq(_bomb_stop(CENTRE, FIRST), EAST, "into the open vent")
	check_eq(_bomb_stop(CENTRE, FIRST, [WEST]), RIGHT_END, "past it when the exit is blocked")
	check_eq(_bomb_stop(EAST, FIRST), RIGHT_END, "off the vent it rests on")
	check_eq(_bomb_stop(WEST, FIRST, [WEST]), EAST, "the vent it leaves is a free exit")
	check_eq(Tunnels.bomb_stop(CENTRE, Vector2i(9, 5), Vector2i.RIGHT, FIRST, NEVER, _blocked([])), Vector2i(9, 5),
			"stopped short of the vent")


func test_a_pushed_bomb_meets_the_vent_as_it_is_on_arrival() -> void:
	var slide := (EAST.x - CENTRE.x) / BombSlide.SPEED
	check_eq(_bomb_stop(CENTRE, FIRST - slide + 0.05), EAST, "opens during the slide")
	check_eq(_bomb_stop(CENTRE, FIRST - slide - 0.05), RIGHT_END, "opens just too late")
	check_eq(_bomb_stop(CENTRE, FIRST + INTERVAL - slide - 0.05), EAST, "closes just after")
	check_eq(_bomb_stop(CENTRE, FIRST + INTERVAL - slide + 0.05), RIGHT_END, "closes during the slide")
	check_eq(Tunnels.bomb_stop(CENTRE, RIGHT_END, Vector2i.RIGHT, FIRST, FIRST + slide - 0.05, _blocked([])),
			RIGHT_END, "sudden death during the slide")


func test_comes_out_at_the_entry_when_the_exit_is_blocked() -> void:
	check_eq(Tunnels.landing_of(WEST, _blocked([])), EAST, "a free exit")
	check_eq(Tunnels.landing_of(WEST, _blocked([WEST])), EAST, "only the exit counts")
	check_eq(Tunnels.landing_of(WEST, _blocked([EAST])), WEST, "a blocked exit")


func test_a_request_from_the_bubble_comes_from_the_exit() -> void:
	check_eq(Tunnels.acting_cell(WEST, true), EAST, "its position is late")
	check_eq(Tunnels.acting_cell(WEST, false), WEST, "out of the bubble")
	check_eq(Tunnels.acting_cell(CENTRE, true), Tunnels.NO_CELL, "no bubble off the vents")


func test_a_monkey_rides_a_bubble() -> void:
	var ride := Ride.new()
	ride.step()
	check(not ride.player.in_bubble, "still at the edge of the vent")
	ride.walk_in()
	check(ride.player.in_bubble and ride.pilot.is_held(), "caught")
	check(ride.player.sync_facing() & Player.BUBBLE_FLAG != 0, "and the others hear of it")
	var held := ride.player.position
	ride.game.pilot_controller.drive(ride.player.peer_id, Vector2i.UP, Vector2i.ZERO, 0.1)
	ride.game.pilot_controller.drive_straight(ride.player.peer_id, Vector2i.UP, INF, 0.1)
	ride.game.pilot_controller.turn(ride.player.peer_id, Vector2i.UP)
	check_eq(ride.player.position, held, "held still")
	check_eq(ride.player.facing, Player.Facing.LEFT, "and cannot turn")
	ride.wait(Tuning.BUBBLE_TIME)
	check_eq(ride.player.position, ArenaGrid.cell_to_world(EAST), "out at the far side")
	check(not ride.player.in_bubble and not ride.pilot.is_held(), "free")
	ride.wait(1.0)
	check(not ride.player.in_bubble, "not caught again before it leaves the vent")
	ride.end()


func test_a_cork_during_the_ride_pops_the_bubble() -> void:
	var ride := Ride.new()
	ride.walk_in()
	ride.blocked.append(EAST)
	ride.wait(Tuning.BUBBLE_TIME)
	check_eq(ride.player.position, ArenaGrid.cell_to_world(WEST), "back at the entry")
	ride.blocked.clear()
	ride.wait(1.0)
	check(not ride.player.in_bubble, "must step off before it is caught again")
	ride.end()


func test_a_ride_ends_after_the_vent_closes() -> void:
	var ride := Ride.new()
	ride.walk_in()
	ride.state.sudden_death_at = ride.state.round_time
	ride.wait(Tuning.BUBBLE_TIME)
	check_eq(ride.player.position, ArenaGrid.cell_to_world(EAST), "out at the far side")
	ride.end()


func test_a_monkey_on_a_closed_vent_rides_when_it_opens() -> void:
	var ride := Ride.new()
	ride.state.round_time = FIRST - 0.5
	ride.walk_in()
	check(not ride.player.in_bubble, "still closed")
	ride.state.round_time = FIRST
	ride.pilot.busy = 1.0
	ride.step()
	check(not ride.player.in_bubble, "asleep or in the middle of an item: later")
	ride.pilot.busy = 0.0
	ride.step()
	check(ride.player.in_bubble, "caught as it opens")
	ride.player.die()
	check(not ride.player.in_bubble, "death ends it")
	ride.end()


func test_a_burning_exit_takes_nobody() -> void:
	var ride := Ride.new()
	ride.state.flames[EAST] = Tuning.FLAME_LIFETIME
	ride.walk_in()
	check(not ride.player.in_bubble, "not into the flames")
	ride.state.flames.clear()
	ride.step()
	check(ride.player.in_bubble, "caught once they are out")
	ride.end()


func test_remote_monkeys_jump_and_keep_their_facing() -> void:
	var player := Ride.make_player()
	player.push_snapshot(ArenaGrid.cell_to_world(WEST), Player.Facing.RIGHT | Player.WALKING_FLAG | Player.BUBBLE_FLAG, 0.0)
	check(player.latest_in_bubble, "heard at once")
	player._apply_facing(Player.Facing.RIGHT | Player.WALKING_FLAG | Player.BUBBLE_FLAG)
	check_eq(player.facing, Player.Facing.RIGHT, "the flags do not leak into the facing")
	check(player.in_bubble, "shown")
	player.reset_snapshots()
	check(not player.in_bubble and not player.latest_in_bubble, "forgotten with the snapshots")
	player.free()


class Ride:
	extends RefCounted
	## A monkey just east of the west vent, walking left into it.
	const PEER := -1
	const DT := 1.0 / 60.0

	var game := Match.new()
	var state := game._state
	var player: Player
	var pilot := PilotController.Pilot.new()
	var blocked: Array[Vector2i] = []

	func _init() -> void:
		player = make_player()
		player.setup(PEER, 0, 0, ArenaGrid.cell_to_world(WEST + Vector2i.RIGHT), true)
		player.set_local_state(player.position, Player.Facing.LEFT)
		state.is_solid = func(cell: Vector2i) -> bool: return blocked.has(cell)
		state.round_time = FIRST
		state.players[PEER] = player
		state.stats[PEER] = PlayerStats.new()
		state.pilots[PEER] = pilot

	static func make_player() -> Player:
		var made := (load("res://scenes/match/player.tscn") as PackedScene).instantiate() as Player
		(Engine.get_main_loop() as SceneTree).root.add_child(made)
		return made

	func step() -> void:
		game.tunnel_system._carry_monkeys(DT)

	func walk_in() -> void:
		for frame: int in 60:
			if not player.in_bubble:
				game.pilot_controller.drive_straight(PEER, Vector2i.LEFT,
						player.position.x - ArenaGrid.cell_to_world(WEST).x, DT)
				step()

	func wait(seconds: float) -> void:
		for frame: int in ceili(seconds / DT) + 1:
			step()

	func end() -> void:
		player.free()
		state.is_solid = Callable()
		game.tunnel_system._vents._travel.free()
		game.tunnel_system._vents.free()
		game.hazard_system._cannons.free()
		var zoo := game.keeper_system._view
		zoo._keeper.free()
		zoo._flight.free()
		zoo.free()
		game.free()


func _catches(position: Vector2, blocked: Array[Vector2i] = [], time := FIRST) -> bool:
	return Tunnels.catches(position, time, NEVER, _blocked(blocked))


func _bomb_stop(from: Vector2i, time: float, blocked: Array[Vector2i] = []) -> Vector2i:
	return Tunnels.bomb_stop(from, RIGHT_END, Vector2i.RIGHT, time, NEVER, _blocked(blocked))


func _blocked(cells: Array[Vector2i]) -> Callable:
	return func(cell: Vector2i) -> bool: return cells.has(cell)
