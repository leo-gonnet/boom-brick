extends "res://tests/test_case.gd"

const C := ArenaGrid.CELL_SIZE


static func _open_grid() -> ArenaGrid:
	var grid := ArenaGrid.new()
	for y: int in ArenaGrid.HEIGHT:
		for x: int in ArenaGrid.WIDTH:
			if x == 0 or y == 0 or x == ArenaGrid.WIDTH - 1 or y == ArenaGrid.HEIGHT - 1:
				grid.set_cell(Vector2i(x, y), ArenaGrid.Cell.WALL)
	return grid


func _trace(grid: ArenaGrid, cell: Vector2i, direction: Vector2i, bombs: Dictionary = {},
		players: Dictionary[int, Vector2] = {}) -> Items.DartHit:
	return Items.trace_dart(grid, ArenaGrid.cell_to_world(cell), direction, 100.0 * C, bombs, players, cell)


func test_dart_stops_at_wall() -> void:
	var grid := _open_grid()
	var hit := _trace(grid, Vector2i(1, 1), Vector2i.RIGHT)
	check(hit.blocked and hit.victim == 0, "border wall stops it")
	check_near(hit.travelled, 12 * C - Items.DART_RADIUS - 1.5 * C, "stops at the wall face", Items.DART_STEP)


func test_dart_stops_at_brick_and_bomb() -> void:
	var grid := _open_grid()
	grid.set_cell(Vector2i(5, 3), ArenaGrid.Cell.BRICK)
	var hit := _trace(grid, Vector2i(2, 3), Vector2i.RIGHT)
	check(hit.blocked, "brick stops it")
	check(hit.travelled < 3 * C, "before the brick cell")
	var bombs := {Vector2i(2, 5): true}
	hit = _trace(grid, Vector2i(2, 2), Vector2i.DOWN, bombs)
	check(hit.blocked, "bomb stops it")
	check(hit.travelled < 3 * C - Items.DART_RADIUS, "before the bomb cell")


func test_only_keeper_darts_fly_over_blocks() -> void:
	var grid := _open_grid()
	grid.set_cell(Vector2i(3, 3), ArenaGrid.Cell.STONE)
	grid.set_cell(Vector2i(4, 3), ArenaGrid.Cell.BRICK)
	grid.set_cell(Vector2i(5, 3), ArenaGrid.Cell.ROCK)
	grid.set_cell(Vector2i(6, 3), ArenaGrid.Cell.TREE)
	var players: Dictionary[int, Vector2] = {1: ArenaGrid.cell_to_world(Vector2i(7, 3))}
	var start := Vector2i(1, 3)
	var from := ArenaGrid.cell_to_world(start)
	var hit := Items.trace_dart(grid, from, Vector2i.RIGHT, 100.0 * C, {}, players, start)
	check(hit.blocked and hit.victim == 0, "a player's dart stops at a stone")
	hit = Items.trace_dart(grid, from, Vector2i.RIGHT, 100.0 * C, {}, players, start, true)
	check_eq(hit.victim, 1, "the keeper's dart flies over stone, brick, rock and tree")
	hit = Items.trace_dart(grid, from, Vector2i.RIGHT, 100.0 * C, {Vector2i(6, 3): true}, players, start, true)
	check(hit.blocked and hit.victim == 0, "a bomb still stops the keeper's dart")
	hit = Items.trace_dart(grid, from, Vector2i.RIGHT, 100.0 * C, {}, {}, start, true)
	check(hit.blocked, "the far wall stops it")


func test_keeper_darts_fly_at_their_own_speed() -> void:
	check_near(Items.dart_speed(Keeper.OWNER_ID), Tuning.KEEPER_DART_SPEED * C, "keeper dart")
	check_near(Items.dart_speed(1), Tuning.DART_SPEED * C, "player dart")


func test_dart_ignores_its_start_cell() -> void:
	var grid := _open_grid()
	var bombs := {Vector2i(3, 3): true}
	var hit := _trace(grid, Vector2i(3, 3), Vector2i.LEFT, bombs)
	check(hit.blocked and hit.travelled > C, "the thrower's own bomb does not stop it")


func test_dart_hits_first_player() -> void:
	var grid := _open_grid()
	var players: Dictionary[int, Vector2] = {
		7: ArenaGrid.cell_to_world(Vector2i(8, 4)),
		-2: ArenaGrid.cell_to_world(Vector2i(6, 4)),
	}
	var hit := _trace(grid, Vector2i(2, 4), Vector2i.RIGHT, {}, players)
	check_eq(hit.victim, -2, "nearest player on the line is hit")
	check(not hit.blocked, "not a wall hit")
	check(hit.travelled < 4 * C, "hit before reaching the player's centre")


func test_dart_player_before_wall() -> void:
	var grid := _open_grid()
	grid.set_cell(Vector2i(6, 4), ArenaGrid.Cell.ROCK)
	var players: Dictionary[int, Vector2] = {3: ArenaGrid.cell_to_world(Vector2i(7, 4))}
	var hit := _trace(grid, Vector2i(2, 4), Vector2i.RIGHT, {}, players)
	check(hit.blocked and hit.victim == 0, "a player behind a rock is safe")
	players[3] = ArenaGrid.cell_to_world(Vector2i(5, 4))
	hit = _trace(grid, Vector2i(2, 4), Vector2i.RIGHT, {}, players)
	check_eq(hit.victim, 3, "a player before the rock is hit")


func test_dart_misses_other_lanes_and_players_behind() -> void:
	var grid := _open_grid()
	var players: Dictionary[int, Vector2] = {
		4: ArenaGrid.cell_to_world(Vector2i(6, 5)),
		5: ArenaGrid.cell_to_world(Vector2i(2, 4)) - Vector2(0.4 * C, 0.0),
	}
	var hit := _trace(grid, Vector2i(3, 4), Vector2i.RIGHT, {}, players)
	check(hit.blocked and hit.victim == 0, "next lane and behind: missed")
	players[4] = ArenaGrid.cell_to_world(Vector2i(6, 4)) + Vector2(0.0, 0.45 * C)
	hit = _trace(grid, Vector2i(3, 4), Vector2i.RIGHT, {}, players)
	check_eq(hit.victim, 4, "half in the lane: hit by proximity")


func test_dart_hits_player_standing_on_a_bomb() -> void:
	var grid := _open_grid()
	var bombs := {Vector2i(6, 4): true}
	var players: Dictionary[int, Vector2] = {3: ArenaGrid.cell_to_world(Vector2i(6, 4))}
	var hit := _trace(grid, Vector2i(2, 4), Vector2i.RIGHT, bombs, players)
	check_eq(hit.victim, 3, "the bomb does not shield the player on it")
	players[3] = ArenaGrid.cell_to_world(Vector2i(6, 4)) + Vector2(0.4 * C, 0.0)
	hit = _trace(grid, Vector2i(2, 4), Vector2i.RIGHT, bombs, players)
	check_eq(hit.victim, 3, "nor one stepping off it")
	players[3] = ArenaGrid.cell_to_world(Vector2i(7, 4))
	hit = _trace(grid, Vector2i(2, 4), Vector2i.RIGHT, bombs, players)
	check(hit.blocked and hit.victim == 0, "a player behind the bomb is safe")


func test_dart_start() -> void:
	var cell := Vector2i(3, 5)
	var shooter := ArenaGrid.cell_to_world(cell) + Vector2(0.3 * C, 0.1 * C)
	check_eq(Items.dart_start(shooter, Vector2i.RIGHT), Vector2(shooter.x, ArenaGrid.cell_to_world(cell).y),
			"along the row: level with the shooter, on the lane")
	check_eq(Items.dart_start(shooter, Vector2i.UP), Vector2(ArenaGrid.cell_to_world(cell).x, shooter.y),
			"along the column: level with the shooter, on the lane")


func test_dart_names_the_block_it_stops_at() -> void:
	var grid := _open_grid()
	grid.set_cell(Vector2i(4, 3), ArenaGrid.Cell.BRICK)
	grid.set_cell(Vector2i(3, 6), ArenaGrid.Cell.TREE)
	check_eq(_trace(grid, Vector2i(3, 3), Vector2i.RIGHT).stop_cell, Vector2i(4, 3), "brick right ahead")
	check_eq(_trace(grid, Vector2i(3, 3), Vector2i.DOWN).stop_cell, Vector2i(3, 6), "tree down the column")
	check_eq(_trace(grid, Vector2i(1, 1), Vector2i.UP).stop_cell, Vector2i(1, 0), "facing the border wall")
	var hit := _trace(grid, Vector2i(3, 3), Vector2i.LEFT, {}, {2: ArenaGrid.cell_to_world(Vector2i(2, 3))})
	check_eq(hit.stop_cell, Items.NO_CELL, "a player hit is not a block")


func test_knock_cell_knock_cells_from_the_victim() -> void:
	var grid := _open_grid()
	var shooter := Vector2i(2, 5)
	var right := Vector2i.RIGHT
	var victim := Vector2i(7, 5)
	var knocked := victim - right * Tuning.DART_KNOCK_CELLS
	check_eq(Items.knock_cell(grid, victim, victim, shooter, right, {}, {}), knocked, "dart in the victim's cell")
	check_eq(Items.knock_cell(grid, victim, Vector2i(6, 5), shooter, right, {}, {}), knocked,
			"dart stopped a cell short: still counted from the victim")
	check_eq(Items.knock_cell(grid, Vector2i(7, 6), Vector2i(6, 5), shooter, right, {}, {}), knocked,
			"victim off the lane: on the lane, knocked back")
	check_eq(Items.knock_cell(grid, Vector2i(2, 8), Vector2i(2, 8), Vector2i(2, 2), Vector2i.DOWN, {}, {}),
			Vector2i(2, 8) - Vector2i.DOWN * Tuning.DART_KNOCK_CELLS, "down a column")
	check_eq(Items.knock_cell(grid, Vector2i(3, 5), Vector2i(3, 5), shooter, right, {}, {}), shooter,
			"next to: on the shooter")
	check_eq(Items.knock_cell(grid, victim, victim, shooter, right, {}, {knocked: true}), victim - right,
			"power-up there: the nearest free cell of the way")
	check_eq(Items.knock_cell(grid, Vector2i(3, 5), Vector2i(3, 5), shooter, right, {}, {shooter: true}), shooter,
			"the whole way taken: replaces the power-up one back")


func test_knock_cell_skips_sea_and_bombs() -> void:
	var grid := _open_grid()
	var shooter := Vector2i(2, 5)
	var right := Vector2i.RIGHT
	var victim := Vector2i(7, 5)
	var knocked := victim - right * Tuning.DART_KNOCK_CELLS
	grid.set_cell(knocked, ArenaGrid.Cell.SEA)
	check_eq(Items.knock_cell(grid, victim, victim, shooter, right, {}, {}), victim - right,
			"sea there: the nearest open cell")
	check_eq(Items.knock_cell(grid, victim, victim, shooter, right, {victim - right: true}, {}),
			victim - right * (Tuning.DART_KNOCK_CELLS + 1), "bomb there too: further back")
	check_eq(Items.knock_cell(grid, Vector2i(3, 5), Vector2i(3, 5), shooter, right, {shooter: true}, {}),
			Items.NO_CELL, "shooter on a bomb right next to: nowhere")


func test_dart_end_matches_the_flight() -> void:
	var grid := _open_grid()
	grid.set_cell(Vector2i(6, 3), ArenaGrid.Cell.BRICK)
	var bombs := {Vector2i(2, 6): true}
	for shot: Array in [[Vector2i(2, 3), Vector2i.RIGHT, {}], [Vector2i(1, 1), Vector2i.RIGHT, {}],
			[Vector2i(2, 2), Vector2i.DOWN, bombs], [Vector2i(3, 5), Vector2i.UP, {}]]:
		var cell: Vector2i = shot[0]
		var direction: Vector2i = shot[1]
		var hit := _trace(grid, cell, direction, shot[2])
		var end := Items.dart_end(grid, cell, direction, shot[2])
		check_near(ArenaGrid.cell_to_world(cell).distance_to(end), hit.travelled,
				"aim ends where the dart stops from %s" % cell, Items.DART_STEP)


func test_dart_step_by_step() -> void:
	var grid := _open_grid()
	var players: Dictionary[int, Vector2] = {2: ArenaGrid.cell_to_world(Vector2i(1, 7))}
	var start := Vector2i(1, 2)
	var position := ArenaGrid.cell_to_world(start)
	var frames := 0
	var hit := Items.DartHit.new()
	while not hit.is_over() and frames < 100:
		hit = Items.trace_dart(grid, position, Vector2i.DOWN, Items.DART_SPEED_PIXELS / 60.0, {}, players, start)
		position += Vector2.DOWN * hit.travelled
		frames += 1
	check_eq(hit.victim, 2, "hit after several frames")
	check(frames > 15 and frames < 30, "about 4.4 cells at 12 cells/s: ~22 frames (got %d)" % frames)


func test_mine_arms_when_owner_leaves() -> void:
	var mine := Items.Mine.new()
	mine.cell = Vector2i(3, 3)
	var none: Array[Vector2i] = []
	var on_it: Array[Vector2i] = [Vector2i(3, 3)]
	check(not mine.update(Vector2i(3, 3), on_it), "owner on it: not armed, no blast")
	check(not mine.armed, "still disarmed")
	check(not mine.update(Vector2i(4, 3), none), "owner left: armed, nobody on it")
	check(mine.armed, "armed")
	check(mine.update(Vector2i(4, 3), on_it), "someone steps on it: blast")
	check(mine.update(Vector2i(3, 3), on_it), "the owner coming back sets it off too")
	var late := Items.Mine.new()
	late.cell = Vector2i(3, 3)
	check(not late.update(Vector2i(2, 3), none, 0.03), "owner not seen on it yet (late position): not armed")
	check(not late.update(Vector2i(3, 3), on_it, 0.03), "owner seen on it: no blast")
	check(late.update(Vector2i(4, 3), none, 0.03) == false and late.armed, "owner left after being seen: armed")
	var unseen := Items.Mine.new()
	unseen.cell = Vector2i(3, 3)
	unseen.update(Vector2i(2, 3), none, Tuning.MINE_ARM_GRACE)
	check(unseen.armed, "owner never seen on it: armed after the grace")


func test_mine_arms_when_owner_gone() -> void:
	var mine := Items.Mine.new()
	mine.cell = Vector2i(5, 5)
	var other: Array[Vector2i] = [Vector2i(5, 5)]
	check(mine.update(Items.NO_CELL, other), "dead owner: armed at once, triggered by another")


func test_can_bury() -> void:
	var grid := _open_grid()
	grid.set_flow(Vector2i(4, 4), Vector2i.RIGHT)
	var cell := Vector2i(2, 2)
	check(Items.can_bury(grid, cell, {}, {}, {}), "plain floor")
	check(not Items.can_bury(grid, Vector2i(4, 4), {}, {}, {}), "not on water")
	check(not Items.can_bury(grid, cell, {cell: true}, {}, {}), "not on a bomb")
	check(not Items.can_bury(grid, cell, {}, {cell: true}, {}), "not on a mine")
	check(not Items.can_bury(grid, cell, {}, {}, {cell: 0.3}), "not in a flame")
	check(not Items.can_bury(grid, Vector2i(0, 2), {}, {}, {}), "not in a wall")


func test_mine_explodes_like_a_bomb() -> void:
	var grid := _open_grid()
	grid.set_cell(Vector2i(5, 2), ArenaGrid.Cell.BRICK)
	var ranges: Dictionary[Vector2i, int] = {Vector2i(2, 2): 3, Vector2i(2, 4): 1}
	var result := Explosion.compute(grid, ranges, [Vector2i(2, 2)])
	check_eq(result.exploded_bombs.size(), 2, "chain to the bomb below")
	check(result.destroyed_bricks.has(Vector2i(5, 2)), "brick in range destroyed")


func test_hammer_target_and_smash() -> void:
	var grid := _open_grid()
	grid.set_cell(Vector2i(3, 2), ArenaGrid.Cell.BRICK)
	grid.set_cell(Vector2i(2, 3), ArenaGrid.Cell.ROCK)
	grid.set_cell(Vector2i(1, 2), ArenaGrid.Cell.TREE_EMPTY)
	var me := Vector2i(2, 2)
	check_eq(Items.hammer_target(me, Vector2i.RIGHT), Vector2i(3, 2), "cell in front")
	check_eq(Items.hammer_smash(grid, Vector2i(3, 2)), Items.Smash.BREAK_BRICK, "brick breaks")
	check_eq(Items.hammer_smash(grid, Vector2i(2, 3)), Items.Smash.CLEAR_BLOCK, "rock cleared")
	check_eq(Items.hammer_smash(grid, Vector2i(1, 2)), Items.Smash.NOTHING, "empty tree stays")
	grid.set_cell(Vector2i(1, 2), ArenaGrid.Cell.TREE)
	check_eq(Items.hammer_smash(grid, Vector2i(1, 2)), Items.Smash.SHAKE_TREE, "ripe tree is shaken, not cleared")
	check_eq(Items.hammer_smash(grid, Vector2i(2, 1)), Items.Smash.NOTHING, "floor: nothing")
	check_eq(Items.hammer_smash(grid, Vector2i(2, 0)), Items.Smash.NOTHING, "border wall: nothing")


func test_hammer_victims() -> void:
	var me := ArenaGrid.cell_to_world(Vector2i(2, 2))
	var front := ArenaGrid.cell_to_world(Vector2i(3, 2))
	var players: Dictionary[int, Vector2] = {
		2: front + Vector2(0.4 * C, 0.0),
		3: front + Vector2(0.6 * C, 0.0),
		4: front + Vector2(0.0, C),
		-1: front,
	}
	var victims := Items.hammer_victims(me, Vector2i.RIGHT, players)
	victims.sort()
	check_eq(victims, [-1, 2] as Array[int], "centred swing: centres within half a cell of the spot in front")


func test_hammer_victims_follow_the_swinger_off_centre() -> void:
	var me := ArenaGrid.cell_to_world(Vector2i(2, 2)) + Vector2(0.4 * C, 0.0)
	var front := ArenaGrid.cell_to_world(Vector2i(3, 2))
	var players: Dictionary[int, Vector2] = {
		2: front + Vector2(0.85 * C, 0.0),
		3: front + Vector2(-0.2 * C, 0.0),
		4: front + Vector2(C, 0.0),
	}
	var victims := Items.hammer_victims(me, Vector2i.RIGHT, players)
	victims.sort()
	check_eq(victims, [2] as Array[int], "the square moves with the swinger, across the cell border")


func test_pineapple_lands_three_cells_ahead_over_everything() -> void:
	var grid := _open_grid()
	grid.set_cell(Vector2i(3, 2), ArenaGrid.Cell.BRICK)
	grid.set_cell(Vector2i(4, 2), ArenaGrid.Cell.ROCK)
	var me := Vector2i(2, 2)
	check_eq(Items.pineapple_landing(grid, me, Vector2i.RIGHT), Vector2i(5, 2), "flies over a brick and a rock")
	check_eq(Items.pineapple_landing(grid, me, Vector2i.DOWN), Vector2i(2, 5), "3 cells down")


func test_pineapple_steps_back_from_solid_cells() -> void:
	var grid := _open_grid()
	var me := Vector2i(2, 2)
	grid.set_cell(Vector2i(5, 2), ArenaGrid.Cell.BRICK)
	check_eq(Items.pineapple_landing(grid, me, Vector2i.RIGHT), Vector2i(4, 2), "brick: one step back")
	grid.set_cell(Vector2i(4, 2), ArenaGrid.Cell.TREE)
	check_eq(Items.pineapple_landing(grid, me, Vector2i.RIGHT), Vector2i(3, 2), "tree too: two steps back")
	grid.set_cell(Vector2i(3, 2), ArenaGrid.Cell.WALL)
	check_eq(Items.pineapple_landing(grid, me, Vector2i.RIGHT), me, "all solid: own cell")
	grid.set_cell(Vector2i(4, 2), ArenaGrid.Cell.TREE_EMPTY)
	check_eq(Items.pineapple_landing(grid, me, Vector2i.RIGHT), me, "an empty tree is solid")


func test_pineapple_stays_inside_the_arena() -> void:
	var grid := _open_grid()
	check_eq(Items.pineapple_landing(grid, Vector2i(2, 2), Vector2i.UP), Vector2i(2, 1), "border: last row inside")
	check_eq(Items.pineapple_landing(grid, Vector2i(1, 1), Vector2i.LEFT), Vector2i(1, 1), "against the border: own cell")
	check_eq(Items.pineapple_landing(grid, Vector2i(10, 5), Vector2i.RIGHT), Vector2i(11, 5), "never past the right border")
	check_eq(Items.pineapple_landing(grid, Vector2i(3, 3), Vector2i.ZERO), Vector2i(3, 3), "no facing: own cell")


func test_pineapple_lands_on_water() -> void:
	var grid := _open_grid()
	grid.set_flow(Vector2i(5, 2), Vector2i.DOWN)
	check_eq(Items.pineapple_landing(grid, Vector2i(2, 2), Vector2i.RIGHT), Vector2i(5, 2), "water is a valid landing cell")


func test_pineapple_arc() -> void:
	check_near(Items.arc_height(0.0), Items.HAND_HEIGHT, "starts at hand height")
	check_near(Items.arc_height(1.0), 0.0, "lands on the ground")
	check(Items.arc_height(0.5) > Items.HAND_HEIGHT, "peaks in the middle")
	check_eq(Items.arc_ground(Vector2.ZERO, Vector2(30.0, 0.0), 0.5), Vector2(15.0, 0.0), "ground point halfway")
