class_name Movement
extends RefCounted

const RADIUS := Tuning.PLAYER_RADIUS * ArenaGrid.CELL_SIZE
const ASSIST_RANGE := Tuning.CORNER_ASSIST * ArenaGrid.CELL_SIZE
const MAX_STEP := 8.0
const TOLERANCE := 0.01
const EPSILON := 0.0001
const _SEARCH_ITERATIONS := 16


static func move(
		position: Vector2,
		direction: Vector2i,
		distance: float,
		is_solid: Callable,
		ignored: Array[Vector2i] = []
) -> Vector2:
	if distance <= 0.0 or absi(direction.x) + absi(direction.y) != 1:
		return position

	# Anything already overlapped (a bomb dropped on you) is passable until you leave it.
	# `ignored` is only copied when something has to be added.
	var skip := ignored
	var copied := false
	var first := ArenaGrid.world_to_cell(position - Vector2(RADIUS, RADIUS))
	var last := ArenaGrid.world_to_cell(position + Vector2(RADIUS, RADIUS))
	for y: int in range(first.y, last.y + 1):
		for x: int in range(first.x, last.x + 1):
			var cell := Vector2i(x, y)
			if _overlaps_cell(position, cell) and not skip.has(cell) and _is_blocking(cell, is_solid, skip):
				if not copied:
					skip = ignored.duplicate()
					copied = true
				skip.append(cell)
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

		var cell := ArenaGrid.world_to_cell(pos)
		var lane_centre := ArenaGrid.cell_to_world(cell)[side]
		var offset := lane_centre - pos[side]
		if absf(offset) < EPSILON or absf(offset) > ASSIST_RANGE:
			break
		if _is_blocking(cell + direction, is_solid, skip):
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


static func collides(position: Vector2, is_solid: Callable, ignored: Array[Vector2i] = []) -> bool:
	var first := ArenaGrid.world_to_cell(position - Vector2(RADIUS, RADIUS))
	var last := ArenaGrid.world_to_cell(position + Vector2(RADIUS, RADIUS))
	for y: int in range(first.y, last.y + 1):
		for x: int in range(first.x, last.x + 1):
			var cell := Vector2i(x, y)
			if _overlaps_cell(position, cell) and _is_blocking(cell, is_solid, ignored):
				return true
	return false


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


static func still_overlapping(position: Vector2, ignored: Array[Vector2i]) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for cell: Vector2i in ignored:
		if _overlaps_cell(position, cell):
			result.append(cell)
	return result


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
