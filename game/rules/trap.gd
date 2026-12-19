class_name Trap
extends RefCounted
## Sealed in: no calm cell can be reached before the blasts. A player who dies to their own flame
## while sealed in by an enemy is that enemy's kill.


## Bombs and flying pineapples by cell, as the danger map takes them: on one cell, the first to go off.
static func threats(bombs: Array[BotBrain.BombInfo],
		pineapples: Array[BotBrain.BombInfo]) -> Dictionary[Vector2i, BotBrain.BombInfo]:
	var result: Dictionary[Vector2i, BotBrain.BombInfo] = {}
	for list: Array[BotBrain.BombInfo] in [bombs, pineapples]:
		for info: BotBrain.BombInfo in list:
			var old: BotBrain.BombInfo = result.get(info.cell)
			if old == null or info.time_left < old.time_left:
				result[info.cell] = info
	return result


## Walking one cell every `step_time` seconds from `position`, without stopping, after first going back
## to its cell's centre: a player is on a cell from half a step before reaching its centre to half a step
## after.
static func can_escape(grid: ArenaGrid, danger: Dictionary[Vector2i, PackedVector2Array], position: Vector2,
		step_time: float, blocked: Dictionary[Vector2i, bool]) -> bool:
	var start := ArenaGrid.world_to_cell(position)
	var start_delay := position.distance_to(ArenaGrid.cell_to_world(start)) / ArenaGrid.CELL_SIZE * step_time
	if _burns_during(danger, start, 0.0, start_delay + step_time * 0.5):
		return false
	var arrival: Dictionary[Vector2i, float] = {start: start_delay}
	var queue: Array[Vector2i] = [start]
	var index := 0
	while index < queue.size():
		var cell := queue[index]
		index += 1
		var time := arrival[cell]
		if _calm_from(danger, cell, time - step_time * 0.5):
			return true
		for direction: Vector2i in Explosion.DIRECTIONS:
			var next := cell + direction
			if arrival.has(next) or grid.is_solid(next) or blocked.has(next):
				continue
			var reach := time + step_time
			if _burns_during(danger, next, reach - step_time * 0.5, reach + step_time * 0.5):
				continue
			arrival[next] = reach
			queue.append(next)
	return false


static func _calm_from(danger: Dictionary[Vector2i, PackedVector2Array], cell: Vector2i, from: float) -> bool:
	return not _burns_during(danger, cell, from, INF)


static func _burns_during(danger: Dictionary[Vector2i, PackedVector2Array], cell: Vector2i,
		from: float, to: float) -> bool:
	if not danger.has(cell):
		return false
	for window: Vector2 in danger[cell]:
		if window.x < to and window.y > from:
			return true
	return false
