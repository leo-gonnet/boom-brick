extends RefCounted
## Measures that only the map report and the tests need, on top of MapQuality.

const START_STEPS := 2
const LATE_FLAME_RANGE := 4
const NO_ESCAPE := 99

const _WIDTH := ArenaGrid.WIDTH
const _SIZE := ArenaGrid.WIDTH * ArenaGrid.HEIGHT
const _STEPS: Array[int] = [-_WIDTH, _WIDTH, -1, 1]
const _FLOOR := ArenaGrid.Cell.FLOOR
const _BRICK := ArenaGrid.Cell.BRICK
const _ROCK := ArenaGrid.Cell.ROCK


## A range-1 bomb only burns the cells next to it, so any floor two steps away is safe.
static func can_escape_first_bomb(cells: PackedByteArray, bomb: int) -> bool:
	for step: int in _STEPS:
		var side := bomb + step
		if cells[side] != _FLOOR:
			continue
		for next_step: int in _STEPS:
			if side + next_step != bomb and cells[side + next_step] == _FLOOR:
				return true
	return false


## Cells where a player can drop a first bomb that kills them.
static func deadly_starts(cells: PackedByteArray) -> int:
	var walls := cells.duplicate()
	for cell: int in _SIZE:
		if walls[cell] == _BRICK:
			walls[cell] = _ROCK
	var distances := MapQuality.walk_distances(walls, MapQuality.spawn_indexes())
	var count := 0
	for cell: int in _SIZE:
		if distances[cell] >= 0 and distances[cell] <= START_STEPS and not can_escape_first_bomb(cells, cell):
			count += 1
	return count


## Cleared map: the share of cells with at most two open sides.
static func corridor_share(cells: PackedByteArray) -> float:
	var open := 0
	var corridors := 0
	for cell: int in _SIZE:
		if not MapQuality.is_passable(cells[cell]):
			continue
		var exits := 0
		for step: int in _STEPS:
			exits += int(MapQuality.is_passable(cells[cell + step]))
		open += 1
		corridors += int(exits <= 2)
	return float(corridors) / open


## Cleared map: cells of short dead ends.
static func nook_cells(cells: PackedByteArray) -> int:
	return passable_count(cells) - passable_count(MapQuality.without_nooks(cells))


static func passable_count(cells: PackedByteArray) -> int:
	return cells.count(_FLOOR) + cells.count(_BRICK)


## Cleared map: the longest way out of the blast of a late-game bomb, over every cell to drop it on.
static func worst_escape(cells: PackedByteArray) -> int:
	var worst := 0
	for bomb: int in _SIZE:
		if MapQuality.is_passable(cells[bomb]):
			worst = maxi(worst, _escape_steps(cells, bomb))
	return worst


static func _escape_steps(cells: PackedByteArray, bomb: int) -> int:
	var burnt: Dictionary[int, bool] = {bomb: true}
	for step: int in _STEPS:
		for distance: int in range(1, LATE_FLAME_RANGE + 1):
			var cell := bomb + step * distance
			if not MapQuality.is_passable(cells[cell]) and cells[cell] != ArenaGrid.Cell.SEA:
				break
			burnt[cell] = true
	var distances := MapQuality.walk_distances(cells, [bomb])
	var nearest := NO_ESCAPE
	for cell: int in _SIZE:
		if distances[cell] > 0 and not burnt.has(cell):
			nearest = mini(nearest, distances[cell])
	return nearest


## Open cells of the area that sudden death keeps for last. All the areas it can pick are equal.
static func final_open(grid: ArenaGrid) -> int:
	return SuddenDeath.open_cells(grid, SuddenDeath.pick_final_area(grid, RandomNumberGenerator.new()))


## The share of the inner cells, without the spawn-safe ones, that are not the same kind.
static func difference(a: PackedByteArray, b: PackedByteArray) -> float:
	var different := 0
	for cell: int in _SIZE:
		if a[cell] != b[cell]:
			different += 1
	var compared := (_WIDTH - 2) * (ArenaGrid.HEIGHT - 2) - ArenaGrid.spawn_safe_cells().size()
	return float(different) / compared
