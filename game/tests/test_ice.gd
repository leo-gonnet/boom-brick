extends "res://tests/test_case.gd"

const CELL := ArenaGrid.CELL_SIZE
const STEP := 1.0 / 60.0

var _grid: ArenaGrid


## Open arena with a 3 x 3 pond at (4, 4)-(6, 6) and a rock at (8, 5).
func _init() -> void:
	_grid = ArenaGrid.new()
	for y: int in ArenaGrid.HEIGHT:
		for x: int in ArenaGrid.WIDTH:
			if x == 0 or y == 0 or x == ArenaGrid.WIDTH - 1 or y == ArenaGrid.HEIGHT - 1:
				_grid.set_cell(Vector2i(x, y), ArenaGrid.Cell.WALL)
	for y: int in range(4, 7):
		for x: int in range(4, 7):
			_grid.set_ice(Vector2i(x, y), true)
	_grid.set_cell(Vector2i(8, 5), ArenaGrid.Cell.ROCK)


## Slides from `start` until the slide ends; returns the end position.
func _slide(start: Vector2, direction: Vector2i, solid: Callable) -> Vector2:
	var pos := start
	var distance := Ice.SPEED_PIXELS * STEP
	for frame: int in 600:
		var next := Ice.slide(pos, direction, distance, solid)
		var ended := Ice.slide_ended(_grid, pos, next, direction, distance)
		pos = next
		if ended:
			break
	return pos


func test_slide_stops_on_the_first_cell_off_the_ice() -> void:
	var solid := Movement.solid_check(_grid, {})
	var pos := _slide(ArenaGrid.cell_to_world(Vector2i(4, 4)), Vector2i.DOWN, solid)
	check_eq(ArenaGrid.world_to_cell(pos), Vector2i(4, 7), "just past the pond")
	check(pos.y < ArenaGrid.cell_to_world(Vector2i(4, 7)).y, "stops at once, before the cell centre")


func test_slide_stops_at_a_bomb() -> void:
	var solid := Movement.solid_check(_grid, {Vector2i(4, 6): true})
	var pos := _slide(ArenaGrid.cell_to_world(Vector2i(4, 4)), Vector2i.DOWN, solid)
	check_eq(ArenaGrid.world_to_cell(pos), Vector2i(4, 5), "stops in front of the bomb")
	check(not Movement.collides(pos, solid), "never inside the bomb")


func test_slide_stops_at_a_block_after_the_pond() -> void:
	_grid.set_ice(Vector2i(7, 5), true)
	var solid := Movement.solid_check(_grid, {})
	var pos := _slide(ArenaGrid.cell_to_world(Vector2i(4, 5)), Vector2i.RIGHT, solid)
	check_eq(ArenaGrid.world_to_cell(pos), Vector2i(7, 5), "stops against the rock, still on ice")
	check(Ice.is_on_ice(_grid, pos), "on the ice")


func test_slide_centres_on_the_lane() -> void:
	var solid := Movement.solid_check(_grid, {})
	var start := ArenaGrid.cell_to_world(Vector2i(4, 4)) + Vector2(0.0, 0.2 * CELL)
	var pos := _slide(start, Vector2i.RIGHT, solid)
	check_near(pos.y, ArenaGrid.cell_to_world(Vector2i(4, 4)).y, "back on the row centre", 0.01)


func test_slide_speed() -> void:
	var solid := Movement.solid_check(_grid, {})
	var start := ArenaGrid.cell_to_world(Vector2i(4, 4))
	var pos := Ice.slide(start, Vector2i.RIGHT, Ice.SPEED_PIXELS * 0.1, solid)
	check_near(pos.x - start.x, Tuning.ICE_SLIDE_SPEED * CELL * 0.1, "cells per second", 0.01)


func test_power_up_next_cell() -> void:
	var free := func(_cell: Vector2i) -> bool: return false
	var taken := func(cell: Vector2i) -> bool: return cell == Vector2i(5, 6)
	check_eq(Ice.next_cell(_grid, Vector2i(4, 5), Vector2i.RIGHT, free), Vector2i(5, 5), "slides on")
	check_eq(Ice.next_cell(_grid, Vector2i(6, 5), Vector2i.RIGHT, free), Vector2i(7, 5), "onto the first snow cell")
	check_eq(Ice.next_cell(_grid, Vector2i(7, 5), Vector2i.RIGHT, free), Vector2i(7, 5), "stops off the ice")
	check_eq(Ice.next_cell(_grid, Vector2i(5, 5), Vector2i.DOWN, taken), Vector2i(5, 5), "stops before a taken cell")
	check_eq(Ice.next_cell(_grid, Vector2i(5, 5), Vector2i.ZERO, free), Vector2i(5, 5), "no direction, no slide")
