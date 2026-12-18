class_name MapQuality
extends RefCounted
## Measures how a map plays. It runs many times inside the map generator, so cells are indexes into
## packed arrays. Neighbours are read without a bounds check: the grid needs its outer wall.
## "Cleared map" means that every brick counts as floor.

const _WIDTH := ArenaGrid.WIDTH
const _SIZE := ArenaGrid.WIDTH * ArenaGrid.HEIGHT
const _STEPS: Array[int] = [-_WIDTH, _WIDTH, -1, 1]
const _FLOOR := ArenaGrid.Cell.FLOOR
const _BRICK := ArenaGrid.Cell.BRICK


## The cell kinds that the other functions read.
static func cells_of(grid: ArenaGrid) -> PackedByteArray:
	return grid.to_array().slice(0, _SIZE)


static func spawn_indexes() -> PackedInt32Array:
	var result := PackedInt32Array()
	for spawn: Vector2i in ArenaGrid.spawn_cells():
		result.append(spawn.y * _WIDTH + spawn.x)
	return result


static func is_passable(kind: int) -> bool:
	return kind == _FLOOR or kind == _BRICK


## Cleared map: steps from the nearest start to each cell, -1 when it is out of reach.
static func walk_distances(cells: PackedByteArray, starts: PackedInt32Array) -> PackedInt32Array:
	var distances := PackedInt32Array()
	distances.resize(_SIZE)
	distances.fill(-1)
	var queue := starts.duplicate()
	for start: int in starts:
		distances[start] = 0
	var head := 0
	while head < queue.size():
		var cell := queue[head]
		head += 1
		for step: int in _STEPS:
			var next := cell + step
			if distances[next] < 0 and is_passable(cells[next]):
				distances[next] = distances[cell] + 1
				queue.append(next)
	return distances


## Seconds to go from start to each cell, INF when it is out of reach.
static func travel_seconds(cells: PackedByteArray, start: int) -> PackedFloat64Array:
	var seconds := PackedFloat64Array()
	seconds.resize(_SIZE)
	seconds.fill(INF)
	seconds[start] = 0.0
	# Two queues replace the priority queue of Dijkstra: each has one entry cost, so it stays sorted.
	var floors := PackedInt32Array([start])
	var bricks := PackedInt32Array()
	var floor_head := 0
	var brick_head := 0
	while floor_head < floors.size() or brick_head < bricks.size():
		var cell: int
		if brick_head >= bricks.size() or (floor_head < floors.size()
				and seconds[floors[floor_head]] <= seconds[bricks[brick_head]]):
			cell = floors[floor_head]
			floor_head += 1
		else:
			cell = bricks[brick_head]
			brick_head += 1
		var reached := seconds[cell] + 1.0 / Tuning.BASE_SPEED
		for step: int in _STEPS:
			var next := cell + step
			if seconds[next] != INF:
				continue
			if cells[next] == _FLOOR:
				seconds[next] = reached
				floors.append(next)
			elif cells[next] == _BRICK:
				seconds[next] = reached + Tuning.MAP_BRICK_SECONDS
				bricks.append(next)
	return seconds


## Seconds until two players who walk to each other meet, for the spawn pairs
## 0-1, 0-2, 0-3, 1-2, 1-3, 2-3. The first and the last pair are the diagonals.
static func contact_seconds(cells: PackedByteArray) -> PackedFloat64Array:
	var spawns := spawn_indexes()
	var result := PackedFloat64Array()
	for from: int in spawns.size() - 1:
		var seconds := travel_seconds(cells, spawns[from])
		for to: int in range(from + 1, spawns.size()):
			result.append(seconds[spawns[to]] / 2.0)
	return result


## Every open cell is reachable from a spawn.
static func is_all_connected(grid: ArenaGrid) -> bool:
	var cells := cells_of(grid)
	var reached := _SIZE - walk_distances(cells, [spawn_indexes()[0]]).count(-1)
	return reached == cells.count(_FLOOR) + cells.count(_BRICK)


## The cells with dead ends of at most MAP_NOOK_LENGTH cells filled in.
static func without_nooks(cells: PackedByteArray) -> PackedByteArray:
	var result := cells.duplicate()
	for depth: int in Tuning.MAP_NOOK_LENGTH:
		var ends := PackedInt32Array()
		for cell: int in _SIZE:
			if is_passable(result[cell]):
				var exits := 0
				for step: int in _STEPS:
					exits += int(is_passable(result[cell + step]))
				if exits <= 1:
					ends.append(cell)
		for cell: int in ends:
			result[cell] = ArenaGrid.Cell.ROCK
	return result


## Cleared map: the number of 2x2 squares without any block.
static func open_squares(cells: PackedByteArray) -> int:
	var count := 0
	for y: int in range(1, ArenaGrid.HEIGHT - 2):
		for cell: int in range(y * _WIDTH + 1, y * _WIDTH + _WIDTH - 2):
			if is_passable(cells[cell]) and is_passable(cells[cell + 1]) \
					and is_passable(cells[cell + _WIDTH]) and is_passable(cells[cell + _WIDTH + 1]):
				count += 1
	return count


## Cleared map: cells that cut the map in two when they are blocked (Tarjan's articulation points).
static func chokes(cells: PackedByteArray) -> int:
	var order := PackedInt32Array()
	order.resize(_SIZE)
	var lowest := PackedInt32Array()
	lowest.resize(_SIZE)
	var next_side := PackedByteArray()
	next_side.resize(_SIZE)
	var is_choke := PackedByteArray()
	is_choke.resize(_SIZE)
	var visited := 0
	for root: int in _SIZE:
		if order[root] > 0 or not is_passable(cells[root]):
			continue
		var root_branches := 0
		var path := PackedInt32Array([root])
		visited += 1
		order[root] = visited
		lowest[root] = visited
		while not path.is_empty():
			var cell := path[-1]
			if next_side[cell] < _STEPS.size():
				var next := cell + _STEPS[next_side[cell]]
				next_side[cell] += 1
				if not is_passable(cells[next]):
					continue
				if order[next] > 0:
					# This includes the parent: for cut cells (not cut edges) that changes nothing.
					lowest[cell] = mini(lowest[cell], order[next])
					continue
				visited += 1
				order[next] = visited
				lowest[next] = visited
				path.append(next)
				continue
			path.resize(path.size() - 1)
			if path.is_empty():
				break
			var parent := path[-1]
			lowest[parent] = mini(lowest[parent], lowest[cell])
			if parent == root:
				root_branches += 1
			elif lowest[cell] >= order[parent]:
				is_choke[parent] = 1
		if root_branches > 1:
			is_choke[root] = 1
	return is_choke.count(1)
