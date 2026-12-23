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


func _catches(position: Vector2, blocked: Array[Vector2i] = [], time := FIRST) -> bool:
	return Tunnels.catches(position, time, NEVER, _blocked(blocked))


func _bomb_stop(from: Vector2i, time: float, blocked: Array[Vector2i] = []) -> Vector2i:
	return Tunnels.bomb_stop(from, RIGHT_END, Vector2i.RIGHT, time, NEVER, _blocked(blocked))


func _blocked(cells: Array[Vector2i]) -> Callable:
	return func(cell: Vector2i) -> bool: return cells.has(cell)
