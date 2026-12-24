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


func test_speeds_up_but_a_monkey_outruns_it() -> void:
	check(Crabs.carry_speed(1.0) > Crabs.carry_speed(3.0), "faster as the fuse burns")
	check(Crabs.carry_speed(0.0) < Tuning.BASE_SPEED, "slower than a monkey")
