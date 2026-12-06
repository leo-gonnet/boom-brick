class_name Movement
extends RefCounted
## Grid movement for a player circle, with corner assist. Pure logic, no nodes.
##
## Positions are world units (pixels). The player is a circle of radius
## [constant RADIUS] that collides with solid cells (walls, bricks, bombs).
## [br][br]
## Corner assist: when a move is blocked and the player centre is within
## [constant ASSIST_RANGE] of the centre of its own lane (the row or column the
## centre is in), and the next cell along that lane is free, the remaining
## distance is spent sliding sideways toward the lane centre. Once aligned, the
## player continues forward. Beyond that range, or if the lane ahead is solid,
## the player just stops against the obstacle.
## [br][br]
## Own bomb rule: the caller keeps, per player, a list of "ignored" cells:[br]
## 1. When a bomb appears on a cell the player overlaps, add that cell to the list.[br]
## 2. Pass the list to [method move] every frame.[br]
## 3. After each move, replace it with [method still_overlapping].[br]
## While the player overlaps such a bomb cell, it does not block them, but no move may
## bring their centre closer to the bomb cell centre along the move axis: once off
## centre, they can only drift further away on that axis. Exception, so nobody is
## ever trapped: the move is allowed if going the other way cannot take them off the
## bomb (a wall is in the way, or it heads toward another overlapped bomb). So when a
## move is refused, the opposite one is always possible. The same holds for
## corner-assist slides. As a safety net, [method move] also treats any solid cell
## the circle already overlaps as ignored.

const RADIUS := 0.4 * ArenaGrid.CELL_SIZE
const ASSIST_RANGE := Tuning.CORNER_ASSIST * ArenaGrid.CELL_SIZE
## Longest straight step checked at once (prevents tunnelling at high speed).
const MAX_STEP := 8.0
## Overlap allowed before a contact counts as a collision (float safety).
const TOLERANCE := 0.01
const EPSILON := 0.0001
const _SEARCH_ITERATIONS := 16


## Moves the circle at [param position] by [param distance] in [param direction]
## (one of Vector2i.UP/DOWN/LEFT/RIGHT) and returns the new position.
## [param is_solid] is [code]func(cell: Vector2i) -> bool[/code];
## [param ignored] lists solid cells the player may overlap (see class doc).
static func move(
		position: Vector2,
		direction: Vector2i,
		distance: float,
		is_solid: Callable,
		ignored: Array[Vector2i] = []
) -> Vector2:
	if distance <= 0.0 or absi(direction.x) + absi(direction.y) != 1:
		return position

	var skip: Array[Vector2i] = []
	skip.assign(ignored)
	for cell: Vector2i in overlapping_cells(position):
		if not skip.has(cell) and _is_blocking(cell, is_solid, skip):
			skip.append(cell)
	var anchors: Array[Vector2i] = []
	for cell: Vector2i in skip:
		var solid: bool = is_solid.call(cell)
		if solid and _overlaps_cell(position, cell):
			anchors.append(cell)

	return _move(position, direction, distance, is_solid, skip, anchors)


static func _move(position: Vector2, direction: Vector2i, distance: float, is_solid: Callable,
		skip: Array[Vector2i], anchors: Array[Vector2i]) -> Vector2:
	if not _may_move(position, direction, is_solid, skip, anchors):
		return position
	var axis := 0 if direction.x != 0 else 1
	var side := 1 - axis
	var forward := Vector2(direction)
	var pos := position
	var remaining := distance
	var guard := ceili(distance / MAX_STEP) * 4 + 16

	while remaining > EPSILON and guard > 0:
		guard -= 1
		var step := minf(remaining, MAX_STEP)
		var next := _sweep(pos, pos + forward * step, is_solid, skip)
		var advanced := absf(next[axis] - pos[axis])
		pos = next
		remaining -= advanced
		if advanced >= step - EPSILON:
			continue

		# Blocked: try corner assist toward the centre of the current lane.
		var cell := ArenaGrid.world_to_cell(pos)
		var lane_centre := ArenaGrid.cell_to_world(cell)[side]
		var offset := lane_centre - pos[side]
		if absf(offset) < EPSILON or absf(offset) > ASSIST_RANGE:
			break
		if _is_blocking(cell + direction, is_solid, skip):
			break
		var slide_direction := Vector2i.ZERO
		slide_direction[side] = 1 if offset > 0.0 else -1
		if not _may_move(pos, slide_direction, is_solid, skip, anchors):
			break
		var target := pos
		if remaining >= absf(offset):
			target[side] = lane_centre
		else:
			target[side] = pos[side] + signf(offset) * remaining
		var slid := _sweep(pos, target, is_solid, skip)
		var moved := absf(slid[side] - pos[side])
		if moved < EPSILON:
			break
		pos = slid
		remaining -= moved
	return pos


## Own bomb rule: false if moving in [param direction] brings the centre closer to an
## anchor (overlapped bomb) cell centre while the opposite way is a real escape.
static func _may_move(position: Vector2, direction: Vector2i, is_solid: Callable, skip: Array[Vector2i],
		anchors: Array[Vector2i]) -> bool:
	if anchors.is_empty():
		return true
	for cell: Vector2i in anchors:
		if not _is_toward(position, direction, cell):
			continue
		var escape_blocked := false
		for other: Vector2i in anchors:
			escape_blocked = escape_blocked or _is_toward(position, -direction, other)
		if escape_blocked:
			continue
		var axis := 0 if direction.x != 0 else 1
		var needed := ArenaGrid.CELL_SIZE / 2.0 + RADIUS - absf(ArenaGrid.cell_to_world(cell)[axis] - position[axis])
		if _free_run(position, -direction, needed, is_solid, skip) >= needed - TOLERANCE:
			return false
	return true


static func _is_toward(position: Vector2, direction: Vector2i, cell: Vector2i) -> bool:
	var axis := 0 if direction.x != 0 else 1
	var offset := ArenaGrid.cell_to_world(cell)[axis] - position[axis]
	return absf(offset) > EPSILON and (offset > 0.0) == (direction[axis] > 0)


## How far the circle can go straight in [param direction], up to [param length].
static func _free_run(position: Vector2, direction: Vector2i, length: float, is_solid: Callable,
		skip: Array[Vector2i]) -> float:
	var pos := position
	var travelled := 0.0
	while travelled < length - EPSILON:
		var step := minf(length - travelled, MAX_STEP)
		var next := _sweep(pos, pos + Vector2(direction) * step, is_solid, skip)
		var advanced := pos.distance_to(next)
		travelled += advanced
		pos = next
		if advanced < step - EPSILON:
			break
	return travelled


## True if the circle at [param position] overlaps a solid, non-ignored cell.
static func collides(position: Vector2, is_solid: Callable, ignored: Array[Vector2i] = []) -> bool:
	for cell: Vector2i in overlapping_cells(position):
		if _is_blocking(cell, is_solid, ignored):
			return true
	return false


## All cells the circle at [param position] overlaps (beyond [constant TOLERANCE]).
static func overlapping_cells(position: Vector2) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var first := ArenaGrid.world_to_cell(position - Vector2(RADIUS, RADIUS))
	var last := ArenaGrid.world_to_cell(position + Vector2(RADIUS, RADIUS))
	for y: int in range(first.y, last.y + 1):
		for x: int in range(first.x, last.x + 1):
			var cell := Vector2i(x, y)
			if _overlaps_cell(position, cell):
				result.append(cell)
	return result


## The cells of [param ignored] the circle still overlaps. Use it to update the
## ignored list after each move (own bomb rule).
static func still_overlapping(position: Vector2, ignored: Array[Vector2i]) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for cell: Vector2i in ignored:
		if _overlaps_cell(position, cell):
			result.append(cell)
	return result


## Builds an [code]is_solid[/code] callable from a grid and a set of bomb cells
## (any Dictionary whose keys are bomb cells; it is read live, not copied).
static func solid_check(grid: ArenaGrid, bomb_cells: Dictionary) -> Callable:
	return func(cell: Vector2i) -> bool: return grid.is_solid(cell) or bomb_cells.has(cell)


static func _is_blocking(cell: Vector2i, is_solid: Callable, ignored: Array[Vector2i]) -> bool:
	if ignored.has(cell):
		return false
	var solid: bool = is_solid.call(cell)
	return solid


static func _overlaps_cell(position: Vector2, cell: Vector2i) -> bool:
	var top_left := Vector2(cell) * ArenaGrid.CELL_SIZE
	var bottom_right := top_left + Vector2(ArenaGrid.CELL_SIZE, ArenaGrid.CELL_SIZE)
	var closest := position.clamp(top_left, bottom_right)
	var reach := RADIUS - TOLERANCE
	return position.distance_squared_to(closest) < reach * reach


## Farthest free point on the segment [param from] -> [param to] (short segments only).
static func _sweep(from: Vector2, to: Vector2, is_solid: Callable, ignored: Array[Vector2i]) -> Vector2:
	if not collides(to, is_solid, ignored):
		return to
	var low := 0.0
	var high := 1.0
	for i: int in _SEARCH_ITERATIONS:
		var middle := (low + high) * 0.5
		if collides(from.lerp(to, middle), is_solid, ignored):
			high = middle
		else:
			low = middle
	return from.lerp(to, low)
