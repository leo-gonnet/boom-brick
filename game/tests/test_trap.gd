extends "res://tests/test_case.gd"

const ArenaHelper := preload("res://tests/arena_helper.gd")
const STEP := 0.5
const START := Vector2(1.5, 5.5) * ArenaGrid.CELL_SIZE
const NO_BLOCKS: Dictionary[Vector2i, bool] = {}


## A corridor along y = 5 from the left wall to x = 8, rocks above and below.
func _corridor() -> ArenaGrid:
	var grid := ArenaGrid.new()
	for y: int in ArenaGrid.HEIGHT:
		for x: int in ArenaGrid.WIDTH:
			if x == 0 or y == 0 or x == ArenaGrid.WIDTH - 1 or y == ArenaGrid.HEIGHT - 1:
				grid.set_cell(Vector2i(x, y), ArenaGrid.Cell.WALL)
	for x: int in range(1, 9):
		grid.set_cell(Vector2i(x, 4), ArenaGrid.Cell.ROCK)
		grid.set_cell(Vector2i(x, 6), ArenaGrid.Cell.ROCK)
	return grid


func _bomb(cell: Vector2i, flame_range: int, time_left: float) -> BotBrain.BombInfo:
	var info := BotBrain.BombInfo.new()
	info.cell = cell
	info.flame_range = flame_range
	info.time_left = time_left
	return info


func _danger(grid: ArenaGrid, bombs: Array[BotBrain.BombInfo]) -> Dictionary[Vector2i, PackedVector2Array]:
	var flames: Dictionary[Vector2i, float] = {}
	return BotDanger.danger_map(grid, Trap.threats(bombs, [] as Array[BotBrain.BombInfo]), flames)


func test_own_bomb_with_a_way_out() -> void:
	var grid := _corridor()
	var danger := _danger(grid, [_bomb(Vector2i(1, 5), 2, 4.0)] as Array[BotBrain.BombInfo])
	check(Trap.can_escape(grid, danger, START, STEP, NO_BLOCKS), "runs out of the corridor")


func test_enemy_bomb_seals_the_corridor() -> void:
	var grid := _corridor()
	var bombs: Array[BotBrain.BombInfo] = [_bomb(Vector2i(1, 5), 2, 4.0), _bomb(Vector2i(3, 5), 2, 3.0)]
	var blocked: Dictionary[Vector2i, bool] = {Vector2i(3, 5): true}
	check(not Trap.can_escape(grid, _danger(grid, bombs), START, STEP, blocked), "the way out is a bomb")


func test_kicking_the_seal_away_opens_the_corridor() -> void:
	var grid := _corridor()
	var bombs: Array[BotBrain.BombInfo] = [_bomb(Vector2i(1, 5), 2, 3.0), _bomb(Vector2i(8, 5), 2, 2.0)]
	var blocked: Dictionary[Vector2i, bool] = {Vector2i(8, 5): true}
	check(Trap.can_escape(grid, _danger(grid, bombs), START, STEP, blocked), "the seal slid to the far end")


func test_too_slow_to_outrun_the_blast() -> void:
	var grid := _corridor()
	var danger := _danger(grid, [_bomb(Vector2i(2, 5), 4, 1.0)] as Array[BotBrain.BombInfo])
	check(Trap.can_escape(grid, danger, START, 0.1, NO_BLOCKS), "fast: out in time")
	check(not Trap.can_escape(grid, danger, START, 0.5, NO_BLOCKS), "slow: caught in the corridor")


func test_a_calm_start_is_safe() -> void:
	var grid := _corridor()
	var danger := _danger(grid, [_bomb(Vector2i(8, 5), 1, 1.0)] as Array[BotBrain.BombInfo])
	check(Trap.can_escape(grid, danger, START, STEP, NO_BLOCKS), "out of reach")


func test_the_start_cell_burns_before_the_player_is_off_it() -> void:
	var grid := _corridor()
	grid.set_cell(Vector2i(1, 4), ArenaGrid.Cell.FLOOR)
	var blocked: Dictionary[Vector2i, bool] = {Vector2i(1, 4): true}
	var late := _danger(grid, [_bomb(Vector2i(1, 4), 1, 0.6)] as Array[BotBrain.BombInfo])
	var early := _danger(grid, [_bomb(Vector2i(1, 4), 1, 0.2)] as Array[BotBrain.BombInfo])
	check(Trap.can_escape(grid, late, START, STEP, blocked), "off the start before the blast")
	check(not Trap.can_escape(grid, early, START, STEP, blocked), "still half on the start")


func test_a_player_past_a_cell_edge_is_further_from_safety() -> void:
	var grid := _corridor()
	var danger := _danger(grid, [_bomb(Vector2i(1, 5), 6, 2.9)] as Array[BotBrain.BombInfo])
	var centre := Vector2(2.5, 5.5) * ArenaGrid.CELL_SIZE
	var edge := Vector2(2.0, 5.5) * ArenaGrid.CELL_SIZE + Vector2.RIGHT
	check(Trap.can_escape(grid, danger, centre, STEP, NO_BLOCKS), "from the centre: out in time")
	check(not Trap.can_escape(grid, danger, edge, STEP, NO_BLOCKS), "from the far edge: caught in the corridor")


func test_confusion_wears_off_on_the_way_out() -> void:
	var grid := _corridor()
	var danger := _danger(grid, [_bomb(Vector2i(1, 5), 7, 3.0)] as Array[BotBrain.BombInfo])
	check(Trap.can_escape(grid, danger, START, 0.25, NO_BLOCKS, 1.0, 2.0), "slow for a second, then out in time")
	check(not Trap.can_escape(grid, danger, START, 0.25, NO_BLOCKS, 3.0, 2.0), "slow too long: caught")


func test_waits_for_a_flame_to_die_down() -> void:
	var grid := _corridor()
	var flames: Dictionary[Vector2i, float] = {Vector2i(3, 5): 0.8}
	var bombs: Dictionary[Vector2i, BotBrain.BombInfo] = {Vector2i(1, 5): _bomb(Vector2i(1, 5), 7, 4.0)}
	check(Trap.can_escape(grid, BotDanger.danger_map(grid, bombs, flames), START, 0.25, NO_BLOCKS),
			"waits next to the flame, then runs out")


func test_a_tunnel_is_a_way_out() -> void:
	var grid := _corridor()
	var bombs: Array[BotBrain.BombInfo] = [_bomb(Vector2i(1, 5), 2, 3.0), _bomb(Vector2i(3, 5), 2, 3.0)]
	var blocked: Dictionary[Vector2i, bool] = {Vector2i(3, 5): true}
	var danger := _danger(grid, bombs)
	var open: Dictionary[Vector2i, Vector2] = {Vector2i(2, 5): Vector2(0.0, 9.0), Vector2i(10, 5): Vector2(0.0, 9.0)}
	var closing: Dictionary[Vector2i, Vector2] = {Vector2i(2, 5): Vector2(0.0, 0.5), Vector2i(10, 5): Vector2(0.0, 0.5)}
	check(Trap.can_escape(grid, danger, START, STEP, blocked, 0.0, 0.0, Trap.uncorked(open, bombs)), "rides away")
	check(not Trap.can_escape(grid, danger, START, STEP, blocked, 0.0, 0.0, closing), "the vent closes too soon")
	bombs.append(_bomb(Vector2i(10, 5), 1, 4.0))
	check(not Trap.can_escape(grid, danger, START, STEP, blocked, 0.0, 0.0, Trap.uncorked(open, bombs)),
			"a bomb on the far end corks it")


func test_walks_past_a_vent_while_its_far_end_burns() -> void:
	var grid := ArenaHelper.from_rows([
		"RRRRRRRRRRR", "RRRRRRRRRRR", "RRRRRRRRRRR", "RRRRRRRRRRR", "...RRRRR...",
		"RRRRRRRRRRR", "RRRRRRRRRRR", "RRRRRRRRRRR", "RRRRRRRRRRR"] as Array[String])
	var danger: Dictionary[Vector2i, PackedVector2Array] = {
		Vector2i(3, 5): PackedVector2Array([Vector2(1.0, INF)]),
		Vector2i(2, 5): PackedVector2Array([Vector2(1.0, INF)]),
		Vector2i(10, 5): PackedVector2Array([Vector2(0.0, INF)]),
	}
	var open: Dictionary[Vector2i, Vector2] = {Vector2i(2, 5): Vector2(0.0, 9.0), Vector2i(10, 5): Vector2(0.0, 9.0)}
	check(Trap.can_escape(grid, danger, ArenaGrid.cell_to_world(Vector2i(3, 5)), STEP, NO_BLOCKS, 0.0, 0.0, open),
			"past the vent to the calm cell")


func test_a_rekeyed_seat_keeps_its_seals() -> void:
	var sealed_by: Dictionary[int, int] = {2: 1, 1: 3}
	var sealed_until: Dictionary[int, float] = {2: 5.0, 1: 6.0}
	Trap.rekey(sealed_by, sealed_until, 1, 7)
	check_eq(sealed_by, {2: 7, 7: 3} as Dictionary[int, int], "credit and seal follow the seat")
	check_eq(sealed_until, {2: 5.0, 7: 6.0} as Dictionary[int, float], "until follows the sealed seat")


func test_threats_keep_the_first_blast_on_a_cell() -> void:
	var late := _bomb(Vector2i(4, 4), 1, 3.0)
	var early := _bomb(Vector2i(4, 4), 2, 1.0)
	var merged := Trap.threats([late] as Array[BotBrain.BombInfo], [early] as Array[BotBrain.BombInfo])
	check_eq(merged.size(), 1, "one cell")
	check(merged[Vector2i(4, 4)] == early, "the pineapple landing first")
