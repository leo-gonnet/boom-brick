class_name BotDanger
extends RefCounted
## Where and when it will burn: bombs (with chains, drift, mines) and flames become, per cell,
## a list of (start, end) windows in seconds from now. A bomb with `chains` false is not seen
## going off early in another bomb's blast.

const CLOSING_HORIZON := 2.0


class Route:
	extends RefCounted
	var cells: Array[Vector2i] = []
	var arrivals := PackedFloat32Array()


static func pineapple_info(cell: Vector2i, pineapple_range: int, time_left: float) -> BotBrain.BombInfo:
	var info := BotBrain.BombInfo.new()
	info.cell = cell
	info.flame_range = pineapple_range
	info.time_left = maxf(time_left, 0.0)
	info.drift_left = info.time_left
	return info


static func danger_map(grid: ArenaGrid, bombs: Dictionary[Vector2i, BotBrain.BombInfo],
		flames: Dictionary[Vector2i, float],
		mines: Dictionary[Vector2i, int] = {},
		closing: Dictionary[Vector2i, float] = {}) -> Dictionary[Vector2i, PackedVector2Array]:
	var danger: Dictionary[Vector2i, PackedVector2Array] = {}
	for cell: Vector2i in flames:
		_add_window(danger, cell, 0.0, flames[cell])
	for cell: Vector2i in closing:
		if closing[cell] <= CLOSING_HORIZON:
			_add_window(danger, cell, maxf(closing[cell], 0.0), INF)
	if bombs.is_empty():
		return danger
	# The arena is copied only when a blast breaks a brick.
	var field := grid
	var routes: Dictionary[Vector2i, Route] = {}
	var blow_at: Dictionary[Vector2i, float] = {}
	var live_mines := mines.duplicate() if not mines.is_empty() else mines
	var current: Array[Vector2i] = [Vector2i.ZERO]
	var is_taken := func(cell: Vector2i) -> bool: return cell != current[0] and bombs.has(cell)
	for key: Vector2i in bombs:
		var bomb := bombs[key]
		var arrival := maxf(bomb.drift_left, 0.0)
		var at := key
		# Only a bomb on water travels.
		if grid.flow(key) != Vector2i.ZERO:
			var route := Route.new()
			route.cells.append(key)
			route.arrivals.append(arrival)
			current[0] = key
			while arrival < bomb.time_left and route.cells.size() < 64:
				var next := Conveyor.next_cell(grid, route.cells.back(), is_taken)
				if next == route.cells.back():
					break
				route.cells.append(next)
				arrival += 1.0 / Conveyor.SPEED
				route.arrivals.append(arrival)
			routes[key] = route
			at = route.cells.back()
		blow_at[key] = maxf(arrival, maxf(bomb.time_left, 0.0))
		# A block landing on a bomb sets it off.
		if not closing.is_empty():
			blow_at[key] = minf(blow_at[key], maxf(closing.get(at, INF), 0.0))
	while not blow_at.is_empty():
		var first := Vector2i.ZERO
		var found := false
		for key: Vector2i in blow_at:
			if not found or blow_at[key] < blow_at[first]:
				first = key
				found = true
		var start := blow_at[first]
		var ranges: Dictionary[Vector2i, int] = {}
		var keys: Dictionary[Vector2i, Vector2i] = {}
		for key: Vector2i in blow_at:
			if key != first and not bombs[key].chains:
				continue  # Not seen as set off early: it blows at its own time.
			var at := _route_cell(routes, key, start)
			if key == first or not ranges.has(at):
				ranges[at] = bombs[key].flame_range
				keys[at] = key
		for cell: Vector2i in live_mines:
			if not ranges.has(cell):
				ranges[cell] = live_mines[cell]
		var origin := _route_cell(routes, first, start)
		var blast := Explosion.compute(field, ranges, [origin], [], false)
		blow_at.erase(first)
		for cell: Vector2i in blast.exploded_bombs:
			if keys.has(cell):
				blow_at.erase(keys[cell])
			live_mines.erase(cell)
		for cell: Vector2i in blast.links:
			_add_window(danger, cell, start, start + Tuning.FLAME_LIFETIME)
		if not blast.destroyed_bricks.is_empty():
			if field == grid:
				field = grid.duplicate()
			for cell: Vector2i in blast.destroyed_bricks:
				field.set_cell(cell, ArenaGrid.Cell.FLOOR)
	return danger


static func _route_cell(routes: Dictionary[Vector2i, Route], key: Vector2i, time: float) -> Vector2i:
	var route: Route = routes.get(key)
	if route == null:
		return key
	for index: int in route.arrivals.size():
		if route.arrivals[index] >= time:
			return route.cells[index]
	return route.cells.back()


# A cell can burn more than once: windows (start, end) are kept apart unless they overlap.
static func _add_window(danger: Dictionary[Vector2i, PackedVector2Array], cell: Vector2i,
		start: float, end: float) -> void:
	if not danger.has(cell):
		danger[cell] = PackedVector2Array([Vector2(start, end)])
		return
	var merged := Vector2(start, end)
	var kept := PackedVector2Array()
	for window: Vector2 in danger[cell]:
		if merged.x <= window.y and merged.y >= window.x:
			merged = Vector2(minf(merged.x, window.x), maxf(merged.y, window.y))
		else:
			kept.append(window)
	kept.append(merged)
	danger[cell] = kept
