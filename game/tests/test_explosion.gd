extends "res://tests/test_case.gd"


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
	return Explosion.sprite_of(flame.links).x if flame != null else -1


func _links(result: Explosion.Result, cell: Vector2i) -> int:
	var flame: Explosion.Flame = result.flames.get(cell)
	return flame.links if flame != null else -1


func _direction(result: Explosion.Result, cell: Vector2i) -> Vector2i:
	var flame: Explosion.Flame = result.flames.get(cell)
	if flame == null:
		return Vector2i(99, 99)
	return Vector2i(Vector2.RIGHT.rotated(Explosion.sprite_of(flame.links).y * PI / 2.0).round())


func test_range_and_pieces() -> void:
	var bombs: Dictionary[Vector2i, int] = {Vector2i(5, 5): 2}
	var result := Explosion.compute(_border_only(), bombs, _cells([Vector2i(5, 5)]))
	check_eq(result.flames.size(), 9, "1 centre + 4 x 2 cells")
	check_eq(_piece(result, Vector2i(5, 5)), Explosion.Piece.CROSS, "centre piece")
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


func test_flames_cross_the_sea() -> void:
	var grid := _border_only()
	grid.set_cell(Vector2i(5, 4), ArenaGrid.Cell.SEA)
	grid.set_cell(Vector2i(5, 3), ArenaGrid.Cell.SEA)
	grid.set_cell(Vector2i(5, 1), ArenaGrid.Cell.BRICK)
	var bombs: Dictionary[Vector2i, int] = {Vector2i(5, 5): 4}
	var result := Explosion.compute(grid, bombs, _cells([Vector2i(5, 5)]))
	check(result.has_flame(Vector2i(5, 4)) and result.has_flame(Vector2i(5, 3)), "flame over the sea")
	check(result.has_flame(Vector2i(5, 2)), "flame lands beyond the sea")
	check_eq(result.destroyed_bricks, _cells([Vector2i(5, 1)]), "brick across the sea broken")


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
	check_eq(_piece(result, Vector2i(5, 3)), Explosion.Piece.CROSS, "chained bomb cell is centre")
	check_eq(_piece(result, Vector2i(5, 7)), Explosion.Piece.END, "end of third bomb")


func test_chain_remembers_who_set_off_whom() -> void:
	var bombs: Dictionary[Vector2i, int] = {Vector2i(2, 5): 2, Vector2i(4, 5): 2, Vector2i(4, 7): 1, Vector2i(9, 9): 1}
	var result := Explosion.compute(_border_only(), bombs, _cells([Vector2i(2, 5)]))
	check_eq(result.chain(Vector2i(2, 5)), _cells([Vector2i(2, 5)]), "the first bomb starts its own chain")
	check_eq(result.chain(Vector2i(4, 5)), _cells([Vector2i(2, 5), Vector2i(4, 5)]), "second bomb set off by the first")
	check_eq(result.chain(Vector2i(4, 7)), _cells([Vector2i(2, 5), Vector2i(4, 5), Vector2i(4, 7)]),
			"third bomb set off by the second")
	check(not result.set_off_by.has(Vector2i(9, 9)), "a bomb out of reach is not in the chain")


func test_big_bomb_chained_by_small_bomb_reaches_full_range() -> void:
	var bombs: Dictionary[Vector2i, int] = {Vector2i(5, 5): 1, Vector2i(6, 5): 3}
	var result := Explosion.compute(_border_only(), bombs, _cells([Vector2i(5, 5)]))
	check_eq(result.exploded_bombs.size(), 2, "the small bomb set off the big one")
	check(result.has_flame(Vector2i(3, 5)), "the big bomb's arm runs on past the exploded small bomb")
	check(result.has_flame(Vector2i(9, 5)), "and the other way")
	var both := Explosion.compute(_border_only(), bombs, _cells([Vector2i(6, 5), Vector2i(5, 5)]))
	check_eq(both.flames.keys().size(), result.flames.size(), "same flames whatever the trigger order")
	for cell: Vector2i in result.flames:
		check(both.has_flame(cell), "flame %s in both orders" % cell)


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
	check_eq(Explosion.sprite_of(cross.links).x, Explosion.Piece.CROSS, "crossing becomes centre")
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


func test_rocks_and_empty_trees_stop_flames() -> void:
	var grid := _border_only()
	grid.set_cell(Vector2i(7, 5), ArenaGrid.Cell.ROCK)
	grid.set_cell(Vector2i(3, 5), ArenaGrid.Cell.TREE_EMPTY)
	var bombs: Dictionary[Vector2i, int] = {Vector2i(5, 5): 4}
	var result := Explosion.compute(grid, bombs, _cells([Vector2i(5, 5)]))
	check(not result.has_flame(Vector2i(7, 5)) and not result.has_flame(Vector2i(8, 5)), "rock stops")
	check(not result.has_flame(Vector2i(3, 5)) and not result.has_flame(Vector2i(2, 5)), "tree stops")
	check(result.destroyed_bricks.is_empty() and result.hit_trees.is_empty(), "nothing destroyed or shaken")


func test_tree_with_bananas_is_hit_once() -> void:
	var grid := _border_only()
	grid.set_cell(Vector2i(5, 5), ArenaGrid.Cell.TREE)
	var bombs: Dictionary[Vector2i, int] = {Vector2i(5, 3): 3, Vector2i(3, 5): 3}
	var result := Explosion.compute(grid, bombs, _cells([Vector2i(5, 3), Vector2i(3, 5)]))
	check_eq(result.hit_trees, _cells([Vector2i(5, 5)]), "tree listed once")
	check(not result.has_flame(Vector2i(5, 5)) and not result.has_flame(Vector2i(5, 6)), "tree stops flames")


func test_boxed_bomb_is_solo_and_t_next_to_wall() -> void:
	var grid := _border_only()
	for cell: Vector2i in [Vector2i(4, 5), Vector2i(6, 5), Vector2i(5, 4), Vector2i(5, 6)]:
		grid.set_cell(cell, ArenaGrid.Cell.ROCK)
	var bombs: Dictionary[Vector2i, int] = {Vector2i(5, 5): 2, Vector2i(1, 3): 2}
	var result := Explosion.compute(grid, bombs, _cells([Vector2i(5, 5), Vector2i(1, 3)]))
	check_eq(_piece(result, Vector2i(5, 5)), Explosion.Piece.SOLO, "boxed bomb: solo piece")
	check_eq(_piece(result, Vector2i(1, 3)), Explosion.Piece.TEE, "bomb against the left wall: T")
	check_eq(Explosion.sprite_of(result.flames[Vector2i(1, 3)].links).y, 3, "T closed side faces the wall")


func test_sprite_of_every_mask() -> void:
	var up := Explosion.LINK_UP
	var down := Explosion.LINK_DOWN
	var left := Explosion.LINK_LEFT
	var right := Explosion.LINK_RIGHT
	var expected: Dictionary[int, Vector2i] = {
		0: Vector2i(Explosion.Piece.SOLO, 0),
		up | down | left | right: Vector2i(Explosion.Piece.CROSS, 0),
		left | right: Vector2i(Explosion.Piece.ARM, 0),
		up | down: Vector2i(Explosion.Piece.ARM, 1),
		left: Vector2i(Explosion.Piece.END, 0),
		up: Vector2i(Explosion.Piece.END, 1),
		right: Vector2i(Explosion.Piece.END, 2),
		down: Vector2i(Explosion.Piece.END, 3),
		left | right | down: Vector2i(Explosion.Piece.TEE, 0),
		up | down | left: Vector2i(Explosion.Piece.TEE, 1),
		left | right | up: Vector2i(Explosion.Piece.TEE, 2),
		up | down | right: Vector2i(Explosion.Piece.TEE, 3),
		left | down: Vector2i(Explosion.Piece.CORNER, 0),
		left | up: Vector2i(Explosion.Piece.CORNER, 1),
		up | right: Vector2i(Explosion.Piece.CORNER, 2),
		right | down: Vector2i(Explosion.Piece.CORNER, 3),
	}
	check_eq(expected.size(), 16, "all 16 masks listed")
	for links: int in expected:
		check_eq(Explosion.sprite_of(links), expected[links], "mask %d" % links)


func test_each_cell_belongs_to_the_first_flame_to_reach_it() -> void:
	# A (5,5) range 3 sets off B (7,5) range 1: B's flame is B's, even though A set it off.
	var bombs: Dictionary[Vector2i, int] = {Vector2i(5, 5): 3, Vector2i(7, 5): 1}
	var grid := _border_only()
	grid.set_cell(Vector2i(7, 3), ArenaGrid.Cell.BRICK)
	grid.set_cell(Vector2i(5, 2), ArenaGrid.Cell.BRICK)
	var result := Explosion.compute(grid, bombs, _cells([Vector2i(5, 5)]))
	check_eq(result.sources.get(Vector2i(6, 5)), Vector2i(5, 5), "between them, A is as close and went off first")
	check_eq(result.sources.get(Vector2i(7, 5)), Vector2i(5, 5), "B's own cell: A's flame got there first")
	check_eq(result.sources.get(Vector2i(8, 5)), Vector2i(7, 5), "past B: only B's flame")
	check_eq(result.sources.get(Vector2i(7, 4)), Vector2i(7, 4) + Vector2i.DOWN, "B's own arm")
	check_eq(result.sources.get(Vector2i(4, 5)), Vector2i(5, 5), "A's own arm")
	check_eq(result.sources.get(Vector2i(5, 2)), Vector2i(5, 5), "A's brick")
	check(not result.sources.has(Vector2i(7, 3)), "a brick out of reach is no one's")


func test_bomb_under_a_player_loses_to_the_flame_that_set_it_off() -> void:
	# A (3,5) range 2 sets off B (5,5): someone standing on B burns in A's flame.
	var bombs: Dictionary[Vector2i, int] = {Vector2i(3, 5): 2, Vector2i(5, 5): 2}
	var result := Explosion.compute(_border_only(), bombs, _cells([Vector2i(3, 5)]))
	check_eq(result.sources.get(Vector2i(5, 5)), Vector2i(3, 5), "B's cell is A's")
	check_eq(result.sources.get(Vector2i(5, 6)), Vector2i(5, 5), "B's arm is B's")


func test_same_wave_closest_bomb_wins() -> void:
	# A (3,5) range 3 and B (7,5) range 3 go off together: (6,5) is closer to B.
	var bombs: Dictionary[Vector2i, int] = {Vector2i(3, 5): 3, Vector2i(7, 5): 3}
	var result := Explosion.compute(_border_only(), bombs, _cells([Vector2i(3, 5), Vector2i(7, 5)]))
	check_eq(result.sources.get(Vector2i(6, 5)), Vector2i(7, 5), "B is closer")
	check_eq(result.sources.get(Vector2i(4, 5)), Vector2i(3, 5), "A is closer")
	check_eq(result.sources.get(Vector2i(5, 5)), Vector2i(3, 5), "a tie goes to the bomb that went off first")


func test_bots_skip_sources() -> void:
	var bombs: Dictionary[Vector2i, int] = {Vector2i(5, 5): 2}
	var result := Explosion.compute(_border_only(), bombs, _cells([Vector2i(5, 5)]), [], false)
	check(result.sources.is_empty(), "no sources without flames")


func test_cannon_cell_has_no_flame() -> void:
	var cannon := Cannons.cell(0)
	var bombs: Dictionary[Vector2i, int] = {cannon: Cannons.RANGE}
	var result := Explosion.compute(_border_only(), bombs, _cells([cannon]))
	check(not result.flames.has(cannon), "no flame on the cannon's wall cell")
	check_eq(_piece(result, cannon + Vector2i.RIGHT), Explosion.Piece.ARM, "flame leaves the muzzle as an arm")
