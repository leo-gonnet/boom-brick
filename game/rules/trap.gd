class_name Trap
extends RefCounted
## Sealed in: no calm cell can be reached before the blasts. A player who dies to their own flame
## while sealed in by an enemy is that enemy's kill.

const STAY_OR_STEP: Array[Vector2i] = [Vector2i.ZERO, Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]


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


## Walking one cell every `step_time` seconds from `position` (every `slow_step_time` for the first `slow_for`
## seconds: confused), after first going back to its cell's centre, and waiting a step on a cell when that is
## safer: a player is on a cell from half a step before reaching its centre to half a step after.
## `tunnels`: open vents that nothing corks -> (opens in, closes in); stepping into one leads out of its partner.
static func can_escape(grid: ArenaGrid, danger: Dictionary[Vector2i, PackedVector2Array], position: Vector2,
		step_time: float, blocked: Dictionary[Vector2i, bool], slow_for := 0.0, slow_step_time := 0.0,
		tunnels: Dictionary[Vector2i, Vector2] = {}) -> bool:
	var slow_steps := slow_for / slow_step_time if slow_for > 0.0 else 0.0
	var start := ArenaGrid.world_to_cell(position)
	var steps := position.distance_to(ArenaGrid.cell_to_world(start)) / ArenaGrid.CELL_SIZE
	if _burns_during(danger, start, 0.0, _time(steps + 0.5, step_time, slow_steps, slow_step_time)):
		return false
	var cells: Dictionary[Vector2i, bool] = {start: true}
	var ride_steps := ceili(Tuning.BUBBLE_TIME / step_time)
	var riding: Dictionary[int, Array] = {}
	var turn := 0
	while not cells.is_empty() or not riding.is_empty():
		for exit: Vector2i in riding.get(turn, []):
			if not _burns_during(danger, exit, _time(steps, step_time, slow_steps, slow_step_time),
					_time(steps + 0.5, step_time, slow_steps, slow_step_time)):
				cells[exit] = true
		riding.erase(turn)
		var calm_from := _time(steps - 0.5, step_time, slow_steps, slow_step_time)
		for cell: Vector2i in cells:
			if _calm_from(danger, cell, calm_from):
				return true
		var enter := _time(steps + 0.5, step_time, slow_steps, slow_step_time)
		var leave := _time(steps + 1.5, step_time, slow_steps, slow_step_time)
		var next_cells: Dictionary[Vector2i, bool] = {}
		for cell: Vector2i in cells:
			for direction: Vector2i in STAY_OR_STEP:
				var next := cell + direction
				if grid.is_solid(next) or blocked.has(next):
					continue
				if direction != Vector2i.ZERO and tunnels.has(next) and tunnels[next].x <= enter \
						and tunnels[next].y > leave and not _burns_during(danger, Tunnels.exit_of(next), enter, leave):
					var out := _time(steps + 1.0 + ride_steps, step_time, slow_steps, slow_step_time)
					if not _burns_during(danger, next, enter, out):
						var landings: Array = riding.get_or_add(turn + 1 + ride_steps, [])
						landings.append(Tunnels.exit_of(next))
					continue
				if not next_cells.has(next) and not _burns_during(danger, next, enter, leave):
					next_cells[next] = true
		cells = next_cells
		steps += 1.0
		turn += 1
	return false


## The vents of `tunnels` with no bomb on either end.
static func uncorked(tunnels: Dictionary[Vector2i, Vector2],
		bombs: Array[BotBrain.BombInfo]) -> Dictionary[Vector2i, Vector2]:
	var result := tunnels.duplicate()
	for bomb: BotBrain.BombInfo in bombs:
		result.erase(bomb.cell)
		result.erase(Tunnels.exit_of(bomb.cell))
	return result


## A seat now played by `new_id`: the seals on it and the ones it made follow it.
static func rekey(sealed_by: Dictionary[int, int], sealed_until: Dictionary[int, float], old_id: int,
		new_id: int) -> void:
	for victim: int in sealed_by:
		if sealed_by[victim] == old_id:
			sealed_by[victim] = new_id
	if sealed_by.has(old_id):
		sealed_by[new_id] = sealed_by[old_id]
		sealed_until[new_id] = sealed_until[old_id]
		sealed_by.erase(old_id)
		sealed_until.erase(old_id)


static func _time(steps: float, step_time: float, slow_steps: float, slow_step_time: float) -> float:
	if steps <= slow_steps:
		return steps * slow_step_time
	return slow_steps * slow_step_time + (steps - slow_steps) * step_time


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
