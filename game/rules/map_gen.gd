class_name MapGen
extends RefCounted
## Round maps: one generator per [enum Kind], all sharing the same layout rules.
## Pure logic, no nodes. The same RNG state always gives the same grid.
## [br][br]
## Shared rules (see [method fits]): border walls; no rock or tree near a spawn
## ([method rock_free_cells]); no 2 × 2 square of indestructible cells (border
## included); no 3 rocks or trees in a straight line; every walkable cell (floor, brick, water) has at least 2 walkable
## neighbours and all of them are connected; each spawn has at least 2 exits
## ([method spawn_exits]). Bricks fill [constant Tuning.BRICK_RATIO] of the free cells,
## never on water nor on [method ArenaGrid.spawn_safe_cells].

enum Kind { JUNGLE, RIVER }

const NAMES: Array[String] = ["Jungle", "River"]
## River ring, border included: a 5 × 5 loop of water around a 3 × 3 island.
const RIVER_RECT := Rect2i(4, 3, 5, 5)
const RIVER_ROCK_COUNT := Tuning.ROCK_COUNT - 6
## Manhattan distance around each spawn kept free of rocks and trees.
const SPAWN_ZONE := 2
const MIN_SPAWN_EXITS := 2
## Longest straight line of inner indestructible cells.
const MAX_RUN := 2

const _DIRECTIONS: Array[Vector2i] = [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]


static func generate(kind: Kind, rng: RandomNumberGenerator) -> ArenaGrid:
	var grid := ArenaGrid.new()
	for y: int in ArenaGrid.HEIGHT:
		for x: int in ArenaGrid.WIDTH:
			if x == 0 or y == 0 or x == ArenaGrid.WIDTH - 1 or y == ArenaGrid.HEIGHT - 1:
				grid.set_cell(Vector2i(x, y), ArenaGrid.Cell.WALL)
	var rocks := Tuning.ROCK_COUNT
	if kind == Kind.RIVER:
		_add_river(grid)
		rocks = RIVER_ROCK_COUNT
	_add_blocks(grid, rng, ArenaGrid.Cell.ROCK, rocks)
	_add_blocks(grid, rng, ArenaGrid.Cell.TREE, rng.randi_range(0, Tuning.MAX_BANANA_TREES))
	_add_bricks(grid, rng)
	return grid


## A map kind for the next round: random, never [param previous] twice in a row
## (pass -1 for the first round).
static func pick_kind(rng: RandomNumberGenerator, previous: int) -> Kind:
	var kinds: Array[Kind] = []
	for kind: Kind in Kind.values():
		if kind != previous:
			kinds.append(kind)
	return kinds[rng.randi_range(0, kinds.size() - 1)]


## The river loop cells, in flow order, starting at the top-left corner.
static func river_cells() -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var left := RIVER_RECT.position.x
	var top := RIVER_RECT.position.y
	var right := RIVER_RECT.end.x - 1
	var bottom := RIVER_RECT.end.y - 1
	for x: int in range(left, right):
		result.append(Vector2i(x, top))
	for y: int in range(top, bottom):
		result.append(Vector2i(right, y))
	for x: int in range(right, left, -1):
		result.append(Vector2i(x, bottom))
	for y: int in range(bottom, top, -1):
		result.append(Vector2i(left, y))
	return result


## Cells within [constant SPAWN_ZONE] steps of a spawn: never a rock or a tree.
static func rock_free_cells() -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for spawn: Vector2i in ArenaGrid.spawn_cells():
		result.append_array(_spawn_zone(spawn))
	return result


## True if [param grid] follows every shared layout rule (see class doc).
static func fits(grid: ArenaGrid) -> bool:
	if has_solid_square(grid) or not is_all_connected(grid):
		return false
	for y: int in range(1, ArenaGrid.HEIGHT - 1):
		for x: int in range(1, ArenaGrid.WIDTH - 1):
			var cell := Vector2i(x, y)
			if not grid.is_indestructible(cell) and _open_neighbours(grid, cell) < 2:
				return false
			if grid.is_indestructible(cell) and _longest_run(grid, cell) > MAX_RUN:
				return false
	for spawn: Vector2i in ArenaGrid.spawn_cells():
		if spawn_exits(grid, spawn) < MIN_SPAWN_EXITS:
			return false
	return true


static func has_solid_square(grid: ArenaGrid) -> bool:
	for y: int in ArenaGrid.HEIGHT - 1:
		for x: int in ArenaGrid.WIDTH - 1:
			if _is_solid_square(grid, Vector2i(x, y)):
				return true
	return false


## True if every walkable cell (not indestructible) can reach every other one.
static func is_all_connected(grid: ArenaGrid) -> bool:
	var start := ArenaGrid.spawn_cells()[0]
	var total := 0
	for y: int in ArenaGrid.HEIGHT:
		for x: int in ArenaGrid.WIDTH:
			if not grid.is_indestructible(Vector2i(x, y)):
				total += 1
	return _reach(grid, start, {}).size() == total


## Walkable cells just outside the spawn zone of [param spawn] that the spawn reaches
## through its zone: the ways out of the corner.
static func spawn_exits(grid: ArenaGrid, spawn: Vector2i) -> int:
	var zone := {}
	for cell: Vector2i in _spawn_zone(spawn):
		zone[cell] = true
	var exits := {}
	for cell: Vector2i in _reach(grid, spawn, zone):
		for direction: Vector2i in _DIRECTIONS:
			var next := cell + direction
			if not zone.has(next) and not grid.is_indestructible(next):
				exits[next] = true
	return exits.size()


static func _add_river(grid: ArenaGrid) -> void:
	var cells := river_cells()
	for index: int in cells.size():
		grid.set_flow(cells[index], cells[(index + 1) % cells.size()] - cells[index])


## Places up to [param count] indestructible [param kind] cells at random, each one
## only where the shared rules still hold.
static func _add_blocks(grid: ArenaGrid, rng: RandomNumberGenerator, kind: ArenaGrid.Cell, count: int) -> void:
	var banned := {}
	for cell: Vector2i in rock_free_cells():
		banned[cell] = true
	var candidates: Array[Vector2i] = []
	for y: int in range(1, ArenaGrid.HEIGHT - 1):
		for x: int in range(1, ArenaGrid.WIDTH - 1):
			var cell := Vector2i(x, y)
			if not banned.has(cell) and grid.get_cell(cell) == ArenaGrid.Cell.FLOOR and not grid.is_water(cell):
				candidates.append(cell)
	_shuffle(candidates, rng)
	var placed := 0
	for cell: Vector2i in candidates:
		if placed >= count:
			break
		if _open_neighbours(grid, cell) < 2:
			continue
		grid.set_cell(cell, kind)
		if _fits_after(grid, cell):
			placed += 1
		else:
			grid.set_cell(cell, ArenaGrid.Cell.FLOOR)


static func _add_bricks(grid: ArenaGrid, rng: RandomNumberGenerator) -> void:
	var safe := {}
	for cell: Vector2i in ArenaGrid.spawn_safe_cells():
		safe[cell] = true
	var candidates: Array[Vector2i] = []
	for y: int in ArenaGrid.HEIGHT:
		for x: int in ArenaGrid.WIDTH:
			var cell := Vector2i(x, y)
			if grid.get_cell(cell) == ArenaGrid.Cell.FLOOR and not grid.is_water(cell) and not safe.has(cell):
				candidates.append(cell)
	_shuffle(candidates, rng)
	for index: int in roundi(Tuning.BRICK_RATIO * candidates.size()):
		grid.set_cell(candidates[index], ArenaGrid.Cell.BRICK)


## The shared rules, checked only where a new block on [param cell] can break them.
static func _fits_after(grid: ArenaGrid, cell: Vector2i) -> bool:
	if _longest_run(grid, cell) > MAX_RUN:
		return false
	for offset: Vector2i in [Vector2i(-1, -1), Vector2i(0, -1), Vector2i(-1, 0), Vector2i.ZERO]:
		if _is_solid_square(grid, cell + offset):
			return false
	for direction: Vector2i in _DIRECTIONS:
		var next := cell + direction
		if not grid.is_indestructible(next) and _open_neighbours(grid, next) < 2:
			return false
	if not is_all_connected(grid):
		return false
	for spawn: Vector2i in ArenaGrid.spawn_cells():
		if spawn_exits(grid, spawn) < MIN_SPAWN_EXITS:
			return false
	return true


static func _is_solid_square(grid: ArenaGrid, top_left: Vector2i) -> bool:
	for offset: Vector2i in [Vector2i.ZERO, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.ONE]:
		if not grid.is_indestructible(top_left + offset):
			return false
	return true


## Longest horizontal or vertical line of inner indestructible cells through [param cell].
static func _longest_run(grid: ArenaGrid, cell: Vector2i) -> int:
	var longest := 0
	for axis: Vector2i in [Vector2i.RIGHT, Vector2i.DOWN]:
		var run := 1
		for side: int in [1, -1]:
			var next := cell + axis * side
			while _is_inner(next) and grid.is_indestructible(next):
				run += 1
				next += axis * side
		longest = maxi(longest, run)
	return longest


static func _is_inner(cell: Vector2i) -> bool:
	return cell.x > 0 and cell.y > 0 and cell.x < ArenaGrid.WIDTH - 1 and cell.y < ArenaGrid.HEIGHT - 1


static func _open_neighbours(grid: ArenaGrid, cell: Vector2i) -> int:
	var count := 0
	for direction: Vector2i in _DIRECTIONS:
		if not grid.is_indestructible(cell + direction):
			count += 1
	return count


static func _spawn_zone(spawn: Vector2i) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for dy: int in range(-SPAWN_ZONE, SPAWN_ZONE + 1):
		for dx: int in range(-SPAWN_ZONE, SPAWN_ZONE + 1):
			var cell := spawn + Vector2i(dx, dy)
			if absi(dx) + absi(dy) <= SPAWN_ZONE and _is_inner(cell):
				result.append(cell)
	return result


## Walkable cells reachable from [param start]; limited to [param within] unless empty.
static func _reach(grid: ArenaGrid, start: Vector2i, within: Dictionary) -> Array[Vector2i]:
	var seen := {start: true}
	var queue: Array[Vector2i] = [start]
	var head := 0
	while head < queue.size():
		var cell := queue[head]
		head += 1
		for direction: Vector2i in _DIRECTIONS:
			var next := cell + direction
			if seen.has(next) or grid.is_indestructible(next):
				continue
			if not within.is_empty() and not within.has(next):
				continue
			seen[next] = true
			queue.append(next)
	return queue


static func _shuffle(cells: Array[Vector2i], rng: RandomNumberGenerator) -> void:
	for i: int in range(cells.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp := cells[i]
		cells[i] = cells[j]
		cells[j] = tmp
