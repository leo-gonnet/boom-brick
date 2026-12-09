extends "res://tests/test_case.gd"


func test_shots_alternate_on_a_fixed_clock() -> void:
	check_eq(Cannons.cell(0), Vector2i(0, 3), "first shot: left cannon")
	check_eq(Cannons.direction(0), Vector2i.RIGHT, "left cannon fires right")
	check_eq(Cannons.cell(1), Vector2i(ArenaGrid.WIDTH - 1, 7), "second shot: right cannon")
	check_eq(Cannons.direction(1), Vector2i.LEFT, "right cannon fires left")
	check_eq(Cannons.cell(2), Cannons.cell(0), "then left again")
	check_near(Cannons.fire_time(0), Tuning.CANNON_FIRST, "first shot time")
	check_near(Cannons.fire_time(3), Tuning.CANNON_FIRST + 3.0 * Tuning.CANNON_INTERVAL, "fourth shot time")
	check_eq(Cannons.fired_by(0.0), 0, "none at go")
	check_eq(Cannons.fired_by(Tuning.CANNON_FIRST - 0.01), 0, "none just before the first")
	check_eq(Cannons.fired_by(Cannons.fire_time(0)), 1, "first on time")
	check_eq(Cannons.fired_by(Cannons.fire_time(2) + 0.5), 3, "three after the third")


func test_lane_stops_at_first_brick_but_flies_over_rocks() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var grid := MapGen.generate(MapGen.Kind.PIRATE, rng)
	var row := Cannons.cell(0).y
	for x: int in range(1, ArenaGrid.WIDTH - 1):
		grid.set_cell(Vector2i(x, row), ArenaGrid.Cell.FLOOR)
	check_eq(Cannons.lane(grid, 0).size(), Cannons.RANGE, "open row: the whole row")
	grid.set_cell(Vector2i(4, row), ArenaGrid.Cell.BRICK)
	var lane := Cannons.lane(grid, 0)
	check_eq(lane.size(), 3, "stops before the brick")
	check_eq(lane[0], Vector2i(1, row), "starts next to the cannon")
	grid.set_cell(Vector2i(4, row), ArenaGrid.Cell.FLOOR)
	grid.set_cell(Vector2i(5, row), ArenaGrid.Cell.ROCK)
	lane = Cannons.lane(grid, 0)
	check_eq(lane.size(), Cannons.RANGE, "passes the rock")


func _border_only() -> ArenaGrid:
	var grid := ArenaGrid.new()
	for y: int in ArenaGrid.HEIGHT:
		for x: int in ArenaGrid.WIDTH:
			if x == 0 or y == 0 or x == ArenaGrid.WIDTH - 1 or y == ArenaGrid.HEIGHT - 1:
				grid.set_cell(Vector2i(x, y), ArenaGrid.Cell.WALL)
	return grid


func test_shot_burns_like_a_long_bomb() -> void:
	var grid := _border_only()
	var cannon := Cannons.cell(1)
	grid.set_cell(Vector2i(3, cannon.y), ArenaGrid.Cell.BRICK)
	var ranges: Dictionary[Vector2i, int] = {cannon: Cannons.RANGE}
	var result := Explosion.compute(grid, ranges, [cannon] as Array[Vector2i])
	check(result.destroyed_bricks.has(Vector2i(3, cannon.y)), "breaks the first brick")
	check(not result.has_flame(Vector2i(ArenaGrid.WIDTH - 2, cannon.y - 1)), "nothing outside the row")
	for cell: Vector2i in Cannons.lane(grid, 1):
		check(result.has_flame(cell), "lane %s burns" % cell)


func test_bomb_in_the_row_takes_the_shot() -> void:
	var grid := _border_only()
	var cannon := Cannons.cell(1)
	var bomb := Vector2i(8, cannon.y)
	var ranges: Dictionary[Vector2i, int] = {cannon: Cannons.RANGE, bomb: 1}
	var result := Explosion.compute(grid, ranges, [cannon] as Array[Vector2i])
	check(result.exploded_bombs.has(bomb), "sets the bomb off")
	check(result.has_flame(bomb + Vector2i.LEFT), "the bomb burns its own range")
	check(not result.has_flame(bomb + Vector2i.LEFT * 2), "the shot stops at the bomb")


func test_lane_stops_at_a_resting_bomb_like_the_shot() -> void:
	var grid := _border_only()
	var cannon := Cannons.cell(1)
	var bomb := Vector2i(8, cannon.y)
	var bombs: Dictionary[Vector2i, bool] = {bomb: true}
	var lane := Cannons.lane(grid, 1, bombs)
	check_eq(lane[lane.size() - 1], bomb, "the lane ends on the bomb")
	var ranges: Dictionary[Vector2i, int] = {cannon: Cannons.RANGE, bomb: 0}
	var result := Explosion.compute(grid, ranges, [cannon] as Array[Vector2i])
	for cell: Vector2i in lane:
		check(result.has_flame(cell), "lane %s burns" % cell)
	check(not result.has_flame(bomb + Vector2i.LEFT), "nothing past the bomb")


func test_shot_passes_rocks_without_breaking_them() -> void:
	var grid := _border_only()
	var cannon := Cannons.cell(0)
	var rock := Vector2i(4, cannon.y)
	grid.set_cell(rock, ArenaGrid.Cell.ROCK)
	grid.set_cell(Vector2i(8, cannon.y), ArenaGrid.Cell.BRICK)
	var ranges: Dictionary[Vector2i, int] = {cannon: Cannons.RANGE}
	var result := Explosion.compute(grid, ranges, [cannon] as Array[Vector2i])
	check(result.has_flame(rock + Vector2i.RIGHT), "the flame goes on behind the rock")
	check(result.destroyed_bricks.has(Vector2i(8, cannon.y)), "and breaks the next brick")
	check_eq(grid.get_cell(rock), ArenaGrid.Cell.ROCK, "the rock stays")
	for cell: Vector2i in Cannons.lane(grid, 0):
		check(result.has_flame(cell), "lane %s burns" % cell)


func test_bomb_flame_still_stops_at_rocks() -> void:
	var grid := _border_only()
	var bomb := Vector2i(3, 3)
	grid.set_cell(Vector2i(4, 3), ArenaGrid.Cell.ROCK)
	var ranges: Dictionary[Vector2i, int] = {bomb: 4}
	var result := Explosion.compute(grid, ranges, [bomb] as Array[Vector2i])
	check(not result.has_flame(Vector2i(5, 3)), "a bomb flame stops at the rock")
