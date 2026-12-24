extends "res://tests/test_case.gd"

const FROM := Vector2i(5, 5)
const FAR := 50

var _open := func(cell: Vector2i) -> bool: return not Rect2i(1, 1, 11, 9).has_point(cell)


func test_goes_for_the_nearest_goal() -> void:
	var goals: Dictionary[Vector2i, bool] = {Vector2i(5, 3): true, Vector2i(9, 5): true}
	check_eq(Crabs.step_towards(FROM, Vector2i.ZERO, goals, FAR, _open), Vector2i(5, 4), "two steps beat four")
	check_eq(Crabs.step_towards(FROM, Vector2i.ZERO, goals, 1, _open), FROM, "none within reach")


func test_walks_round_walls_and_into_a_blocked_goal() -> void:
	var goals: Dictionary[Vector2i, bool] = {Vector2i(7, 5): true}
	var walled := func(cell: Vector2i) -> bool: return cell != Vector2i(5, 4) and cell.y != 3 and cell.x != 7
	check_eq(Crabs.step_towards(FROM, Vector2i.RIGHT, goals, FAR, walled), Vector2i(5, 4), "the long way")
	check_eq(Crabs.step_towards(Vector2i(6, 5), Vector2i.UP, goals, FAR, walled), Vector2i(7, 5), "onto a bomb")


func test_goes_straight_on_a_tie() -> void:
	var goals: Dictionary[Vector2i, bool] = {Vector2i(7, 7): true}
	check_eq(Crabs.step_towards(FROM, Vector2i.RIGHT, goals, FAR, _open), Vector2i(6, 5), "keeps right")
	check_eq(Crabs.step_towards(FROM, Vector2i.DOWN, goals, FAR, _open), Vector2i(5, 6), "keeps down")


func test_wanders() -> void:
	var rng := RandomNumberGenerator.new()
	var dead_end := func(cell: Vector2i) -> bool: return cell != Vector2i(4, 5)
	check_eq(Crabs.wander(FROM, Vector2i.RIGHT, dead_end, rng), Vector2i(4, 5), "back out of a dead end")
	check_eq(Crabs.wander(FROM, Vector2i.ZERO, func(_cell: Vector2i) -> bool: return true, rng), FROM, "shut in")
	for turn: int in 20:
		check(Crabs.wander(FROM, Vector2i.RIGHT, _open, rng) != Vector2i(4, 5), "no turning back in the open")


func test_runs_after_a_rival_of_the_owner() -> void:
	var monkeys: Dictionary[int, Vector2i] = {1: Vector2i(5, 4), 2: Vector2i(5, 8), 3: Vector2i(9, 9)}
	check_eq(Crabs.pick_target(FROM, 1, monkeys, _open), 2, "the nearest but the owner")
	var wall := func(cell: Vector2i) -> bool: return _open.call(cell) or (cell.y == 6 and cell.x < 11)
	check_eq(Crabs.pick_target(Vector2i(10, 5), 1, {2: Vector2i(1, 7), 3: Vector2i(11, 7)}, wall), 3, "on foot")
	check_eq(Crabs.pick_target(FROM, 1, {1: Vector2i(5, 4)}, _open), Crabs.NOBODY, "never the owner")


func test_gets_as_near_as_it_can() -> void:
	check_eq(Crabs.approach(FROM, Vector2i.ZERO, Vector2i(9, 5), _open), Vector2i(6, 5), "straight there")
	var wall := func(cell: Vector2i) -> bool: return _open.call(cell) or cell.x == 7
	check_eq(Crabs.approach(FROM, Vector2i.ZERO, Vector2i(9, 5), wall), Vector2i(6, 5), "up to the wall")
	check_eq(Crabs.approach(Vector2i(6, 5), Vector2i.ZERO, Vector2i(9, 5), wall), Vector2i(6, 5), "waits there")


func test_sprints_at_the_end() -> void:
	check(Crabs.carry_speed(3.0) < Tuning.BASE_SPEED, "a monkey outruns it")
	check(Crabs.carry_speed(0.5) > Tuning.BASE_SPEED, "until the end")


func test_the_blast_grows_up_to_a_cap() -> void:
	check_eq([1, 4, 5, 7].map(Crabs.carried_range), [3, 5, 5, 7], "never smaller than it was")


func test_comes_out_away_from_monkeys() -> void:
	var cells := Crabs.spawn_cells([Vector2i(1, 1)] as Array[Vector2i], _open)
	check(not cells.has(Vector2i(2, 2)) and cells.has(Vector2i(2, 3)), "three steps away")
	check(Crabs.spawn_cells([], func(cell: Vector2i) -> bool: return cell != FROM).is_empty(), "never shut in")
