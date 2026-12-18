extends RefCounted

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


## Steps from `from` to every cell reached through `open` cells.
static func walk_steps(from: Vector2i, open: Dictionary[Vector2i, bool]) -> Dictionary[Vector2i, int]:
	var steps: Dictionary[Vector2i, int] = {from: 0}
	var queue: Array[Vector2i] = [from]
	var head := 0
	while head < queue.size():
		var cell := queue[head]
		head += 1
		for direction: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
			var next := cell + direction
			if open.has(next) and not steps.has(next):
				steps[next] = steps[cell] + 1
				queue.append(next)
	return steps
