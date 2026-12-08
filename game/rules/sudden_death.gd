class_name SuddenDeath
extends RefCounted

enum Hit { NONE, PUSH, KILL }


static func spiral(width: int = ArenaGrid.WIDTH, height: int = ArenaGrid.HEIGHT) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var left := 1
	var top := 1
	var right := width - 2
	var bottom := height - 2
	while left <= right and top <= bottom:
		for x: int in range(left, right + 1):
			result.append(Vector2i(x, top))
		for y: int in range(top + 1, bottom + 1):
			result.append(Vector2i(right, y))
		if top < bottom:
			for x: int in range(right - 1, left - 1, -1):
				result.append(Vector2i(x, bottom))
		if left < right:
			for y: int in range(bottom - 1, top, -1):
				result.append(Vector2i(left, y))
		left += 1
		top += 1
		right -= 1
		bottom -= 1
	return result


static func land_time(index: int, start: float) -> float:
	return start + Tuning.CLOSE_WARNING + index * Tuning.CLOSE_INTERVAL


## Showdown game speed (1 = normal) after `elapsed` real seconds.
static func showdown_speed(elapsed: float) -> float:
	return lerpf(1.0, Tuning.SHOWDOWN_SPEED, clampf(elapsed / Tuning.SHOWDOWN_RAMP, 0.0, 1.0))


## Game seconds played after `elapsed` real seconds of showdown (the area under showdown_speed).
static func showdown_time(elapsed: float) -> float:
	var ramp := clampf(elapsed, 0.0, Tuning.SHOWDOWN_RAMP)
	var during := ramp + (Tuning.SHOWDOWN_SPEED - 1.0) * ramp * ramp / (2.0 * Tuning.SHOWDOWN_RAMP)
	return during + Tuning.SHOWDOWN_SPEED * maxf(elapsed - Tuning.SHOWDOWN_RAMP, 0.0)


static func landed_by(time: float, start: float, total: int) -> int:
	if time < land_time(0, start):
		return 0
	return mini(floori((time - land_time(0, start)) / Tuning.CLOSE_INTERVAL + 0.000001) + 1, total)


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
