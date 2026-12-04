extends "res://tests/test_case.gd"
## Explosion propagation, chain reactions and flame pieces.


## Empty arena with border walls only.
func _border_only() -> ArenaGrid:
	var grid := ArenaGrid.new()
	for y: int in ArenaGrid.HEIGHT:
		for x: int in ArenaGrid.WIDTH:
			if x == 0 or y == 0 or x == ArenaGrid.WIDTH - 1 or y == ArenaGrid.HEIGHT - 1:
				grid.set_cell(Vector2i(x, y), ArenaGrid.Cell.WALL)
	return grid


func _cells(list: Array) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	result.assign(list)
	return result


func _piece(result: Explosion.Result, cell: Vector2i) -> int:
	var flame: Explosion.Flame = result.flames.get(cell)
	return flame.piece if flame != null else -1


func _links(result: Explosion.Result, cell: Vector2i) -> int:
	var flame: Explosion.Flame = result.flames.get(cell)
	return flame.links if flame != null else -1


func _direction(result: Explosion.Result, cell: Vector2i) -> Vector2i:
	var flame: Explosion.Flame = result.flames.get(cell)
	return flame.direction if flame != null else Vector2i(99, 99)


func test_range_and_pieces() -> void:
	var bombs: Dictionary[Vector2i, int] = {Vector2i(5, 5): 2}
	var result := Explosion.compute(_border_only(), bombs, _cells([Vector2i(5, 5)]))
	check_eq(result.flames.size(), 9, "1 centre + 4 x 2 cells")
	check_eq(_piece(result, Vector2i(5, 5)), Explosion.Piece.CENTER, "centre piece")
	check_eq(_piece(result, Vector2i(6, 5)), Explosion.Piece.ARM, "arm piece")
	check_eq(_direction(result, Vector2i(6, 5)), Vector2i.RIGHT, "horizontal arm axis")
	check_eq(_direction(result, Vector2i(5, 4)), Vector2i.DOWN, "vertical arm axis")
	check_eq(_piece(result, Vector2i(7, 5)), Explosion.Piece.END, "right end")
	check_eq(_direction(result, Vector2i(7, 5)), Vector2i.RIGHT, "right end points right")
	check_eq(_direction(result, Vector2i(3, 5)), Vector2i.LEFT, "left end points left")
	check_eq(_direction(result, Vector2i(5, 3)), Vector2i.UP, "top end points up")
	check_eq(_direction(result, Vector2i(5, 7)), Vector2i.DOWN, "bottom end points down")
	check(not result.has_flame(Vector2i(8, 5)), "no flame beyond range")
	check_eq(result.exploded_bombs, _cells([Vector2i(5, 5)]), "one bomb exploded")


func test_stops_at_wall() -> void:
	var grid := _border_only()
	grid.set_cell(Vector2i(4, 2), ArenaGrid.Cell.WALL)
	var bombs: Dictionary[Vector2i, int] = {Vector2i(2, 2): 3}
	var result := Explosion.compute(grid, bombs, _cells([Vector2i(2, 2)]))
	check(not result.has_flame(Vector2i(0, 2)), "no flame on border")
	check(not result.has_flame(Vector2i(4, 2)), "no flame on pillar")
	check(not result.has_flame(Vector2i(5, 2)), "no flame behind pillar")
	check_eq(_piece(result, Vector2i(1, 2)), Explosion.Piece.END, "cut flame ends before wall")
	check_eq(_piece(result, Vector2i(3, 2)), Explosion.Piece.END, "cut flame ends before pillar")
	check_eq(_direction(result, Vector2i(3, 2)), Vector2i.RIGHT, "end direction")
	check_eq(_links(result, Vector2i(2, 2)), Explosion.LINK_UP | Explosion.LINK_DOWN | Explosion.LINK_LEFT | Explosion.LINK_RIGHT, "centre links")


func test_first_brick_only() -> void:
	var grid := _border_only()
	grid.set_cell(Vector2i(7, 5), ArenaGrid.Cell.BRICK)
	grid.set_cell(Vector2i(8, 5), ArenaGrid.Cell.BRICK)
	var bombs: Dictionary[Vector2i, int] = {Vector2i(5, 5): 5}
	var result := Explosion.compute(grid, bombs, _cells([Vector2i(5, 5)]))
	check_eq(result.destroyed_bricks, _cells([Vector2i(7, 5)]), "only first brick")
	check(not result.has_flame(Vector2i(7, 5)), "no flame on brick cell")
	check_eq(_piece(result, Vector2i(6, 5)), Explosion.Piece.END, "flame ends before brick")
	check_eq(grid.get_cell(Vector2i(7, 5)), ArenaGrid.Cell.BRICK, "grid not modified")


func test_chain_reaction() -> void:
	var bombs: Dictionary[Vector2i, int] = {
		Vector2i(3, 3): 2,
		Vector2i(5, 3): 1,
		Vector2i(5, 4): 3,
		Vector2i(9, 9): 2,
	}
	var result := Explosion.compute(_border_only(), bombs, _cells([Vector2i(3, 3)]))
	check_eq(result.exploded_bombs, _cells([Vector2i(3, 3), Vector2i(5, 3), Vector2i(5, 4)]), "chain order")
	check(not result.exploded_bombs.has(Vector2i(9, 9)), "far bomb untouched")
	check(result.has_flame(Vector2i(6, 3)), "chained bomb has its own flames")
	check(result.has_flame(Vector2i(5, 7)), "second chain link flames")
	check_eq(_piece(result, Vector2i(5, 3)), Explosion.Piece.CENTER, "chained bomb cell is centre")
	check_eq(_piece(result, Vector2i(5, 7)), Explosion.Piece.END, "end of third bomb")


func test_each_bomb_once() -> void:
	var bombs: Dictionary[Vector2i, int] = {Vector2i(3, 5): 3, Vector2i(5, 5): 3}
	var result := Explosion.compute(_border_only(), bombs, _cells([Vector2i(3, 5), Vector2i(5, 5)]))
	check_eq(result.exploded_bombs.size(), 2, "two bombs, two explosions")
	check_eq(_piece(result, Vector2i(4, 5)), Explosion.Piece.ARM, "cell between bombs is an arm")


func test_brick_hit_twice_counted_once() -> void:
	var grid := _border_only()
	grid.set_cell(Vector2i(5, 5), ArenaGrid.Cell.BRICK)
	var bombs: Dictionary[Vector2i, int] = {Vector2i(5, 3): 3, Vector2i(3, 5): 3}
	var result := Explosion.compute(grid, bombs, _cells([Vector2i(5, 3), Vector2i(3, 5)]))
	check_eq(result.destroyed_bricks, _cells([Vector2i(5, 5)]), "brick listed once")


func test_brick_shields_in_same_chain() -> void:
	var grid := _border_only()
	grid.set_cell(Vector2i(5, 5), ArenaGrid.Cell.BRICK)
	var bombs: Dictionary[Vector2i, int] = {Vector2i(5, 3): 4, Vector2i(3, 5): 4}
	var result := Explosion.compute(grid, bombs, _cells([Vector2i(5, 3), Vector2i(3, 5)]))
	check(not result.has_flame(Vector2i(5, 6)), "brick still stops the other flame")
	check(not result.has_flame(Vector2i(6, 5)), "brick still stops the other flame")


func test_crossing_flames_merge() -> void:
	var bombs: Dictionary[Vector2i, int] = {Vector2i(5, 3): 3, Vector2i(3, 5): 3}
	var result := Explosion.compute(_border_only(), bombs, _cells([Vector2i(5, 3), Vector2i(3, 5)]))
	var cross: Explosion.Flame = result.flames.get(Vector2i(5, 5))
	check_eq(cross.piece, Explosion.Piece.CENTER, "crossing becomes centre")
	check_eq(cross.links, 15, "crossing links all 4 sides")
	check_eq(_piece(result, Vector2i(5, 6)), Explosion.Piece.END, "vertical end after crossing")
	check_eq(_piece(result, Vector2i(6, 5)), Explosion.Piece.END, "horizontal end after crossing")


func test_head_on_ends_make_arm() -> void:
	var bombs: Dictionary[Vector2i, int] = {Vector2i(3, 5): 1, Vector2i(5, 5): 1}
	var result := Explosion.compute(_border_only(), bombs, _cells([Vector2i(3, 5), Vector2i(5, 5)]))
	check_eq(_piece(result, Vector2i(4, 5)), Explosion.Piece.ARM, "two ends meeting make an arm")
	check_eq(_direction(result, Vector2i(4, 5)), Vector2i.RIGHT, "horizontal axis")


func test_power_ups_destroyed() -> void:
	var bombs: Dictionary[Vector2i, int] = {Vector2i(5, 5): 2}
	var power_ups := _cells([Vector2i(6, 5), Vector2i(9, 9), Vector2i(5, 3)])
	var result := Explosion.compute(_border_only(), bombs, _cells([Vector2i(5, 5)]), power_ups)
	check_eq(result.destroyed_power_ups, _cells([Vector2i(6, 5), Vector2i(5, 3)]), "power-ups in flames")
	check(result.has_flame(Vector2i(7, 5)), "power-up does not stop flame")


func test_unknown_trigger_ignored() -> void:
	var bombs: Dictionary[Vector2i, int] = {}
	var result := Explosion.compute(_border_only(), bombs, _cells([Vector2i(5, 5)]))
	check(result.flames.is_empty(), "no bomb, no flame")
