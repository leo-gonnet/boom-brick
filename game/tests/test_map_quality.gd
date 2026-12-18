extends "res://tests/test_case.gd"

const ArenaHelper := preload("res://tests/arena_helper.gd")
const MapMetrics := preload("res://tests/map_metrics.gd")

## Narrow ring roads.
const MAZE: Array[String] = [
	"..bbRRRbb..",
	".RRbRRRbRR.",
	"bRRb...bRRb",
	"bRRRR.RRRRb",
	"b.b.....b.b",
	"bRRRR.RRRRb",
	"bRTb...bRRb",
	".RRbRRRbRR.",
	"..bbRRRbb..",
]


func test_open_arena() -> void:
	var cells := MapQuality.cells_of(ArenaHelper.open_arena())
	check_eq(MapQuality.contact_seconds(cells), PackedFloat64Array([4.5, 2.5, 2.0, 2.0, 2.5, 4.5]), "walking time only")
	check_eq(MapQuality.open_squares(cells), 80, "every 2x2 square is open")
	check_eq(MapQuality.chokes(cells), 0, "no choke")
	check_eq(MapMetrics.worst_escape(cells), 2, "any corner of the cross is two steps away")
	check_near(MapMetrics.corridor_share(cells), 4.0 / 99.0, "only the four corners", 0.001)


func test_maze() -> void:
	var cells := MapQuality.cells_of(ArenaHelper.from_rows(MAZE))
	check_eq(MapQuality.contact_seconds(cells), PackedFloat64Array([22.5, 21.5, 13.25, 13.25, 21.5, 22.5]), "digging time")
	check_eq(MapQuality.open_squares(cells), 0, "nowhere to turn around")
	check_eq(MapMetrics.worst_escape(cells), 5, "long way out of a blast")
	check_eq(MapMetrics.deadly_starts(cells), 4, "a short start with one exit kills")


func test_chokes() -> void:
	var grid := ArenaHelper.open_arena()
	for y: int in range(1, ArenaGrid.HEIGHT - 1):
		if y != 5:
			grid.set_cell(Vector2i(6, y), ArenaGrid.Cell.ROCK)
	check_eq(MapQuality.chokes(MapQuality.cells_of(grid)), 3, "the door and the cell on each side")
	grid.set_cell(Vector2i(6, 6), ArenaGrid.Cell.BRICK)
	check_eq(MapQuality.chokes(MapQuality.cells_of(grid)), 0, "a brick is a second door")


func test_nooks_are_filled_in() -> void:
	var grid := ArenaHelper.open_arena()
	for cell: Vector2i in [Vector2i(1, 2), Vector2i(2, 2)]:
		grid.set_cell(cell, ArenaGrid.Cell.ROCK)
	var filled := MapQuality.without_nooks(MapQuality.cells_of(grid))
	check_eq(MapMetrics.nook_cells(MapQuality.cells_of(grid)), 2, "a dead end of two cells")
	for x: int in [1, 2]:
		check_eq(filled[ArenaGrid.WIDTH + x], ArenaGrid.Cell.ROCK, "column %d filled in" % x)
	grid.set_cell(Vector2i(3, 2), ArenaGrid.Cell.ROCK)
	check_eq(MapMetrics.nook_cells(MapQuality.cells_of(grid)), Tuning.MAP_NOOK_LENGTH, "a longer one keeps its far end")


func test_no_escape_from_a_closed_corridor() -> void:
	var grid := ArenaHelper.open_arena()
	for cell: Vector2i in [Vector2i(1, 2), Vector2i(2, 2), Vector2i(3, 2), Vector2i(4, 1)]:
		grid.set_cell(cell, ArenaGrid.Cell.ROCK)
	check_eq(MapMetrics.worst_escape(MapQuality.cells_of(grid)), MapMetrics.NO_ESCAPE, "trapped with the bomb")


func test_ice_does_not_cut() -> void:
	var grid := ArenaHelper.open_arena()
	check(MapQuality.is_all_connected(grid), "open arena connected")
	for y: int in range(1, ArenaGrid.HEIGHT - 1):
		grid.set_ice(Vector2i(6, y), true)
	check(MapQuality.is_all_connected(grid), "players can cross a column of ice")
