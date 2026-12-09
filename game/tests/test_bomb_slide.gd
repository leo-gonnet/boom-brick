extends "res://tests/test_case.gd"

const CELL := ArenaGrid.CELL_SIZE

var _blocked: Dictionary[Vector2i, bool] = {}


func _is_blocked(cell: Vector2i) -> bool:
	return _blocked.has(cell) or not ArenaGrid.is_inside(cell) or cell.x == 0 or cell.y == 0 \
			or cell.x == ArenaGrid.WIDTH - 1 or cell.y == ArenaGrid.HEIGHT - 1


func test_slides_to_the_wall() -> void:
	var end := BombSlide.end_cell(Vector2i(3, 1), Vector2i.RIGHT, _is_blocked)
	check_eq(end, Vector2i(ArenaGrid.WIDTH - 2, 1), "stops before the border")


func test_stops_before_a_blocker() -> void:
	_blocked[Vector2i(7, 1)] = true
	check_eq(BombSlide.end_cell(Vector2i(3, 1), Vector2i.RIGHT, _is_blocked), Vector2i(6, 1),
			"last free cell before the blocker")
	check_eq(BombSlide.end_cell(Vector2i(6, 1), Vector2i.RIGHT, _is_blocked), Vector2i(6, 1),
			"blocked at once: no slide")
	check_eq(BombSlide.end_cell(Vector2i(3, 5), Vector2i.UP, _is_blocked), Vector2i(3, 1), "slides up")


func test_with_real_grid_and_blockers() -> void:
	var grid := ArenaGrid.new()
	grid.set_cell(Vector2i(1, 4), ArenaGrid.Cell.WALL)
	grid.set_cell(Vector2i(6, 3), ArenaGrid.Cell.BRICK)
	var others: Dictionary[Vector2i, bool] = {Vector2i(1, 7): true}
	var blocked := func(cell: Vector2i) -> bool: return grid.is_solid(cell) or others.has(cell)
	check_eq(BombSlide.end_cell(Vector2i(1, 1), Vector2i.DOWN, blocked), Vector2i(1, 3), "wall")
	check_eq(BombSlide.end_cell(Vector2i(2, 3), Vector2i.RIGHT, blocked), Vector2i(5, 3), "brick")
	check_eq(BombSlide.end_cell(Vector2i(1, 9), Vector2i.UP, blocked), Vector2i(1, 8), "other blocker")
	check_eq(BombSlide.end_cell(Vector2i(1, 1), Vector2i(1, 1), blocked), Vector2i(1, 1), "diagonal refused")


func test_path() -> void:
	check_eq(BombSlide.path(Vector2i(2, 1), Vector2i(5, 1)), [Vector2i(3, 1), Vector2i(4, 1), Vector2i(5, 1)],
			"cells after the start, end included")
	check_eq(BombSlide.path(Vector2i(2, 4), Vector2i(2, 2)), [Vector2i(2, 3), Vector2i(2, 2)], "upward")
	check(BombSlide.path(Vector2i(2, 1), Vector2i(2, 1)).is_empty(), "no slide: empty path")
	check(BombSlide.path(Vector2i(2, 1), Vector2i(3, 2)).is_empty(), "not a line: empty path")


func test_is_pressing() -> void:
	var bomb := Vector2i(3, 1)
	var touching := Vector2(3.0 * CELL - Movement.RADIUS, 1.5 * CELL)
	check(BombSlide.is_pressing(touching, Vector2i.RIGHT, bomb), "touching from the left")
	check(not BombSlide.is_pressing(touching, Vector2i.LEFT, bomb), "wrong direction")
	check(not BombSlide.is_pressing(touching, Vector2i.UP, bomb), "perpendicular")
	var far := Vector2(2.2 * CELL, 1.5 * CELL)
	check(not BombSlide.is_pressing(far, Vector2i.RIGHT, bomb), "not touching yet")
	var other_lane := Vector2(3.0 * CELL - Movement.RADIUS, 2.5 * CELL)
	check(not BombSlide.is_pressing(other_lane, Vector2i.RIGHT, bomb), "other lane")


func test_is_valid_push() -> void:
	check(BombSlide.is_valid_push(Vector2i(2, 1), Vector2i(3, 1), Vector2i.RIGHT), "right behind")
	check(not BombSlide.is_valid_push(Vector2i(1, 1), Vector2i(3, 1), Vector2i.RIGHT), "too far")
	check(not BombSlide.is_valid_push(Vector2i(4, 1), Vector2i(3, 1), Vector2i.RIGHT), "wrong side")
	check(not BombSlide.is_valid_push(Vector2i(3, 1), Vector2i(3, 1), Vector2i.RIGHT), "on the bomb")
	check(not BombSlide.is_valid_push(Vector2i(2, 2), Vector2i(3, 1), Vector2i(1, -1)), "diagonal")


func test_bots_see_a_slide_stop_where_the_fuse_ends() -> void:
	var bomb := Bomb.new()
	bomb.cell = Vector2i(2, 5)
	bomb.sliding = true
	bomb.slide_direction = Vector2i.RIGHT
	bomb.slide_end = Vector2i(9, 5)
	# Half a cell short of the centre it heads to.
	bomb.position = ArenaGrid.cell_to_world(bomb.cell) - Vector2(ArenaGrid.CELL_SIZE / 2.0, 0.0)
	check_eq(BotDriver.slide_stop(bomb, 0.01), Vector2i(2, 5), "fuse out: the next centre")
	var to_centre := 0.5 / BombSlide.SPEED
	check_eq(BotDriver.slide_stop(bomb, to_centre + 1.5 / BombSlide.SPEED), Vector2i(4, 5), "1.5 cells more: 2 cells on")
	check_eq(BotDriver.slide_stop(bomb, 10.0), Vector2i(9, 5), "a long fuse: the slide's end")
	bomb.free()
