class_name MapGen
extends RefCounted

enum Kind { JUNGLE, RIVER, CHRISTMAS, PIRATE, ZOO, REEF }

const NAMES: Array[String] = ["Jungle", "River", "Christmas", "Pirate", "Zoo", "Reef"]
const RIVER_RECT := Rect2i(4, 3, 5, 5)
const SEA_ROW := ArenaGrid.HEIGHT / 2
const BRIDGE_COLUMNS: Array[int] = [3, 6, 9]
const SPAWN_ZONE := 2
const MIN_SPAWN_EXITS := 2
const MAX_RUN := 2

const _DIRECTIONS: Array[Vector2i] = [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]


static func generate(kind: Kind, rng: RandomNumberGenerator) -> ArenaGrid:
	var grid := ArenaGrid.new()
	for y: int in ArenaGrid.HEIGHT:
		for x: int in ArenaGrid.WIDTH:
			if x == 0 or y == 0 or x == ArenaGrid.WIDTH - 1 or y == ArenaGrid.HEIGHT - 1:
				grid.set_cell(Vector2i(x, y), ArenaGrid.Cell.WALL)
	var rocks := Tuning.ROCK_COUNT
	var lanes := 0
	if kind == Kind.JUNGLE:
		rocks = Tuning.JUNGLE_ROCK_COUNT
		lanes = Tuning.JUNGLE_MIN_OPEN_LANES
	if kind == Kind.RIVER:
		_add_river(grid)
		rocks = Tuning.RIVER_ROCK_COUNT
	var kept_open: Array[Vector2i] = []
	var brick_free: Array[Vector2i] = []
	if kind == Kind.PIRATE:
		for x: int in range(1, ArenaGrid.WIDTH - 1):
			if not BRIDGE_COLUMNS.has(x):
				grid.set_cell(Vector2i(x, SEA_ROW), ArenaGrid.Cell.SEA)
		rocks = Tuning.PIRATE_ROCK_COUNT
		kept_open = pirate_open_cells()
	if kind == Kind.REEF:
		rocks = Tuning.REEF_ROCK_COUNT
		kept_open = reef_open_cells()
		brick_free = kept_open
	var mirror := kind == Kind.CHRISTMAS or kind == Kind.REEF
	if kind == Kind.CHRISTMAS:
		_add_ponds(grid, rng)
	if kind == Kind.PIRATE:
		# Chests go first, so the rocks never leave them without room: always 1, sometimes 2.
		var chests := 2 if rng.randf() < Tuning.PIRATE_SECOND_CHEST_CHANCE else 1
		_add_blocks(grid, rng, ArenaGrid.Cell.TREE, chests, mirror, lanes, kept_open)
		_add_blocks(grid, rng, ArenaGrid.Cell.ROCK, rocks, mirror, lanes, kept_open)
	else:
		_add_blocks(grid, rng, ArenaGrid.Cell.ROCK, rocks, mirror, lanes, kept_open)
		_add_blocks(grid, rng, ArenaGrid.Cell.TREE, rng.randi_range(0, Tuning.MAX_BANANA_TREES), mirror, lanes,
				kept_open)
	_add_bricks(grid, rng, mirror, brick_free, Tuning.REEF_BRICK_RATIO if kind == Kind.REEF else Tuning.BRICK_RATIO)
	return grid


static func pick_kind(rng: RandomNumberGenerator, previous: int, allowed: Array[int] = []) -> Kind:
	var pool: Array[int] = allowed if not allowed.is_empty() else all_kinds()
	var kinds: Array[Kind] = []
	for kind: int in pool:
		if kind != previous and Kind.values().has(kind):
			kinds.append(kind as Kind)
	if kinds.is_empty():
		return (previous if Kind.values().has(previous) else Kind.JUNGLE) as Kind
	return kinds[rng.randi_range(0, kinds.size() - 1)]


static func all_kinds() -> Array[int]:
	var result: Array[int] = []
	result.assign(Kind.values())
	return result


static func toggle_kind(allowed: Array[int], kind: int) -> Array[int]:
	var result: Array[int] = allowed.duplicate()
	if not Kind.values().has(kind):
		return result
	if result.has(kind):
		if result.size() > 1:
			result.erase(kind)
	else:
		result.append(kind)
		result.sort()
	return result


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


## Pirate: never a rock or tree on a bridge or right in front of a cannon, so bridges stay open
## and every shot reaches a few cells.
static func pirate_open_cells() -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for x: int in BRIDGE_COLUMNS:
		result.append(Vector2i(x, SEA_ROW))
	for shot: int in Cannons.CELLS.size():
		for step: int in range(1, Cannons.CLEAR_CELLS + 1):
			result.append(Cannons.cell(shot) + Cannons.direction(shot) * step)
	return result


## Reef: vents, the cells around them and the outer ring (every vent touches it) stay bare sand, so every vent
## is a walk away from every spawn and from the other pair without breaking a brick.
static func reef_open_cells() -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for vent: Vector2i in Oxygen.CELLS:
		result.append(vent)
		for direction: Vector2i in _DIRECTIONS:
			result.append(vent + direction)
	for y: int in range(1, ArenaGrid.HEIGHT - 1):
		for x: int in range(1, ArenaGrid.WIDTH - 1):
			var cell := Vector2i(x, y)
			if _is_reef_ring(cell) and not result.has(cell):
				result.append(cell)
	return result


static func _is_reef_ring(cell: Vector2i) -> bool:
	return _is_inner(cell) and (cell.x == 1 or cell.y == 1 or cell.x == ArenaGrid.WIDTH - 2
			or cell.y == ArenaGrid.HEIGHT - 2)


static func rock_free_cells() -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for spawn: Vector2i in ArenaGrid.spawn_cells():
		result.append_array(_spawn_zone(spawn))
	return result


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


static func open_lanes(grid: ArenaGrid) -> Vector2i:
	var rows := 0
	for y: int in range(1, ArenaGrid.HEIGHT - 1):
		if _lane_is_open(grid, Vector2i(1, y), Vector2i.RIGHT, ArenaGrid.WIDTH - 2):
			rows += 1
	var columns := 0
	for x: int in range(1, ArenaGrid.WIDTH - 1):
		if _lane_is_open(grid, Vector2i(x, 1), Vector2i.DOWN, ArenaGrid.HEIGHT - 2):
			columns += 1
	return Vector2i(rows, columns)


static func has_solid_square(grid: ArenaGrid) -> bool:
	for y: int in ArenaGrid.HEIGHT - 1:
		for x: int in ArenaGrid.WIDTH - 1:
			if _is_solid_square(grid, Vector2i(x, y)):
				return true
	return false


## Every open cell is reachable from a spawn; on Christmas, without crossing a pond, so players
## and bots (who walk around ice) can go anywhere on the snow.
static func is_all_connected(grid: ArenaGrid) -> bool:
	var start := ArenaGrid.spawn_cells()[0]
	var total := 0
	for y: int in ArenaGrid.HEIGHT:
		for x: int in ArenaGrid.WIDTH:
			var cell := Vector2i(x, y)
			if not grid.is_indestructible(cell) and not grid.is_ice(cell):
				total += 1
	return _reach(grid, start, {}, true).size() == total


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


static func _add_ponds(grid: ArenaGrid, rng: RandomNumberGenerator) -> void:
	var spots := pond_spots()
	if spots.is_empty():
		return
	var pond := spots[rng.randi_range(0, spots.size() - 1)]
	for rect: Rect2i in [pond, mirror_rect(pond)]:
		for y: int in range(rect.position.y, rect.end.y):
			for x: int in range(rect.position.x, rect.end.x):
				grid.set_ice(Vector2i(x, y), true)


static func pond_spots() -> Array[Rect2i]:
	var size := Tuning.POND_SIZE
	var banned := {}
	for cell: Vector2i in rock_free_cells() + ArenaGrid.spawn_safe_cells():
		banned[cell] = true
	var result: Array[Rect2i] = []
	for y: int in range(2, ArenaGrid.HEIGHT - 1 - size):
		for x: int in range(2, ArenaGrid.WIDTH - 1 - size):
			var pond := Rect2i(x, y, size, size)
			if pond.grow(1).intersects(mirror_rect(pond)):
				continue
			# A free cell between the pond and the spawn zones: no slide on a player's first steps.
			var free := true
			for cell: Vector2i in banned:
				for step: Vector2i in [Vector2i.ZERO, Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
					free = free and not pond.has_point(cell + step)
			if free:
				result.append(pond)
	return result


static func mirror_rect(rect: Rect2i) -> Rect2i:
	return Rect2i(mirror_cell(rect.end - Vector2i.ONE), rect.size)


static func mirror_cell(cell: Vector2i) -> Vector2i:
	return Vector2i(ArenaGrid.WIDTH - 1 - cell.x, ArenaGrid.HEIGHT - 1 - cell.y)


static func _add_blocks(grid: ArenaGrid, rng: RandomNumberGenerator, kind: ArenaGrid.Cell, count: int,
		mirror: bool, min_lanes: int, kept_open: Array[Vector2i]) -> void:
	var banned := {}
	for cell: Vector2i in rock_free_cells() + kept_open:
		banned[cell] = true
	var candidates: Array[Vector2i] = []
	for y: int in range(1, ArenaGrid.HEIGHT - 1):
		for x: int in range(1, ArenaGrid.WIDTH - 1):
			var cell := Vector2i(x, y)
			if not banned.has(cell) and grid.get_cell(cell) == ArenaGrid.Cell.FLOOR and not grid.is_water(cell) \
					and not grid.is_ice(cell):
				candidates.append(cell)
	_shuffle(candidates, rng)
	var placed := 0
	for cell: Vector2i in candidates:
		if placed >= count:
			break
		if _open_neighbours(grid, cell) < 2:
			continue
		var twin := mirror_cell(cell)
		var cells: Array[Vector2i] = [cell]
		if mirror and twin != cell:
			if grid.get_cell(twin) != ArenaGrid.Cell.FLOOR or _open_neighbours(grid, twin) < 2:
				continue
			cells.append(twin)
		if placed + cells.size() > count:
			continue
		for each: Vector2i in cells:
			grid.set_cell(each, kind)
		var ok := true
		for each: Vector2i in cells:
			ok = ok and _fits_after(grid, each)
		if ok and min_lanes > 0:
			var lanes := open_lanes(grid)
			ok = lanes.x >= min_lanes and lanes.y >= min_lanes
		if ok:
			placed += cells.size()
		else:
			for each: Vector2i in cells:
				grid.set_cell(each, ArenaGrid.Cell.FLOOR)


static func _add_bricks(grid: ArenaGrid, rng: RandomNumberGenerator, mirror: bool, brick_free: Array[Vector2i],
		ratio: float) -> void:
	var safe := {}
	for cell: Vector2i in ArenaGrid.spawn_safe_cells() + brick_free:
		safe[cell] = true
	var candidates: Array[Vector2i] = []
	for y: int in ArenaGrid.HEIGHT:
		for x: int in ArenaGrid.WIDTH:
			var cell := Vector2i(x, y)
			if grid.get_cell(cell) == ArenaGrid.Cell.FLOOR and not grid.is_water(cell) and not grid.is_ice(cell) \
					and not safe.has(cell):
				candidates.append(cell)
	if mirror:
		var half: Array[Vector2i] = []
		for cell: Vector2i in candidates:
			var twin := mirror_cell(cell)
			if cell.y * ArenaGrid.WIDTH + cell.x <= twin.y * ArenaGrid.WIDTH + twin.x:
				half.append(cell)
		_shuffle(half, rng)
		for index: int in roundi(ratio * half.size()):
			grid.set_cell(half[index], ArenaGrid.Cell.BRICK)
			grid.set_cell(mirror_cell(half[index]), ArenaGrid.Cell.BRICK)
		return
	_shuffle(candidates, rng)
	for index: int in roundi(ratio * candidates.size()):
		grid.set_cell(candidates[index], ArenaGrid.Cell.BRICK)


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


static func _lane_is_open(grid: ArenaGrid, start: Vector2i, step: Vector2i, length: int) -> bool:
	for index: int in length:
		if grid.is_indestructible(start + step * index):
			return false
	return true


static func _is_solid_square(grid: ArenaGrid, top_left: Vector2i) -> bool:
	for offset: Vector2i in [Vector2i.ZERO, Vector2i.RIGHT, Vector2i.DOWN, Vector2i.ONE]:
		if not grid.is_indestructible(top_left + offset):
			return false
	return true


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


static func _reach(grid: ArenaGrid, start: Vector2i, within: Dictionary, avoid_ice := false) -> Array[Vector2i]:
	var seen := {start: true}
	var queue: Array[Vector2i] = [start]
	var head := 0
	while head < queue.size():
		var cell := queue[head]
		head += 1
		for direction: Vector2i in _DIRECTIONS:
			var next := cell + direction
			if seen.has(next) or grid.is_indestructible(next) or (avoid_ice and grid.is_ice(next)):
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
