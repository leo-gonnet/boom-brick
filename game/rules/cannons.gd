class_name Cannons
extends RefCounted
## Pirate map: two cannons in the side walls fire in turn along their row. A shot burns like a
## bomb's flame with the whole row as range: it passes behind rocks (they stay) and stops at the
## first brick (and breaks it) or chest.

## Wall cell of each cannon, in firing order: left (fires right), then right (fires left).
const CELLS: Array[Vector2i] = [Vector2i(0, 3), Vector2i(ArenaGrid.WIDTH - 1, 7)]
const RANGE := ArenaGrid.WIDTH - 2
## Cells in front of each cannon that never get a rock or chest (see MapGen.pirate_open_cells).
const CLEAR_CELLS := 2


static func rows() -> Array[int]:
	var result: Array[int] = []
	for cell: Vector2i in CELLS:
		result.append(cell.y)
	return result


static func cell(shot: int) -> Vector2i:
	return CELLS[shot % CELLS.size()]


static func direction(shot: int) -> Vector2i:
	return Vector2i.RIGHT if cell(shot).x == 0 else Vector2i.LEFT


static func fire_time(shot: int) -> float:
	return Tuning.CANNON_FIRST + shot * Tuning.CANNON_INTERVAL


## Shots fired by round time `time`.
static func fired_by(time: float) -> int:
	if time < fire_time(0):
		return 0
	return floori((time - fire_time(0)) / Tuning.CANNON_INTERVAL + 0.000001) + 1


## Cells shot `shot` would burn on `grid` now (the cannon's own wall cell not included). Like a
## bomb's flame it stops at the first bomb in `bombs` (that cell burns): pass only cells every
## player can see, so never mines.
static func lane(grid: ArenaGrid, shot: int, bombs: Dictionary = {}) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var step := direction(shot)
	var at := cell(shot) + step
	for index: int in RANGE:
		var kind := grid.get_cell(at)
		if kind != ArenaGrid.Cell.ROCK and not ArenaGrid.lets_flame_through(kind):
			break
		result.append(at)
		if bombs.has(at):
			break
		at += step
	return result
