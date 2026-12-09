extends "res://tests/test_case.gd"

const CELL := ArenaGrid.CELL_SIZE

var _grid: ArenaGrid


func _init() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 4
	_grid = MapGen.generate(MapGen.Kind.RIVER, rng)
	for cell: Vector2i in MapGen.river_cells():
		for direction: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
			if _grid.get_cell(cell + direction) == ArenaGrid.Cell.BRICK:
				_grid.set_cell(cell + direction, ArenaGrid.Cell.FLOOR)


func test_player_drifts_around_the_loop() -> void:
	var solid := Movement.solid_check(_grid, {})
	var loop := MapGen.river_cells()
	var pos := ArenaGrid.cell_to_world(loop[0])
	var visited := {}
	for frame: int in roundi(loop.size() / Conveyor.SPEED * 60.0):
		pos = Conveyor.drift(_grid, pos, 1.0 / 60.0, solid)
		visited[ArenaGrid.world_to_cell(pos)] = true
		check(not Movement.collides(pos, solid), "never inside a block")
	check_eq(visited.size(), loop.size(), "went round every water cell")
	check(_grid.is_water(ArenaGrid.world_to_cell(pos)), "still on the water")


func test_drift_speed_and_land() -> void:
	var solid := Movement.solid_check(_grid, {})
	var start := ArenaGrid.cell_to_world(MapGen.river_cells()[1])
	check_eq(Conveyor.drift(_grid, start, 0.5, solid), start + Vector2(0.5 * Conveyor.SPEED_PIXELS, 0.0),
			"top row flows right at the conveyor speed")
	var land := ArenaGrid.cell_to_world(ArenaGrid.spawn_cells()[0])
	check_eq(Conveyor.drift(_grid, land, 0.5, solid), land, "no current on land")


func test_drift_does_not_pull_back_to_the_lane() -> void:
	var solid := Movement.solid_check(_grid, {})
	var start := ArenaGrid.cell_to_world(MapGen.river_cells()[1]) + Vector2(0.0, 10.0)
	var drifted := Conveyor.drift(_grid, start, 0.1, solid)
	check_near(drifted.y, start.y, "keeps its side offset, so walking out is not slowed", 0.01)
	check(drifted.x > start.x, "still carried downstream")


func test_drift_stops_when_blocked() -> void:
	var loop := MapGen.river_cells()
	var bombs := {loop[2]: true}
	var solid := Movement.solid_check(_grid, bombs)
	var pos := ArenaGrid.cell_to_world(loop[1])
	for frame: int in 120:
		pos = Conveyor.drift(_grid, pos, 1.0 / 60.0, solid)
	check_near(pos.x, ArenaGrid.cell_to_world(loop[1]).x, "stopped on the cell centre before the bomb", 0.01)


func test_next_cell() -> void:
	var loop := MapGen.river_cells()
	var taken := {}
	var is_taken := func(cell: Vector2i) -> bool: return taken.has(cell)
	for index: int in loop.size():
		check_eq(Conveyor.next_cell(_grid, loop[index], is_taken), loop[(index + 1) % loop.size()], "downstream")
	taken[loop[3]] = true
	check_eq(Conveyor.next_cell(_grid, loop[2], is_taken), loop[2], "waits behind a taken cell")
	var land := ArenaGrid.spawn_cells()[0]
	check_eq(Conveyor.next_cell(_grid, land, is_taken), land, "land does not move")
