extends RefCounted
## Random bricks-and-pillars arena used by the unit tests (the game uses MapGen).

const DEFAULT_BRICK_RATIO := 0.7


static func generate(rng: RandomNumberGenerator, brick_ratio := DEFAULT_BRICK_RATIO) -> ArenaGrid:
	var grid := ArenaGrid.new()
	var safe := {}
	for cell: Vector2i in ArenaGrid.spawn_safe_cells():
		safe[cell] = true

	var candidates: Array[Vector2i] = []
	for y: int in ArenaGrid.HEIGHT:
		for x: int in ArenaGrid.WIDTH:
			var cell := Vector2i(x, y)
			if x == 0 or y == 0 or x == ArenaGrid.WIDTH - 1 or y == ArenaGrid.HEIGHT - 1:
				grid.set_cell(cell, ArenaGrid.Cell.WALL)
			elif x % 2 == 0 and y % 2 == 0:
				grid.set_cell(cell, ArenaGrid.Cell.WALL)
			elif not safe.has(cell):
				candidates.append(cell)

	for i: int in range(candidates.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp := candidates[i]
		candidates[i] = candidates[j]
		candidates[j] = tmp
	var brick_count := roundi(clampf(brick_ratio, 0.0, 1.0) * candidates.size())
	for i: int in brick_count:
		grid.set_cell(candidates[i], ArenaGrid.Cell.BRICK)
	return grid
