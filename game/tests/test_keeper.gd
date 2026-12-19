extends "res://tests/test_case.gd"


func test_visits_follow_the_round_clock() -> void:
	check_near(Keeper.visit_time(0), Tuning.KEEPER_FIRST, "first visit")
	check_near(Keeper.visit_time(2), Tuning.KEEPER_FIRST + 2.0 * Tuning.KEEPER_INTERVAL, "third visit")
	check_near(Keeper.plan_time(0), Tuning.KEEPER_FIRST - Tuning.KEEPER_WARNING, "announced a warning before")
	check_eq(Keeper.planned_by(0.0), 0, "none at go")
	check_eq(Keeper.planned_by(Keeper.plan_time(0) - 0.01), 0, "none just before the first warning")
	check_eq(Keeper.planned_by(Keeper.plan_time(0)), 1, "first announced on time")
	check_eq(Keeper.planned_by(Keeper.plan_time(2) + 0.5), 3, "three after the third")
	check_near(Keeper.land_time(0), Tuning.KEEPER_FIRST + Tuning.KEEPER_THROW_FLIGHT, "bananas land after the flight")


func test_post_is_a_side_wall_with_an_open_cell_in_front() -> void:
	var grid := _border_only()
	for y: int in range(1, ArenaGrid.HEIGHT - 1):
		if y != 4:
			for x: int in range(1, ArenaGrid.WIDTH - 1):
				grid.set_cell(Vector2i(x, y), ArenaGrid.Cell.ROCK)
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


func test_lane_goes_over_blocks_and_stops_at_bombs() -> void:
	var grid := _border_only()
	var post := Vector2i(0, 3)
	check_eq(Keeper.lane(grid, post).size(), Keeper.RANGE, "open row: the whole row")
	grid.set_cell(Vector2i(3, 3), ArenaGrid.Cell.BRICK)
	grid.set_cell(Vector2i(5, 3), ArenaGrid.Cell.ROCK)
	grid.set_cell(Vector2i(7, 3), ArenaGrid.Cell.TREE)
	var lane := Keeper.lane(grid, post)
	check_eq(lane.size(), Keeper.RANGE - 3, "over brick, rock and tree, their cells left out")
	check(not lane.has(Vector2i(5, 3)), "no rock in the lane")
	check_eq(lane[lane.size() - 1], Vector2i(ArenaGrid.WIDTH - 2, 3), "up to the far wall")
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


func test_aims_from_a_wall_that_reaches_a_player() -> void:
	var grid := _border_only()
	grid.set_cell(Vector2i(4, 6), ArenaGrid.Cell.ROCK)
	var left := Vector2i(0, 6)
	var right := Vector2i(ArenaGrid.WIDTH - 1, 6)
	var player: Array[Vector2i] = [Vector2i(6, 6)]
	check_eq(_aims(grid, player), [left, right] as Array[Vector2i], "his row, from either wall, over the rock")
	check_eq(_aims(grid, player, {Vector2i(2, 6): true}), [right] as Array[Vector2i], "a bomb shields one side")
	var both := {Vector2i(2, 6): true, Vector2i(10, 6): true}
	var off_centre: Array[Vector2i] = [Vector2i(8, 6)]
	check_eq(_aims(grid, off_centre, both), [left] as Array[Vector2i], "shielded on both sides: from the farther wall")
	check_eq(_aims(grid, [] as Array[Vector2i]), [Keeper.NO_POST] as Array[Vector2i], "no player: no shot")


func test_never_aims_point_blank() -> void:
	var grid := _border_only()
	var right := Vector2i(ArenaGrid.WIDTH - 1, 6)
	var close: Array[Vector2i] = [Vector2i(Tuning.KEEPER_MIN_DISTANCE - 1, 6)]
	check_eq(_aims(grid, close), [right] as Array[Vector2i], "too close to one wall: the other wall")
	check_eq(_aims(grid, close, {Vector2i(5, 6): true}), [right] as Array[Vector2i],
			"too close and shielded from the other wall: still from the other wall")
	var two: Array[Vector2i] = [Vector2i(6, 6), Vector2i(1, 6)]
	check_eq(_aims(grid, two), [right] as Array[Vector2i], "no wall where another player stands too close")


func test_mad_visit_aims_briefly_then_fires_and_leaves() -> void:
	check_near(Keeper.aim_time(0), Tuning.KEEPER_FIRST - Tuning.KEEPER_AIM, "aims just before his visit")
	check(Keeper.plan_time(0) < Keeper.aim_time(0), "picks his lane after the visit is planned")
	check(Keeper.plan_time(0) < Keeper.aim_send_time(0) and Keeper.aim_send_time(0) < Keeper.aim_time(0),
			"his aim goes out before he shows it, after the visit is planned")
	check_near(Keeper.arrive_time(0, Keeper.Mood.MAD), Keeper.aim_time(0), "mad: shows up as he aims")
	check_near(Keeper.arrive_time(0, Keeper.Mood.FEED), Keeper.plan_time(0), "feeding: shows up with the warning")
	check_near(Keeper.leave_time(0, Keeper.Mood.MAD), Keeper.visit_time(0) + Tuning.KEEPER_MAD_LINGER, "after the shot")
	check_near(Keeper.leave_time(0, Keeper.Mood.FEED), Keeper.land_time(0) + Tuning.KEEPER_FEED_LINGER,
			"after feeding")
	check(Keeper.leave_time(0, Keeper.Mood.FEED) < Keeper.plan_time(1), "gone before the next visit")


func test_dart_arrival_matches_the_real_dart() -> void:
	var grid := _border_only()
	for post: Vector2i in [Vector2i(0, 5), Vector2i(ArenaGrid.WIDTH - 1, 5)]:
		for x: int in range(1, ArenaGrid.WIDTH - 1):
			var cell := Vector2i(x, 5)
			var players: Dictionary[int, Vector2] = {1: ArenaGrid.cell_to_world(cell)}
			var hit := Items.trace_dart(grid, Keeper.dart_start(post), Keeper.direction(post), Items.DART_MAX_DISTANCE,
					{}, players, post, true)
			check_near(Keeper.dart_arrival(post, cell), hit.travelled / Keeper.DART_SPEED_PIXELS,
					"%s to %s" % [post, cell], Items.DART_STEP / Keeper.DART_SPEED_PIXELS)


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


func _aims(grid: ArenaGrid, players: Array[Vector2i], bombs: Dictionary = {}) -> Array[Vector2i]:
	var posts: Array[Vector2i] = []
	var rng := RandomNumberGenerator.new()
	for seed_value: int in 20:
		rng.seed = seed_value
		var post := Keeper.aim_post(grid, players, rng, bombs)
		if not posts.has(post):
			posts.append(post)
	posts.sort()
	return posts
