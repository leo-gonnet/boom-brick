class_name Bot
extends RefCounted
## Dev-only autopilot for the local player (flag --bot). Plays randomly but
## plausibly: wanders along free lanes, drops a bomb next to a brick or an enemy in
## line, then flees to a cell outside every blast. Not smart; it only keeps rounds
## going and ending in tests.
##
## Each frame the match calls [method update], then reads [member direction],
## [member step_limit] and [member wants_bomb].

## Chance to bomb when a target is in reach and an escape exists.
const BOMB_CHANCE := 0.85
## Chance to ignore bombs when choosing where to wander (mistakes keep rounds short).
## It grows with the round's age, so long rounds end.
const CARELESS_CHANCE := 0.05
const CARELESS_GROWTH := 0.01
const CARELESS_MAX := 0.5
## Chance to walk to the nearest bombing spot rather than wander randomly.
const SEEK_CHANCE := 0.75
const STUCK_TIME := 0.6
const IDLE_THINK_TIME := 0.3
const PENDING_BOMB_TIME := 0.6
const ARRIVE_DISTANCE := 0.5
const NO_CELL := Vector2i(-1, -1)
## Delay before the bot reacts to another player's new bomb (seconds).
const REACTION_MIN := 0.2
const REACTION_MAX := 0.9

## Direction to move this frame (ZERO = stay).
var direction := Vector2i.ZERO
## Maximum distance to move this frame (stops exactly on cell centres).
var step_limit := 0.0
## True on the frame the bot wants to drop a bomb.
var wants_bomb := false

var _rng := RandomNumberGenerator.new()
var _path: Array[Vector2i] = []
var _last_bomb_count := -1
var _stuck_time := 0.0
var _last_position := Vector2.ZERO
var _pending_bomb := NO_CELL
var _pending_time := 0.0
var _think_cooldown := 0.0
var _age := 0.0
## Bomb cell -> seconds since noticed (negative while not noticed yet).
var _seen_bombs: Dictionary[Vector2i, float] = {}
var _last_own_bomb := NO_CELL


func _init() -> void:
	_rng.randomize()


## Decides this frame's move.
## [param bombs]: bomb cell -> range. [param flames]: active flame cells (keys).
## [param enemies]: cells of the other alive players.
func update(delta: float, position: Vector2, grid: ArenaGrid, bombs: Dictionary[Vector2i, int],
		flames: Dictionary, enemies: Array[Vector2i], bombs_left: int, flame_range: int) -> void:
	_age += delta
	wants_bomb = false
	direction = Vector2i.ZERO
	step_limit = 0.0
	var cell := ArenaGrid.world_to_cell(position)

	_pending_time -= delta
	if _pending_bomb != NO_CELL and (bombs.has(_pending_bomb) or _pending_time <= 0.0):
		_pending_bomb = NO_CELL
	# Other players' new bombs are only noticed after a short reaction time.
	var all_bombs: Dictionary[Vector2i, int] = {}
	for bomb_cell: Vector2i in bombs:
		if not _seen_bombs.has(bomb_cell):
			var reaction := 0.0 if bomb_cell == _last_own_bomb else _rng.randf_range(REACTION_MIN, REACTION_MAX)
			_seen_bombs[bomb_cell] = -reaction
		_seen_bombs[bomb_cell] += delta
		if _seen_bombs[bomb_cell] >= 0.0:
			all_bombs[bomb_cell] = bombs[bomb_cell]
	for bomb_cell: Vector2i in _seen_bombs.keys():
		if not bombs.has(bomb_cell):
			_seen_bombs.erase(bomb_cell)
	if _pending_bomb != NO_CELL:
		all_bombs[_pending_bomb] = flame_range
	var danger := _danger_cells(grid, all_bombs, flames)

	if position.distance_to(_last_position) < 0.01 and not _path.is_empty():
		_stuck_time += delta
	else:
		_stuck_time = 0.0
	_last_position = position

	var replan := _path.is_empty() or all_bombs.size() != _last_bomb_count or _stuck_time > STUCK_TIME
	if not _path.is_empty():
		var next := _path[0]
		if flames.has(next) or (next != cell and _is_blocked(grid, all_bombs, next)):
			replan = true
		elif danger.has(cell) and danger.has(_path.back()):
			replan = true
	_last_bomb_count = all_bombs.size()
	_think_cooldown -= delta
	if replan and _think_cooldown <= 0.0:
		_think_cooldown = 0.1
		_stuck_time = 0.0
		_plan(cell, grid, all_bombs, flames, danger, enemies, bombs_left, flame_range)

	# Follow the path, one cell centre at a time.
	while not _path.is_empty():
		var target := ArenaGrid.cell_to_world(_path[0])
		var offset := target - position
		if offset.length() < ARRIVE_DISTANCE:
			_path.pop_front()
			continue
		# Never step into a burning cell; wait for it to clear.
		if flames.has(_path[0]):
			return
		if absf(offset.x) >= absf(offset.y):
			direction = Vector2i(int(signf(offset.x)), 0)
			step_limit = absf(offset.x)
		else:
			direction = Vector2i(0, int(signf(offset.y)))
			step_limit = absf(offset.y)
		return


func _plan(cell: Vector2i, grid: ArenaGrid, bombs: Dictionary[Vector2i, int], flames: Dictionary,
		danger: Dictionary[Vector2i, bool], enemies: Array[Vector2i], bombs_left: int,
		flame_range: int) -> void:
	_path.clear()
	if danger.has(cell):
		_path = _find_path(cell, grid, bombs, flames, func(c: Vector2i) -> bool: return not danger.has(c))
		return

	if bombs_left > 0 and not bombs.has(cell) and _has_target(cell, grid, enemies, flame_range) \
			and _rng.randf() < BOMB_CHANCE:
		var with_mine: Dictionary[Vector2i, int] = bombs.duplicate()
		with_mine[cell] = flame_range
		var new_danger := _danger_cells(grid, with_mine, flames)
		var escape := _find_path(cell, grid, with_mine, flames,
				func(c: Vector2i) -> bool: return not new_danger.has(c))
		if not escape.is_empty():
			wants_bomb = true
			_pending_bomb = cell
			_last_own_bomb = cell
			_pending_time = PENDING_BOMB_TIME
			_path = escape
			return

	# Head for the nearest spot where a bomb would hit something, else wander.
	# Now and then, plan as if other bombs were harmless (a mistake).
	_path = _wander(cell, grid, bombs, flames, danger, enemies, flame_range)
	var careless_chance := minf(CARELESS_CHANCE + CARELESS_GROWTH * _age, CARELESS_MAX)
	if _path.size() > 1 and _rng.randf() < careless_chance:
		var careless := _wander(cell, grid, bombs, flames, {}, enemies, flame_range)
		if careless.size() > 1:
			_path = careless
	if _path.size() <= 1:
		# Nowhere safe to go: wait a little before thinking again.
		_think_cooldown = IDLE_THINK_TIME


func _wander(cell: Vector2i, grid: ArenaGrid, bombs: Dictionary[Vector2i, int], flames: Dictionary,
		avoid: Dictionary, enemies: Array[Vector2i], flame_range: int) -> Array[Vector2i]:
	if _rng.randf() < SEEK_CHANCE:
		var seek := _find_path(cell, grid, bombs, flames,
				func(c: Vector2i) -> bool: return _has_target(c, grid, enemies, flame_range), avoid)
		if seek.size() > 1:
			return seek
	var path: Array[Vector2i] = [cell]
	var current := cell
	var previous := cell
	for step: int in _rng.randi_range(1, 4):
		var options: Array[Vector2i] = []
		for dir: Vector2i in Explosion.DIRECTIONS:
			var next := current + dir
			if not _is_blocked(grid, bombs, next) and not flames.has(next) and not avoid.has(next):
				options.append(next)
		if options.size() > 1:
			options.erase(previous)
		if options.is_empty():
			break
		previous = current
		current = options[_rng.randi_range(0, options.size() - 1)]
		path.append(current)
	return path


## True if a brick is next to [param cell] or an enemy is in line within range.
func _has_target(cell: Vector2i, grid: ArenaGrid, enemies: Array[Vector2i], flame_range: int) -> bool:
	for dir: Vector2i in Explosion.DIRECTIONS:
		if grid.get_cell(cell + dir) == ArenaGrid.Cell.BRICK:
			return true
		for step: int in range(1, flame_range + 1):
			var target := cell + dir * step
			if grid.is_solid(target):
				break
			if enemies.has(target):
				return true
	return false


## Breadth-first search from [param start] to the nearest cell accepted by
## [param is_goal]. Returns the path including [param start], or [] if none.
func _find_path(start: Vector2i, grid: ArenaGrid, bombs: Dictionary[Vector2i, int], flames: Dictionary,
		is_goal: Callable, avoid: Dictionary = {}) -> Array[Vector2i]:
	var came_from: Dictionary[Vector2i, Vector2i] = {start: start}
	var queue: Array[Vector2i] = [start]
	var head := 0
	while head < queue.size():
		var current := queue[head]
		head += 1
		if current != start and is_goal.call(current):
			var path: Array[Vector2i] = [current]
			while path[0] != start:
				path.push_front(came_from[path[0]])
			return path
		var dirs := Explosion.DIRECTIONS.duplicate()
		dirs.shuffle()
		for dir: Vector2i in dirs:
			var next := current + dir
			if came_from.has(next) or _is_blocked(grid, bombs, next) or flames.has(next) or avoid.has(next):
				continue
			came_from[next] = current
			queue.append(next)
	return []


static func _is_blocked(grid: ArenaGrid, bombs: Dictionary[Vector2i, int], cell: Vector2i) -> bool:
	return grid.is_solid(cell) or bombs.has(cell)


## Cells that every current bomb would cover (as one chain) plus burning cells.
static func _danger_cells(grid: ArenaGrid, bombs: Dictionary[Vector2i, int], flames: Dictionary) -> Dictionary[Vector2i, bool]:
	var result: Dictionary[Vector2i, bool] = {}
	for cell: Vector2i in flames:
		result[cell] = true
	if bombs.is_empty():
		return result
	var triggered: Array[Vector2i] = []
	triggered.assign(bombs.keys())
	var blast := Explosion.compute(grid, bombs, triggered)
	for cell: Vector2i in blast.flames:
		result[cell] = true
	return result
