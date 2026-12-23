extends RefCounted

const DEFAULT_BRICK_RATIO := 0.7
const GLYPHS: Dictionary[String, ArenaGrid.Cell] = {
	"#": ArenaGrid.Cell.WALL,
	"b": ArenaGrid.Cell.BRICK,
	"R": ArenaGrid.Cell.ROCK,
	"T": ArenaGrid.Cell.TREE,
}


## A hand-drawn arena: one text per inner row, any other letter is floor. The outer wall is added.
static func from_rows(rows: Array[String]) -> ArenaGrid:
	var grid := ArenaGrid.new()
	for y: int in ArenaGrid.HEIGHT:
		for x: int in ArenaGrid.WIDTH:
			var is_inner := x > 0 and y > 0 and x < ArenaGrid.WIDTH - 1 and y < ArenaGrid.HEIGHT - 1
			var glyph := rows[y - 1][x - 1] if is_inner else "#"
			grid.set_cell(Vector2i(x, y), GLYPHS.get(glyph, ArenaGrid.Cell.FLOOR))
	return grid


static func open_arena() -> ArenaGrid:
	var rows: Array[String] = []
	for y: int in ArenaGrid.HEIGHT - 2:
		rows.append(".".repeat(ArenaGrid.WIDTH - 2))
	return from_rows(rows)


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
