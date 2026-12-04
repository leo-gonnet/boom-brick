extends "res://tests/test_case.gd"
## Player movement: collisions, corner assist, tunnelling, own bomb rule.

const CELL := ArenaGrid.CELL_SIZE

var _grid: ArenaGrid
var _bombs: Dictionary = {}
var _solid: Callable


func _init() -> void:
	# Border + pillars, no bricks: row 1 is a free corridor, column 1 too.
	_grid = ArenaGrid.generate(RandomNumberGenerator.new(), 0.0)
	_solid = Movement.solid_check(_grid, _bombs)


func test_straight_move() -> void:
	var start := ArenaGrid.cell_to_world(Vector2i(1, 1))
	var end := Movement.move(start, Vector2i.RIGHT, CELL, _solid)
	check_eq(end, Vector2(2.5 * CELL, 1.5 * CELL), "one cell right")
	end = Movement.move(end, Vector2i.RIGHT, 0.3 * CELL, _solid)
	check_eq(end.y, 1.5 * CELL, "stays on lane axis")


func test_blocked_by_wall() -> void:
	var start := ArenaGrid.cell_to_world(Vector2i(1, 1))
	var end := Movement.move(start, Vector2i.LEFT, 100.0, _solid)
	check_near(end.x, CELL + Movement.RADIUS, "stops against the border", 0.01)
	check_eq(end.y, start.y, "no sideways drift")
	check(not Movement.collides(end, _solid), "not inside the wall")
	var again := Movement.move(end, Vector2i.LEFT, 10.0, _solid)
	check(again.x <= end.x + 0.0001 and again.x >= end.x - 0.01, "pushing again does not enter the wall")


func test_slide_along_wall_after_contact() -> void:
	# Touching the left border, moving down the column must not get stuck.
	var start := Vector2(CELL + Movement.RADIUS, 1.5 * CELL)
	var end := Movement.move(start, Vector2i.DOWN, CELL, _solid)
	check_near(end.y, 2.5 * CELL, "moved down a full cell", 0.001)
	check_eq(end.x, start.x, "x unchanged")


func test_corner_assist_slides_into_lane() -> void:
	# In row 1, 15 px right of column 1's centre, going down: pillar (2, 2) blocks.
	var start := Vector2(1.5 * CELL + 15.0, 1.5 * CELL)
	var end := Movement.move(start, Vector2i.DOWN, 40.0, _solid)
	check_near(end.x, 1.5 * CELL, "slid onto lane centre", 0.001)
	check(end.y > 1.5 * CELL + 20.0, "then kept moving down (y=%f)" % end.y)
	check(not Movement.collides(end, _solid), "valid position")
	# Total travel equals the requested distance.
	check_near(absf(end.x - start.x) + absf(end.y - start.y), 40.0, "speed kept", 0.01)


func test_corner_assist_other_side() -> void:
	# Left of column 3's centre, going up from row 1 is a wall: no lane. Use row 3 instead:
	# in row 3, 10 px left of column 3's centre, going up into (3, 2): pillar (2, 2) blocks.
	var start := Vector2(3.5 * CELL - 10.0, 3.5 * CELL)
	var end := Movement.move(start, Vector2i.UP, CELL, _solid)
	check_near(end.x, 3.5 * CELL, "slid right onto lane", 0.001)
	check_near(end.y, 3.5 * CELL - (CELL - 10.0), "rest of the move goes up", 0.01)


func test_no_assist_when_too_far() -> void:
	var start := Vector2(1.5 * CELL + 25.0, 1.5 * CELL)
	var end := Movement.move(start, Vector2i.DOWN, 40.0, _solid)
	check_eq(end.x, start.x, "no slide beyond 0.35 cell")
	check(end.y < 1.5 * CELL + 10.0, "stopped by the pillar corner")
	check(not Movement.collides(end, _solid), "valid position")


func test_no_assist_into_wall() -> void:
	# Going up from row 1: the lane ahead is the border, so no slide.
	var start := Vector2(1.5 * CELL + 10.0, 1.5 * CELL)
	var end := Movement.move(start, Vector2i.UP, 40.0, _solid)
	check_eq(end.x, start.x, "no slide toward a blocked lane")
	check_near(end.y, CELL + Movement.RADIUS, "stops against the border", 0.01)


func test_no_tunnelling() -> void:
	var start := ArenaGrid.cell_to_world(Vector2i(1, 1))
	var end := Movement.move(start, Vector2i.RIGHT, 100000.0, _solid)
	check_near(end.x, (ArenaGrid.WIDTH - 1) * CELL - Movement.RADIUS, "stops at the far border", 0.01)
	var grid := ArenaGrid.generate(RandomNumberGenerator.new(), 0.0)
	grid.set_cell(Vector2i(5, 1), ArenaGrid.Cell.BRICK)
	var solid := Movement.solid_check(grid, {})
	end = Movement.move(start, Vector2i.RIGHT, 5000.0, solid)
	check_near(end.x, 5 * CELL - Movement.RADIUS, "stops at the brick", 0.01)


func test_own_bomb_walk_off_not_back() -> void:
	var bombs := {Vector2i(1, 1): true}
	var solid := Movement.solid_check(_grid, bombs)
	var start := ArenaGrid.cell_to_world(Vector2i(1, 1))
	var ignored: Array[Vector2i] = [Vector2i(1, 1)]
	# Half off the bomb, coming back is still allowed.
	var pos := Movement.move(start, Vector2i.RIGHT, 40.0, solid, ignored)
	ignored = Movement.still_overlapping(pos, ignored)
	check_eq(ignored.size(), 1, "still overlapping the bomb")
	pos = Movement.move(pos, Vector2i.LEFT, 20.0, solid, ignored)
	check_near(pos.x, start.x + 20.0, "may step back while on it", 0.001)
	# Fully off: the bomb is solid again.
	pos = Movement.move(pos, Vector2i.RIGHT, 60.0, solid, ignored)
	ignored = Movement.still_overlapping(pos, ignored)
	check(ignored.is_empty(), "left the bomb cell")
	pos = Movement.move(pos, Vector2i.LEFT, 64.0, solid, ignored)
	check_near(pos.x, 2 * CELL + Movement.RADIUS, "blocked by own bomb", 0.01)


func test_other_bomb_blocks() -> void:
	var bombs := {Vector2i(3, 1): true}
	var solid := Movement.solid_check(_grid, bombs)
	var end := Movement.move(ArenaGrid.cell_to_world(Vector2i(1, 1)), Vector2i.RIGHT, 200.0, solid)
	check_near(end.x, 3 * CELL - Movement.RADIUS, "bomb is solid", 0.01)


func test_invalid_input() -> void:
	var start := ArenaGrid.cell_to_world(Vector2i(1, 1))
	check_eq(Movement.move(start, Vector2i(1, 1), 10.0, _solid), start, "diagonal refused")
	check_eq(Movement.move(start, Vector2i.RIGHT, -5.0, _solid), start, "negative distance refused")
