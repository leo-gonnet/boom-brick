extends "res://tests/test_case.gd"
## Player movement: collisions, corner assist, tunnelling, own bomb rule, and the
## move intent (two directions, input buffering, facing).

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
	var start := Vector2(1.5 * CELL + 0.47 * CELL, 1.5 * CELL)
	var end := Movement.move(start, Vector2i.DOWN, 40.0, _solid)
	check_eq(end.x, start.x, "no slide beyond the assist range")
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
	var pos := Movement.move(start, Vector2i.RIGHT, 20.0, solid, ignored)
	ignored = Movement.still_overlapping(pos, ignored)
	check_eq(ignored.size(), 1, "still overlapping the bomb")
	check_eq(Movement.move(pos, Vector2i.LEFT, 10.0, solid, ignored), pos, "no step back toward the centre")
	pos = Movement.move(pos, Vector2i.RIGHT, 60.0, solid, ignored)
	ignored = Movement.still_overlapping(pos, ignored)
	check(ignored.is_empty(), "left the bomb cell")
	pos = Movement.move(pos, Vector2i.LEFT, 64.0, solid, ignored)
	check_near(pos.x, 2 * CELL + Movement.RADIUS, "blocked by own bomb", 0.01)


## Open arena: border only, no pillars.
func _open_grid() -> ArenaGrid:
	var grid := ArenaGrid.new()
	for y: int in ArenaGrid.HEIGHT:
		for x: int in ArenaGrid.WIDTH:
			if x == 0 or y == 0 or x == ArenaGrid.WIDTH - 1 or y == ArenaGrid.HEIGHT - 1:
				grid.set_cell(Vector2i(x, y), ArenaGrid.Cell.WALL)
	return grid


func test_overlap_rule_per_axis() -> void:
	var bomb := Vector2i(5, 5)
	var solid := Movement.solid_check(_open_grid(), {bomb: true})
	var centre := ArenaGrid.cell_to_world(bomb)
	var ignored: Array[Vector2i] = [bomb]
	for direction: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
		var moved := Movement.move(centre, direction, 5.0, solid, ignored)
		check_eq(moved, centre + Vector2(direction) * 5.0, "from the centre, %s is free" % direction)
	var right := centre + Vector2(6.0, 0.0)
	check_eq(Movement.move(right, Vector2i.LEFT, 5.0, solid, ignored), right, "back toward the centre: blocked")
	check_eq(Movement.move(right, Vector2i.UP, 5.0, solid, ignored), right + Vector2(0.0, -5.0), "sideways: free")
	check_eq(Movement.move(right, Vector2i.RIGHT, 5.0, solid, ignored), right + Vector2(5.0, 0.0), "away: free")
	var corner := centre + Vector2(6.0, -6.0)
	check_eq(Movement.move(corner, Vector2i.DOWN, 5.0, solid, ignored), corner, "down toward the centre: blocked")
	check_eq(Movement.move(corner, Vector2i.UP, 5.0, solid, ignored), corner + Vector2(0.0, -5.0), "up: free")


func test_overlap_rule_never_traps_against_a_wall() -> void:
	# Dead end: walls left, up and down of the bomb cell; the player sits 3 px left of
	# its centre. Going left cannot leave the bomb, so going right (toward) is allowed.
	var grid := _open_grid()
	grid.set_cell(Vector2i(4, 5), ArenaGrid.Cell.ROCK)
	grid.set_cell(Vector2i(5, 4), ArenaGrid.Cell.ROCK)
	grid.set_cell(Vector2i(5, 6), ArenaGrid.Cell.ROCK)
	var bomb := Vector2i(5, 5)
	var solid := Movement.solid_check(grid, {bomb: true})
	var ignored: Array[Vector2i] = [bomb]
	var pos := ArenaGrid.cell_to_world(bomb) - Vector2(3.0, 0.0)
	for frame: int in 40:
		pos = Movement.move(pos, Vector2i.RIGHT, 3.0, solid, ignored)
		ignored = Movement.still_overlapping(pos, ignored)
	check(ignored.is_empty(), "walked off the bomb (x=%f)" % pos.x)


func test_overlap_rule_corner_assist_when_needed() -> void:
	# Bomb on (1, 1), the player 10 px right of its centre, pressing down: pillar (2, 2)
	# catches the circle, and from there right is blocked too, so the assist slide back
	# toward the centre is the way out.
	var bomb := Vector2i(1, 1)
	var solid := Movement.solid_check(_grid, {bomb: true})
	var ignored: Array[Vector2i] = [bomb]
	var pos := ArenaGrid.cell_to_world(bomb) + Vector2(10.0, 0.0)
	for frame: int in 40:
		pos = Movement.move(pos, Vector2i.DOWN, 3.0, solid, ignored)
		ignored = Movement.still_overlapping(pos, ignored)
	check(ignored.is_empty() and pos.y > 2.0 * CELL, "slid in and walked down (pos=%s)" % pos)


func test_overlap_rule_between_two_bombs() -> void:
	# Corridor (rocks above and below), the player half on two bombs: both ways stay open.
	var grid := _open_grid()
	for x: int in range(1, ArenaGrid.WIDTH - 1):
		grid.set_cell(Vector2i(x, 4), ArenaGrid.Cell.ROCK)
		grid.set_cell(Vector2i(x, 6), ArenaGrid.Cell.ROCK)
	var bombs := {Vector2i(5, 5): true, Vector2i(6, 5): true}
	var solid := Movement.solid_check(grid, bombs)
	var ignored: Array[Vector2i] = [Vector2i(5, 5), Vector2i(6, 5)]
	var pos := Vector2(6.0 * CELL, 5.5 * CELL)
	check(Movement.move(pos, Vector2i.LEFT, 5.0, solid, ignored).x < pos.x, "left open")
	check(Movement.move(pos, Vector2i.RIGHT, 5.0, solid, ignored).x > pos.x, "right open")


func test_other_bomb_blocks() -> void:
	var bombs := {Vector2i(3, 1): true}
	var solid := Movement.solid_check(_grid, bombs)
	var end := Movement.move(ArenaGrid.cell_to_world(Vector2i(1, 1)), Vector2i.RIGHT, 200.0, solid)
	check_near(end.x, 3 * CELL - Movement.RADIUS, "bomb is solid", 0.01)


func test_invalid_input() -> void:
	var start := ArenaGrid.cell_to_world(Vector2i(1, 1))
	check_eq(Movement.move(start, Vector2i(1, 1), 10.0, _solid), start, "diagonal refused")
	check_eq(Movement.move(start, Vector2i.RIGHT, -5.0, _solid), start, "negative distance refused")


func test_wider_corner_assist() -> void:
	# 0.42 cell off column 1's lane, going down past pillar (2, 2): assist slides in.
	var start := Vector2(1.5 * CELL + 0.42 * CELL, 1.5 * CELL)
	var end := Movement.move(start, Vector2i.DOWN, 40.0, _solid)
	check(end.y > start.y + 5.0, "moved down after the slide (y=%f)" % end.y)
	check(end.x < start.x, "slid toward the lane")
	check(not Movement.collides(end, _solid), "valid position")


func test_assist_never_clips() -> void:
	# Every offset across row 1, pushing down into the pillar row: never inside a wall.
	for step: int in 65:
		var start := Vector2(1.0 * CELL + Movement.RADIUS + step * 4.0, 1.5 * CELL)
		if Movement.collides(start, _solid):
			continue
		var pos := start
		for frame: int in 40:
			pos = Movement.move(pos, Vector2i.DOWN, 3.0, _solid)
			if Movement.collides(pos, _solid):
				check(false, "clipped into a wall from x=%f" % start.x)
				break


# --- MoveIntent ------------------------------------------------------------------

const FRAME := 1.0 / 60.0


## Runs [param frames] intent updates; returns the positions after each frame.
func _run(intent: MoveIntent, start: Vector2, primary: Vector2i, secondary: Vector2i, frames: int,
		speed: float = Tuning.BASE_SPEED * CELL) -> Array[Vector2]:
	var result: Array[Vector2] = []
	var pos := start
	for frame: int in frames:
		pos = intent.update(pos, primary, secondary, speed * FRAME, FRAME, _solid)
		result.append(pos)
	return result


func test_intent_single_direction_like_move() -> void:
	var intent := MoveIntent.new()
	var start := ArenaGrid.cell_to_world(Vector2i(1, 1))
	var end := intent.update(start, Vector2i.RIGHT, Vector2i.ZERO, 20.0, FRAME, _solid)
	check_eq(end, Movement.move(start, Vector2i.RIGHT, 20.0, _solid), "same as Movement.move")
	check_eq(intent.facing, Vector2i.RIGHT, "faces right")


func test_intent_corridor_diagonal_turns_at_opening() -> void:
	# Row 3 is a horizontal corridor; above it, pillars at even x, openings at odd x.
	# Up (pressed last) + right from column 2: walk right, turn up into column 3.
	var intent := MoveIntent.new()
	var start := ArenaGrid.cell_to_world(Vector2i(2, 3))
	var path := _run(intent, start, Vector2i.UP, Vector2i.RIGHT, 60)
	check_near(path[3].y, start.y, "first walks right along the corridor", 0.001)
	check(path[3].x > start.x, "moving right first")
	check_eq(intent.facing, Vector2i.UP, "faces up after the turn")
	var end := path.back() as Vector2
	check_eq(ArenaGrid.world_to_cell(end).x, 3, "turned into column 3")
	check(end.y < 2.5 * CELL, "went up through the opening (y=%f)" % end.y)
	for pos: Vector2 in path:
		check(pos.x <= 3.5 * CELL + 0.001, "never overshoots the opening")
		check(not Movement.collides(pos, _solid), "never inside a wall")


func test_intent_secondary_used_when_primary_blocked() -> void:
	var intent := MoveIntent.new()
	var start := ArenaGrid.cell_to_world(Vector2i(2, 3))
	var end := intent.update(start, Vector2i.UP, Vector2i.RIGHT, 10.0, FRAME, _solid)
	check_eq(end, start + Vector2(10.0, 0.0), "moves along the secondary")
	check_eq(intent.facing, Vector2i.RIGHT, "faces the real movement")


func test_intent_no_turn_into_walls() -> void:
	# Row 1: up is the border everywhere. Up + right walks right and never goes up.
	var intent := MoveIntent.new()
	var start := ArenaGrid.cell_to_world(Vector2i(1, 1))
	var path := _run(intent, start, Vector2i.UP, Vector2i.RIGHT, 120)
	for pos: Vector2 in path:
		check_near(pos.y, start.y, "stays in row 1", 0.001)
		check(not Movement.collides(pos, _solid), "never inside a wall")
	check((path.back() as Vector2).x > start.x + 2.0 * CELL, "walked right")


func test_intent_buffer_turns_within_window() -> void:
	# Walking right in row 3, then only up is held (blocked by pillar (2, 2)).
	# The turn is buffered: keep walking right, turn up into column 3.
	var intent := MoveIntent.new()
	var start := Vector2(2.7 * CELL, 3.5 * CELL)
	var pos := intent.update(start, Vector2i.RIGHT, Vector2i.ZERO, 2.0, FRAME, _solid)
	var path := _run(intent, pos, Vector2i.UP, Vector2i.ZERO, 36)
	check_eq(intent.buffered(), Vector2i.ZERO, "buffer used")
	var end := path.back() as Vector2
	check_eq(ArenaGrid.world_to_cell(end).x, 3, "turned into column 3")
	check(end.y < 3.0 * CELL, "went up (y=%f)" % end.y)


func test_intent_buffer_after_quick_tap() -> void:
	# Walking right, a 2-frame tap on up (blocked), then no key: the player walks on
	# and still takes the turn at the opening.
	var intent := MoveIntent.new()
	var pos := intent.update(Vector2(2.75 * CELL, 3.5 * CELL), Vector2i.RIGHT, Vector2i.ZERO, 2.0, FRAME,
			_solid)
	var tapped := _run(intent, pos, Vector2i.UP, Vector2i.ZERO, 2).back() as Vector2
	var path := _run(intent, tapped, Vector2i.ZERO, Vector2i.ZERO, 20)
	var end := path.back() as Vector2
	check_eq(ArenaGrid.world_to_cell(end).x, 3, "turned at the opening")
	check(end.y < 3.5 * CELL - 1.0, "stepped up after the tap (y=%f)" % end.y)
	check_eq(intent.facing, Vector2i.UP, "faces up")


func test_intent_buffer_expires() -> void:
	# Same, but too far from the opening at a slow speed: after the buffer time the
	# player stops against the pillar instead of walking on.
	var intent := MoveIntent.new()
	var start := ArenaGrid.cell_to_world(Vector2i(2, 3))
	var slow := 60.0
	var pos := intent.update(start, Vector2i.RIGHT, Vector2i.ZERO, 1.0, FRAME, _solid)
	var path := _run(intent, pos, Vector2i.UP, Vector2i.ZERO, 40, slow)
	var limit := pos.x + slow * (MoveIntent.BUFFER_TIME + FRAME) + 0.01
	var end := path.back() as Vector2
	check(end.x <= limit, "stopped once the buffer expired (x=%f, limit %f)" % [end.x, limit])
	check(end.x > pos.x + 5.0, "kept walking during the buffer")
	check(end.y >= start.y - (0.5 * CELL - Movement.RADIUS) - 0.01, "did not turn (y=%f)" % end.y)
	check_eq(path[path.size() - 1], path[path.size() - 2], "standing still now")
	check_eq(intent.facing, Vector2i.UP, "faces the pushed direction")


func test_intent_new_free_direction_cancels_buffer() -> void:
	var intent := MoveIntent.new()
	var start := ArenaGrid.cell_to_world(Vector2i(2, 3))
	var pos := intent.update(start, Vector2i.RIGHT, Vector2i.ZERO, 1.0, FRAME, _solid)
	pos = intent.update(pos, Vector2i.UP, Vector2i.ZERO, 1.0, FRAME, _solid)
	check_eq(intent.buffered(), Vector2i.UP, "blocked turn buffered")
	var back := intent.update(pos, Vector2i.LEFT, Vector2i.ZERO, 5.0, FRAME, _solid)
	check_eq(intent.buffered(), Vector2i.ZERO, "a new free direction cancels it")
	check_near(back.x, pos.x - 5.0, "moves left", 0.001)
