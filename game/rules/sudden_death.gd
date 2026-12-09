class_name SuddenDeath
extends RefCounted

enum Hit { NONE, PUSH, KILL }


## Start corners of the spiral, clockwise from the top-left.
enum Corner { TOP_LEFT, TOP_RIGHT, BOTTOM_RIGHT, BOTTOM_LEFT }


## The square nearest the centre of the playable area that the chain can end in.
static func centre_area() -> Rect2i:
	var top_left := Vector2i(ArenaGrid.WIDTH - Tuning.FINAL_AREA, ArenaGrid.HEIGHT - Tuning.FINAL_AREA) / 2
	if not _on_chain_colour(top_left):
		top_left.x += 1
	return Rect2i(top_left, Vector2i.ONE * Tuning.FINAL_AREA)


## Host: a random final area that does not touch the outer ring of playable cells, among those
## with the most cells a player can stand on or dig to (floor or brick, no water).
static func pick_final_area(grid: ArenaGrid, rng: RandomNumberGenerator) -> Rect2i:
	var best: Array[Rect2i] = []
	var best_open := -1
	for y: int in range(2, ArenaGrid.HEIGHT - 1 - Tuning.FINAL_AREA):
		for x: int in range(2, ArenaGrid.WIDTH - 1 - Tuning.FINAL_AREA):
			var area := Rect2i(x, y, Tuning.FINAL_AREA, Tuning.FINAL_AREA)
			if not _on_chain_colour(area.position):
				continue
			var open := _open_cells(grid, area)
			if open > best_open:
				best.clear()
				best_open = open
			if open == best_open:
				best.append(area)
	return best[rng.randi_range(0, best.size() - 1)]


## A final area the host may send: the right size, off the outer ring of playable cells, on a
## square the chain can end in.
static func is_valid_area(area: Rect2i) -> bool:
	return area.size == Vector2i.ONE * Tuning.FINAL_AREA and area.position.x >= 2 and area.position.y >= 2 \
			and area.end.x <= ArenaGrid.WIDTH - 2 and area.end.y <= ArenaGrid.HEIGHT - 2 \
			and _on_chain_colour(area.position)


## Like a chess board, each step of the chain changes colour, and the arena has one cell more of
## the corners' colour. The chain covers every cell, so the final area must start on that colour too.
static func _on_chain_colour(cell: Vector2i) -> bool:
	return (cell.x + cell.y) % 2 == 0


## The cells that close, in order: one unbroken chain (each block next to the one before) from
## `corner` (a Corner), turning clockwise or not, that winds toward `final_area` along the cells
## already closed, then closes the final area: its ring, then its middle.
static func closing_order(final_area: Rect2i, corner: int = Corner.TOP_LEFT, clockwise: bool = true) -> Array[Vector2i]:
	# Built clockwise from the top-left in a frame that is mirrored and turned to fit.
	var flip_x := corner == Corner.TOP_RIGHT or corner == Corner.BOTTOM_RIGHT
	var flip_y := corner == Corner.BOTTOM_RIGHT or corner == Corner.BOTTOM_LEFT
	var swap := clockwise == (flip_x != flip_y)
	var size := Vector2i(ArenaGrid.HEIGHT, ArenaGrid.WIDTH) if swap else Vector2i(ArenaGrid.WIDTH, ArenaGrid.HEIGHT)
	var first := _swap(_flip(final_area.position, flip_x, flip_y), swap)
	var last := _swap(_flip(final_area.end - Vector2i.ONE, flip_x, flip_y), swap)
	var frame_area := Rect2i(first.min(last), (first - last).abs() + Vector2i.ONE)
	var result: Array[Vector2i] = []
	for cell: Vector2i in _chain(size, frame_area):
		result.append(_flip(_swap(cell, swap), flip_x, flip_y))
	return result


## Index of the first final area cell in a closing order.
static func final_area_index() -> int:
	return (ArenaGrid.WIDTH - 2) * (ArenaGrid.HEIGHT - 2) - Tuning.FINAL_AREA * Tuning.FINAL_AREA


## Clockwise from the top-left of a `size` arena: every playable cell outside `area`, then `area`.
static func _chain(size: Vector2i, area: Rect2i) -> Array[Vector2i]:
	var free: Dictionary[Vector2i, bool] = {}
	for y: int in range(1, size.y - 1):
		for x: int in range(1, size.x - 1):
			if not area.has_point(Vector2i(x, y)):
				free[Vector2i(x, y)] = true
	# The outside part must end next to a corner of the final area (the colour rule).
	var ring := _ring(area)
	var ends: Dictionary[Vector2i, Vector2i] = {}
	for index: int in range(0, ring.size(), Tuning.FINAL_AREA - 1):
		for direction: Vector2i in Explosion.DIRECTIONS:
			if free.has(ring[index] + direction):
				ends[ring[index] + direction] = ring[index]
	var path: Array[Vector2i] = [Vector2i.ONE]
	free.erase(Vector2i.ONE)
	if not _extend(path, free, ends, Vector2i.RIGHT, size, area):
		push_error("[SuddenDeath] no chain for %s" % area)
		return path
	var start := ring.find(ends[path.back()])
	path.append_array(ring.slice(start) + ring.slice(0, start))
	path.append(area.position + area.size / 2)
	return path


## Depth first: the next cell is the one nearest the arena edge (see _layer), then a left turn,
## straight, a right turn; step back when the cells left can no longer be closed in one chain.
static func _extend(path: Array[Vector2i], free: Dictionary[Vector2i, bool], ends: Dictionary[Vector2i, Vector2i],
		heading: Vector2i, size: Vector2i, area: Rect2i) -> bool:
	if free.is_empty():
		return ends.has(path.back())
	var at: Vector2i = path.back()
	var options: Array[Vector3] = []
	var turns: Array[Vector2i] = [Vector2i(heading.y, -heading.x), heading, Vector2i(-heading.y, heading.x)]
	for rank: int in turns.size():
		if free.has(at + turns[rank]):
			options.append(Vector3(_layer(at + turns[rank], size, area), rank, 0.0))
	options.sort_custom(func(a: Vector3, b: Vector3) -> bool: return a.x < b.x or (a.x == b.x and a.y < b.y))
	for option: Vector3 in options:
		var turn := turns[int(option.y)]
		var next := at + turn
		free.erase(next)
		path.append(next)
		if _can_finish(free, next, ends) and _extend(path, free, ends, turn, size, area):
			return true
		path.pop_back()
		free[next] = true
	return false


## How far `cell` is from the arena edge toward `area`, as a share of the gap on that side (0 on the
## outer ring, near 1 next to the area): every side reaches the area at the same time.
static func _layer(cell: Vector2i, size: Vector2i, area: Rect2i) -> float:
	var layer := INF
	if cell.x < area.position.x:
		layer = minf(layer, (cell.x - 1.0) / (area.position.x - 1.0))
	if cell.y < area.position.y:
		layer = minf(layer, (cell.y - 1.0) / (area.position.y - 1.0))
	if cell.x >= area.end.x:
		layer = minf(layer, (size.x - 2.0 - cell.x) / (size.x - 1.0 - area.end.x))
	if cell.y >= area.end.y:
		layer = minf(layer, (size.y - 2.0 - cell.y) / (size.y - 1.0 - area.end.y))
	return layer


## The cells left are all reachable from `at` and at most one of them is a dead end (an end cell).
static func _can_finish(free: Dictionary[Vector2i, bool], at: Vector2i, ends: Dictionary[Vector2i, Vector2i]) -> bool:
	if free.is_empty():
		return ends.has(at)
	var dead_ends := 0
	var reached: Dictionary[Vector2i, bool] = {}
	var queue: Array[Vector2i] = []
	for cell: Vector2i in free:
		var links := 0
		for direction: Vector2i in Explosion.DIRECTIONS:
			if free.has(cell + direction):
				links += 1
			elif cell + direction == at:
				links += 1
				reached[cell] = true
				queue.append(cell)
		if links == 0 or (links == 1 and not ends.has(cell)):
			return false
		if links == 1:
			dead_ends += 1
	if dead_ends > 1 or queue.is_empty():
		return false
	while not queue.is_empty():
		var cell: Vector2i = queue.pop_back()
		for direction: Vector2i in Explosion.DIRECTIONS:
			if free.has(cell + direction) and not reached.has(cell + direction):
				reached[cell + direction] = true
				queue.append(cell + direction)
	return reached.size() == free.size()


## The edge cells of `area`, clockwise from its top-left corner.
static func _ring(area: Rect2i) -> Array[Vector2i]:
	var right := area.end.x - 1
	var bottom := area.end.y - 1
	var cells: Array[Vector2i] = []
	for x: int in range(area.position.x, right):
		cells.append(Vector2i(x, area.position.y))
	for y: int in range(area.position.y, bottom):
		cells.append(Vector2i(right, y))
	for x: int in range(right, area.position.x, -1):
		cells.append(Vector2i(x, bottom))
	for y: int in range(bottom, area.position.y, -1):
		cells.append(Vector2i(area.position.x, y))
	return cells


static func _flip(cell: Vector2i, flip_x: bool, flip_y: bool) -> Vector2i:
	return Vector2i(ArenaGrid.WIDTH - 1 - cell.x if flip_x else cell.x, ArenaGrid.HEIGHT - 1 - cell.y if flip_y else cell.y)


static func _swap(cell: Vector2i, swap: bool) -> Vector2i:
	return Vector2i(cell.y, cell.x) if swap else cell


static func _open_cells(grid: ArenaGrid, area: Rect2i) -> int:
	var open := 0
	for y: int in range(area.position.y, area.end.y):
		for x: int in range(area.position.x, area.end.x):
			var kind := grid.get_cell(Vector2i(x, y))
			if (kind == ArenaGrid.Cell.FLOOR or kind == ArenaGrid.Cell.BRICK) and not grid.is_water(Vector2i(x, y)):
				open += 1
	return open


## When block `index` lands: CLOSE_INTERVAL apart, then CLOSE_SLOW_INTERVAL apart, with a
## FINAL_AREA_TIME pause before the final area.
static func land_time(index: int, start: float) -> float:
	var fast := mini(index, Tuning.CLOSE_SLOW_AFTER)
	var slow := maxi(index - Tuning.CLOSE_SLOW_AFTER, 0)
	var pause := Tuning.FINAL_AREA_TIME if index >= final_area_index() else 0.0
	return start + Tuning.CLOSE_WARNING + fast * Tuning.CLOSE_INTERVAL + slow * Tuning.CLOSE_SLOW_INTERVAL + pause


## Showdown game speed (1 = normal) after `elapsed` real seconds.
static func showdown_speed(elapsed: float) -> float:
	return lerpf(1.0, Tuning.SHOWDOWN_SPEED, clampf(elapsed / Tuning.SHOWDOWN_RAMP, 0.0, 1.0))


## Game seconds played after `elapsed` real seconds of showdown (the area under showdown_speed).
static func showdown_time(elapsed: float) -> float:
	var ramp := clampf(elapsed, 0.0, Tuning.SHOWDOWN_RAMP)
	var during := ramp + (Tuning.SHOWDOWN_SPEED - 1.0) * ramp * ramp / (2.0 * Tuning.SHOWDOWN_RAMP)
	return during + Tuning.SHOWDOWN_SPEED * maxf(elapsed - Tuning.SHOWDOWN_RAMP, 0.0)


static func landed_by(time: float, start: float, total: int) -> int:
	var since := time - land_time(0, start)
	if since < 0.0:
		return 0
	var fast_span := Tuning.CLOSE_SLOW_AFTER * Tuning.CLOSE_INTERVAL
	var count := floori(since / Tuning.CLOSE_INTERVAL + 0.000001) + 1
	if since >= fast_span:
		count = Tuning.CLOSE_SLOW_AFTER + floori((since - fast_span) / Tuning.CLOSE_SLOW_INTERVAL + 0.000001) + 1
	# The pause before the final area: nothing more lands until it is over.
	var final := final_area_index()
	if count > final:
		var waited := time - land_time(final, start)
		count = final if waited < 0.0 else final + floori(waited / Tuning.CLOSE_SLOW_INTERVAL + 0.000001) + 1
	return mini(count, total)


static func hit(position: Vector2, cell: Vector2i) -> Hit:
	if ArenaGrid.world_to_cell(position) == cell:
		return Hit.KILL
	if Movement.overlapping_cells(position).has(cell):
		return Hit.PUSH
	return Hit.NONE


static func push_out(position: Vector2, block: Vector2i, is_solid: Callable) -> Vector2:
	if not Movement.overlapping_cells(position).has(block):
		return position
	var own := ArenaGrid.world_to_cell(position)
	if own != block:
		return _nearest(position, _edge_spots(position, own, block - own))
	var spots: Array[Vector2] = []
	for direction: Vector2i in Explosion.DIRECTIONS:
		var side := block + direction
		var blocked: bool = is_solid.call(side)
		if not blocked:
			spots.append(_inside(position, side))
	return _nearest(position, spots)


static func _edge_spots(position: Vector2, own: Vector2i, offset: Vector2i) -> Array[Vector2]:
	var low := Vector2(own) * ArenaGrid.CELL_SIZE + Vector2.ONE * Movement.RADIUS
	var high := Vector2(own + Vector2i.ONE) * ArenaGrid.CELL_SIZE - Vector2.ONE * Movement.RADIUS
	var spots: Array[Vector2] = []
	for axis: int in 2:
		if offset[axis] == 0:
			continue
		var spot := position
		spot[axis] = minf(spot[axis], high[axis]) if offset[axis] > 0 else maxf(spot[axis], low[axis])
		spots.append(spot)
	return spots


static func _inside(position: Vector2, cell: Vector2i) -> Vector2:
	var low := Vector2(cell) * ArenaGrid.CELL_SIZE + Vector2.ONE * Movement.RADIUS
	var high := Vector2(cell + Vector2i.ONE) * ArenaGrid.CELL_SIZE - Vector2.ONE * Movement.RADIUS
	return position.clamp(low, high)


static func _nearest(position: Vector2, spots: Array[Vector2]) -> Vector2:
	var best := position
	var best_distance := INF
	for spot: Vector2 in spots:
		var distance := spot.distance_squared_to(position)
		if distance < best_distance:
			best = spot
			best_distance = distance
	return best
