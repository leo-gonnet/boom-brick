extends "res://tests/test_case.gd"

const ArenaHelper := preload("res://tests/arena_helper.gd")

const CELL := ArenaGrid.CELL_SIZE

var _grid: ArenaGrid
var _bombs: Dictionary = {}
var _solid: Callable


func _init() -> void:
	_grid = ArenaHelper.generate(RandomNumberGenerator.new(), 0.0)
	_solid = Movement.solid_check(_grid, _bombs)


func test_straight_move() -> void:
	var start := ArenaGrid.cell_to_world(Vector2i(1, 1))
	var end := Movement.move(start, Vector2i.RIGHT, CELL, _solid)
	check_eq(end, Vector2(2.5 * CELL, 1.5 * CELL), "one cell right")
	end = Movement.move(end, Vector2i.RIGHT, 0.3 * CELL, _solid)
	check_eq(end.y, 1.5 * CELL, "stays on lane axis")


func test_blocked_by_wall() -> void:
	var start := ArenaGrid.cell_to_world(Vector2i(3, 1))
	var end := Movement.move(start, Vector2i.LEFT, 1000.0, _solid)
	check_near(end.x, 1.5 * CELL, "stops on the last cell centre", 0.01)
	check_eq(end.y, start.y, "no sideways drift")
	check(not Movement.collides(end, _solid), "not inside the wall")
	var again := Movement.move(end, Vector2i.LEFT, 10.0, _solid)
	check(again.x <= end.x + 0.0001 and again.x >= end.x - 0.01, "pushing again does not enter the wall")


func test_recentres_before_moving_on() -> void:
	var start := Vector2(CELL + Movement.RADIUS, 1.5 * CELL)
	var end := Movement.move(start, Vector2i.DOWN, CELL, _solid)
	check_near(end.x, 1.5 * CELL, "back on the lane centre", 0.001)
	check_near(end.y, 1.5 * CELL + CELL - (1.5 * CELL - start.x), "rest of the move goes down", 0.001)


func test_corner_assist_slides_into_lane() -> void:
	var start := Vector2(1.5 * CELL + 15.0, 1.5 * CELL)
	var end := Movement.move(start, Vector2i.DOWN, 40.0, _solid)
	check_near(end.x, 1.5 * CELL, "slid onto lane centre", 0.001)
	check(end.y > 1.5 * CELL + 20.0, "then kept moving down (y=%f)" % end.y)
	check(not Movement.collides(end, _solid), "valid position")
	check_near(absf(end.x - start.x) + absf(end.y - start.y), 40.0, "speed kept", 0.01)


func test_corner_assist_other_side() -> void:
	var start := Vector2(3.5 * CELL - 10.0, 3.5 * CELL)
	var end := Movement.move(start, Vector2i.UP, CELL, _solid)
	check_near(end.x, 3.5 * CELL, "slid right onto lane", 0.001)
	check_near(end.y, 3.5 * CELL - (CELL - 10.0), "rest of the move goes up", 0.01)


func test_assist_from_the_cell_edge() -> void:
	var start := Vector2(1.5 * CELL + 0.49 * CELL, 1.5 * CELL)
	var end := Movement.move(start, Vector2i.DOWN, CELL, _solid)
	check_near(end.x, 1.5 * CELL, "slid onto the lane", 0.001)
	check(end.y > 1.5 * CELL + 10.0, "then went down (y=%f)" % end.y)
	check(not Movement.collides(end, _solid), "valid position")


func test_no_assist_into_wall() -> void:
	var start := Vector2(1.5 * CELL + 10.0, 1.5 * CELL)
	var end := Movement.move(start, Vector2i.UP, 40.0, _solid)
	check_eq(end, start, "no move toward a blocked lane")


func test_no_tunnelling() -> void:
	var start := ArenaGrid.cell_to_world(Vector2i(1, 1))
	var end := Movement.move(start, Vector2i.RIGHT, 100000.0, _solid)
	check_near(end.x, (ArenaGrid.WIDTH - 1.5) * CELL, "stops at the far border", 0.01)
	var grid := ArenaHelper.generate(RandomNumberGenerator.new(), 0.0)
	grid.set_cell(Vector2i(5, 1), ArenaGrid.Cell.BRICK)
	var solid := Movement.solid_check(grid, {})
	end = Movement.move(start, Vector2i.RIGHT, 5000.0, solid)
	check_near(end.x, 4.5 * CELL, "stops at the brick", 0.01)


func _open_grid() -> ArenaGrid:
	var grid := ArenaGrid.new()
	for y: int in ArenaGrid.HEIGHT:
		for x: int in ArenaGrid.WIDTH:
			if x == 0 or y == 0 or x == ArenaGrid.WIDTH - 1 or y == ArenaGrid.HEIGHT - 1:
				grid.set_cell(Vector2i(x, y), ArenaGrid.Cell.WALL)
	return grid


func _walk(pos: Vector2, direction: Vector2i, frames: int, solid: Callable,
		ignored: Array[Vector2i]) -> Vector2:
	for frame: int in frames:
		pos = Movement.move(pos, direction, 3.0, solid, ignored)
		ignored.assign(Movement.still_overlapping(pos, ignored))
	return pos


func _corridor(bomb: Vector2i) -> Callable:
	var grid := _open_grid()
	for x: int in range(1, ArenaGrid.WIDTH - 1):
		grid.set_cell(Vector2i(x, 4), ArenaGrid.Cell.ROCK)
		grid.set_cell(Vector2i(x, 6), ArenaGrid.Cell.ROCK)
	grid.set_cell(Vector2i(3, 5), ArenaGrid.Cell.ROCK)
	grid.set_cell(Vector2i(7, 5), ArenaGrid.Cell.ROCK)
	return Movement.solid_check(grid, {bomb: true})


func test_own_bomb_keep_walking_after_drop_at_cell_start() -> void:
	var bomb := Vector2i(5, 5)
	var solid := _corridor(bomb)
	var ignored: Array[Vector2i] = [bomb]
	var pos := _walk(Vector2(5.0 * CELL + 20.0, 5.5 * CELL), Vector2i.RIGHT, 40, solid, ignored)
	check(ignored.is_empty(), "left the bomb cell going right (x=%f)" % pos.x)
	check_near(pos.x, 6.5 * CELL, "reached the corridor end", 0.01)


func test_own_bomb_walk_back_through() -> void:
	var bomb := Vector2i(5, 5)
	var solid := _corridor(bomb)
	var ignored: Array[Vector2i] = [bomb]
	var pos := _walk(ArenaGrid.cell_to_world(bomb) + Vector2(10.0, 0.0), Vector2i.LEFT, 40, solid, ignored)
	check(ignored.is_empty(), "walked back over the centre and out (x=%f)" % pos.x)
	check_near(pos.x, 4.5 * CELL, "reached the other end", 0.01)


func test_own_bomb_solid_after_leaving() -> void:
	var bomb := Vector2i(5, 5)
	var solid := _corridor(bomb)
	var ignored: Array[Vector2i] = [bomb]
	var pos := _walk(ArenaGrid.cell_to_world(bomb), Vector2i.RIGHT, 40, solid, ignored)
	check(ignored.is_empty(), "left the bomb")
	pos = _walk(pos, Vector2i.LEFT, 40, solid, ignored)
	check_near(pos.x, 6.5 * CELL, "blocked by the bomb on the way back", 0.01)
	check(Movement.still_overlapping(pos, [bomb]).is_empty(), "never overlaps it again")


func test_player_on_a_dropped_bomb_passes() -> void:
	var bomb := Vector2i(5, 5)
	var solid := Movement.solid_check(_open_grid(), {bomb: true})
	var ignored: Array[Vector2i] = [bomb]
	var other := ArenaGrid.cell_to_world(bomb) + Vector2(0.0, 0.5 * CELL - 5.0)
	var pos := _walk(other, Vector2i.UP, 40, solid, ignored)
	check(ignored.is_empty() and pos.y < 4.5 * CELL, "walked up through the bomb (pos=%s)" % pos)
	var outsider := ArenaGrid.cell_to_world(bomb + Vector2i.LEFT)
	check_near(Movement.move(outsider, Vector2i.RIGHT, 40.0, solid).x, 4.5 * CELL,
			"a player not on the bomb is blocked", 0.01)


func test_bomb_on_a_player_edge_only_lets_them_back_off() -> void:
	var bomb := Vector2i(5, 5)
	var solid := _corridor(bomb)
	var ignored: Array[Vector2i] = [bomb]
	var start := ArenaGrid.cell_to_world(bomb + Vector2i.LEFT) + Vector2(20.0, 0.0)
	var pos := _walk(start, Vector2i.RIGHT, 40, solid, ignored)
	check_eq(pos, start, "cannot go deeper into the bomb")
	pos = _walk(pos, Vector2i.LEFT, 10, solid, ignored)
	check(pos.x < start.x and ignored.is_empty(), "backed off (x=%f)" % pos.x)
	pos = _walk(pos, Vector2i.RIGHT, 40, solid, ignored)
	check_near(pos.x, 4.5 * CELL, "then blocked by the bomb", 0.01)


func test_bomb_on_a_player_edge_never_frees_a_trapped_player() -> void:
	var grid := _open_grid()
	for x: int in range(1, ArenaGrid.WIDTH - 1):
		grid.set_cell(Vector2i(x, 4), ArenaGrid.Cell.ROCK)
		grid.set_cell(Vector2i(x, 6), ArenaGrid.Cell.ROCK)
	var solid := Movement.solid_check(grid, {Vector2i(3, 5): true, Vector2i(5, 5): true})
	for nudge: float in [7.0, 15.0, 25.0, 31.0]:
		var ignored: Array[Vector2i] = [Vector2i(5, 5)]
		var pos := _walk(Vector2(4.5 * CELL + nudge, 5.5 * CELL), Vector2i.RIGHT, 60, solid, ignored)
		check(ArenaGrid.world_to_cell(pos) == Vector2i(4, 5), "still trapped after a %.0f px nudge (x=%f)" % [nudge, pos.x])


func test_overlap_rule_never_traps_against_a_wall() -> void:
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
	var bomb := Vector2i(1, 1)
	var solid := Movement.solid_check(_grid, {bomb: true})
	var ignored: Array[Vector2i] = [bomb]
	var pos := ArenaGrid.cell_to_world(bomb) + Vector2(10.0, 0.0)
	for frame: int in 40:
		pos = Movement.move(pos, Vector2i.DOWN, 3.0, solid, ignored)
		ignored = Movement.still_overlapping(pos, ignored)
	check(ignored.is_empty() and pos.y > 2.0 * CELL, "slid in and walked down (pos=%s)" % pos)


func test_overlap_rule_between_two_bombs() -> void:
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
	check_near(end.x, 2.5 * CELL, "bomb is solid", 0.01)


func test_corridor_side_press_never_nudges() -> void:
	for step: int in 17:
		var start := Vector2(1.5 * CELL + step * 4.0, 1.5 * CELL)
		check_eq(Movement.move(start, Vector2i.UP, 10.0, _solid), start, "no nudge up at x=%f" % start.x)
	var pillar_row := Vector2(2.5 * CELL + 6.0, 1.5 * CELL)
	check_eq(Movement.move(pillar_row, Vector2i.DOWN, 10.0, _solid), pillar_row, "no nudge toward a pillar")


func test_intent_corridor_side_press_never_nudges() -> void:
	var intent := MoveIntent.new()
	var start := Vector2(2.5 * CELL, 1.5 * CELL)
	for pos: Vector2 in _run(intent, start, Vector2i.DOWN, Vector2i.ZERO, 30):
		check_eq(pos, start, "stays still")
	check_eq(intent.facing, Vector2i.DOWN, "faces the pressed way")


func test_walk_up_to_a_bomb_then_push() -> void:
	var bomb := Vector2i(5, 1)
	var solid := Movement.solid_check(_grid, {bomb: true})
	var ignored: Array[Vector2i] = []
	var pos := _walk(ArenaGrid.cell_to_world(Vector2i(1, 1)), Vector2i.RIGHT, 120, solid, ignored)
	check_eq(pos, ArenaGrid.cell_to_world(Vector2i(4, 1)), "stops on the centre next to the bomb")
	check(BombSlide.is_pressing(pos, Vector2i.RIGHT, bomb), "close enough to push")


func test_invalid_input() -> void:
	var start := ArenaGrid.cell_to_world(Vector2i(1, 1))
	check_eq(Movement.move(start, Vector2i(1, 1), 10.0, _solid), start, "diagonal refused")
	check_eq(Movement.move(start, Vector2i.RIGHT, -5.0, _solid), start, "negative distance refused")


func test_wider_corner_assist() -> void:
	var start := Vector2(1.5 * CELL + 0.42 * CELL, 1.5 * CELL)
	var end := Movement.move(start, Vector2i.DOWN, 40.0, _solid)
	check(end.y > start.y + 5.0, "moved down after the slide (y=%f)" % end.y)
	check(end.x < start.x, "slid toward the lane")
	check(not Movement.collides(end, _solid), "valid position")


func test_assist_never_clips() -> void:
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


const FRAME := 1.0 / 60.0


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
	var intent := MoveIntent.new()
	var start := ArenaGrid.cell_to_world(Vector2i(2, 3))
	var path := _run(intent, start, Vector2i.UP, Vector2i.RIGHT, 70)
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
	var intent := MoveIntent.new()
	var start := ArenaGrid.cell_to_world(Vector2i(1, 1))
	var path := _run(intent, start, Vector2i.UP, Vector2i.RIGHT, 120)
	for pos: Vector2 in path:
		check_near(pos.y, start.y, "stays in row 1", 0.001)
		check(not Movement.collides(pos, _solid), "never inside a wall")
	check((path.back() as Vector2).x > start.x + 2.0 * CELL, "walked right")


func test_intent_buffer_turns_within_window() -> void:
	var intent := MoveIntent.new()
	var start := Vector2(2.7 * CELL, 3.5 * CELL)
	var pos := intent.update(start, Vector2i.RIGHT, Vector2i.ZERO, 2.0, FRAME, _solid)
	var path := _run(intent, pos, Vector2i.UP, Vector2i.ZERO, 45)
	check_eq(intent.buffered(), Vector2i.ZERO, "buffer used")
	var end := path.back() as Vector2
	check_eq(ArenaGrid.world_to_cell(end).x, 3, "turned into column 3")
	check(end.y < 3.0 * CELL, "went up (y=%f)" % end.y)


func test_intent_buffer_after_quick_tap() -> void:
	var intent := MoveIntent.new()
	var pos := intent.update(Vector2(2.75 * CELL, 3.5 * CELL), Vector2i.RIGHT, Vector2i.ZERO, 2.0, FRAME,
			_solid)
	var tapped := _run(intent, pos, Vector2i.UP, Vector2i.ZERO, 2).back() as Vector2
	var path := _run(intent, tapped, Vector2i.ZERO, Vector2i.ZERO, 36)
	var end := path.back() as Vector2
	check_eq(ArenaGrid.world_to_cell(end).x, 3, "turned at the opening")
	check(end.y < 3.5 * CELL, "stepped up after the tap (y=%f)" % end.y)
	check_eq(intent.facing, Vector2i.UP, "faces up")


func test_intent_buffer_expires() -> void:
	var intent := MoveIntent.new()
	var start := ArenaGrid.cell_to_world(Vector2i(2, 3))
	var slow := 60.0
	var pos := intent.update(start, Vector2i.RIGHT, Vector2i.ZERO, 1.0, FRAME, _solid)
	var path := _run(intent, pos, Vector2i.UP, Vector2i.ZERO, 40, slow)
	var limit := pos.x + slow * (MoveIntent.BUFFER_TIME + FRAME) + 0.01
	var end := path.back() as Vector2
	check(end.x <= limit, "stopped once the buffer expired (x=%f, limit %f)" % [end.x, limit])
	check(end.x > pos.x + 5.0, "kept walking during the buffer")
	check_eq(end.y, start.y, "did not turn or nudge")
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


func test_intent_stop_forgets_the_old_move() -> void:
	var intent := MoveIntent.new()
	var start := ArenaGrid.cell_to_world(Vector2i(2, 3))
	var pos := intent.update(start, Vector2i.RIGHT, Vector2i.ZERO, 1.0, FRAME, _solid)
	intent.stop()
	var path := _run(intent, pos, Vector2i.UP, Vector2i.ZERO, 20)
	for step: Vector2 in path:
		check_near(step.x, pos.x, "no slide along the old move", 0.001)
	check_eq(intent.facing, Vector2i.UP, "faces the pushed direction")
