extends "res://tests/test_case.gd"


func test_visits_follow_the_round_clock() -> void:
	check_near(Keeper.visit_time(0), Tuning.KEEPER_FIRST, "first visit")
	check_near(Keeper.visit_time(2), Tuning.KEEPER_FIRST + 2.0 * Tuning.KEEPER_INTERVAL, "third visit")
	check_near(Keeper.plan_time(0), Tuning.KEEPER_FIRST - Tuning.KEEPER_WARNING, "announced a warning before")
	check_eq(Keeper.planned_by(0.0), 0, "none at go")
	check_eq(Keeper.planned_by(Keeper.plan_time(0) - 0.01), 0, "none just before the first warning")
	check_eq(Keeper.planned_by(Keeper.plan_time(0)), 1, "first announced on time")
	check_eq(Keeper.planned_by(Keeper.plan_time(2) + 0.5), 3, "three after the third")
	check_near(Keeper.shot_time(1, 2), Keeper.visit_time(1) + 2.0 * Tuning.KEEPER_DART_GAP, "third dart")
	check_near(Keeper.land_time(0), Tuning.KEEPER_FIRST + Tuning.KEEPER_THROW_FLIGHT, "bananas land after the flight")


func test_post_is_a_side_wall_with_an_open_cell_in_front() -> void:
	var grid := _border_only()
	for y: int in range(1, ArenaGrid.HEIGHT - 1):
		if y != 4:
			grid.set_cell(Vector2i(1, y), ArenaGrid.Cell.ROCK)
			grid.set_cell(Vector2i(ArenaGrid.WIDTH - 2, y), ArenaGrid.Cell.BRICK)
	var rng := RandomNumberGenerator.new()
	for seed_value: int in 20:
		rng.seed = seed_value
		var post := Keeper.pick_post(grid, rng)
		check(Keeper.is_valid_post(post), "seed %d: on a side wall (%s)" % [seed_value, post])
		check_eq(post.y, 4, "seed %d: only row 4 is open" % seed_value)
	check_eq(Keeper.direction(Vector2i(0, 4)), Vector2i.RIGHT, "left wall shoots right")
	check_eq(Keeper.direction(Vector2i(ArenaGrid.WIDTH - 1, 4)), Vector2i.LEFT, "right wall shoots left")
	check(not Keeper.is_valid_post(Vector2i(0, 0)), "not a corner")
	check(not Keeper.is_valid_post(Vector2i(3, 4)), "not inside the arena")


func test_dart_starts_in_the_wall_cell() -> void:
	var post := Vector2i(ArenaGrid.WIDTH - 1, 5)
	check_eq(ArenaGrid.world_to_cell(Keeper.dart_start(post)), post, "a block in front stops the dart")


func test_lane_stops_at_bricks_blocks_and_bombs() -> void:
	var grid := _border_only()
	var post := Vector2i(0, 3)
	check_eq(Keeper.lane(grid, post).size(), Keeper.RANGE, "open row: the whole row")
	grid.set_cell(Vector2i(5, 3), ArenaGrid.Cell.ROCK)
	check_eq(Keeper.lane(grid, post).size(), 4, "a rock stops it")
	grid.set_cell(Vector2i(3, 3), ArenaGrid.Cell.BRICK)
	check_eq(Keeper.lane(grid, post).size(), 2, "a brick stops it")
	check_eq(Keeper.lane(grid, post, {Vector2i(2, 3): true}).size(), 1, "a bomb stops it")
	check_eq(Keeper.lane(grid, Vector2i(ArenaGrid.WIDTH - 1, 3))[0], Vector2i(ArenaGrid.WIDTH - 2, 3),
			"right wall: starts next to the keeper")


func test_lane_and_post_go_over_stones() -> void:
	var grid := _border_only()
	var post := Vector2i(0, 3)
	for x: int in [1, 2, 5]:
		grid.set_cell(Vector2i(x, 3), ArenaGrid.Cell.STONE)
	var lane := Keeper.lane(grid, post)
	check_eq(lane[0], Vector2i(3, 3), "over the stones, first open cell")
	check_eq(lane.size(), Keeper.RANGE - 3, "stone cells left out")
	check(not lane.has(Vector2i(5, 3)), "no stone in the lane")
	# Sudden death closed the whole rim: only row 3 still has an open cell.
	for y: int in range(1, ArenaGrid.HEIGHT - 1):
		for x: int in range(1, ArenaGrid.WIDTH - 1):
			if y != 3:
				grid.set_cell(Vector2i(x, y), ArenaGrid.Cell.STONE)
	var rng := RandomNumberGenerator.new()
	for seed_value: int in 10:
		rng.seed = seed_value
		check_eq(Keeper.pick_post(grid, rng).y, 3, "seed %d: the row with open cells" % seed_value)


func test_feed_cells_are_free_floor() -> void:
	var rng := RandomNumberGenerator.new()
	for seed_value: int in 20:
		rng.seed = seed_value
		var grid := MapGen.generate(MapGen.Kind.ZOO, rng)
		var bombs := {Vector2i(1, 1): true}
		var power_ups := {Vector2i(1, 2): true}
		var cells := Keeper.pick_feed_cells(grid, bombs, power_ups, rng)
		check(cells.size() >= Tuning.KEEPER_FEED_MIN and cells.size() <= Tuning.KEEPER_FEED_MAX,
				"seed %d: 2 or 3 bananas (%d)" % [seed_value, cells.size()])
		var seen := {}
		for cell: Vector2i in cells:
			check(Keeper.can_land(grid, cell, bombs, power_ups), "seed %d: %s is free floor" % [seed_value, cell])
			check(not seen.has(cell), "seed %d: %s only once" % [seed_value, cell])
			seen[cell] = true
	var full := _border_only()
	for y: int in range(1, ArenaGrid.HEIGHT - 1):
		for x: int in range(1, ArenaGrid.WIDTH - 1):
			full.set_cell(Vector2i(x, y), ArenaGrid.Cell.BRICK)
	full.set_cell(Vector2i(6, 5), ArenaGrid.Cell.FLOOR)
	check_eq(Keeper.pick_feed_cells(full, {}, {}, rng), [Vector2i(6, 5)] as Array[Vector2i], "one free cell: one banana")


func test_mood_mixes_feeding_and_anger() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	var feeds := 0
	for index: int in 400:
		if Keeper.pick_mood(rng) == Keeper.Mood.FEED:
			feeds += 1
	check_near(feeds / 400.0, Tuning.KEEPER_FEED_CHANCE, "feeding share", 0.08)


func test_sleep_wears_off() -> void:
	var stats := PlayerStats.new()
	check(not stats.is_asleep(), "awake at start")
	stats.sleep_left = Tuning.SLEEP_TIME
	check(stats.is_asleep(), "asleep after a hit")
	stats.reset()
	check(not stats.is_asleep(), "reset wakes up")


func _border_only() -> ArenaGrid:
	var grid := ArenaGrid.new()
	for y: int in ArenaGrid.HEIGHT:
		for x: int in ArenaGrid.WIDTH:
			if x == 0 or y == 0 or x == ArenaGrid.WIDTH - 1 or y == ArenaGrid.HEIGHT - 1:
				grid.set_cell(Vector2i(x, y), ArenaGrid.Cell.WALL)
	return grid
