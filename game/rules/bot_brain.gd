class_name BotBrain
extends RefCounted
## The mind of one computer player. Pure logic, no nodes: the caller fills a
## [BotBrain.Snapshot] every frame, calls [method update] and applies the returned
## [BotBrain.Intent] with the normal player rules (movement, bomb request).
## Use one instance per bot and per round (it keeps a plan between frames).
## [br][br]
## [b]Danger map[/b]: every perceived bomb is exploded in fuse order with
## [method Explosion.compute] (chain reactions explode together, broken bricks open
## the way for later bombs). Each flame cell gets a lethal time window
## [code][start, end][/code] in seconds from now; burning cells get [code][0, left][/code].
## [br][br]
## [b]Moving[/b]: the bot walks from cell centre to cell centre along a path found
## by breadth-first search. A path is checked against the danger map with the time the
## bot's centre spends in each cell (from its speed), plus the level's safety margin:[br]
## - escape paths (the bot stands in danger) may cross a blast zone before it blows;[br]
## - every other path only uses cells whose danger is over when the bot gets there;[br]
## - the last cell of a path must stay safe from the arrival on.[br]
## A bomb is dropped only if an escape path exists with that bomb added.
## [br][br]
## [b]Goals[/b], by priority: escape danger, pick up a near power-up, bomb an enemy in
## the blast line, sometimes (more often as the round goes on) hunt a near enemy, walk
## to a spot where a bomb breaks bricks (then bomb it), hunt any enemy, wander. The bot keeps its goal until it is reached or no longer
## valid (no jitter). It sees other players' new bombs after a reaction delay of
## [constant REACTION_MIN]..[constant REACTION_MAX] s, waits a little between goals,
## and scores goals with some randomness, so it is beatable.

## Seconds added around each danger window.
const SAFETY_MARGIN := 0.2
const REACTION_MIN := 0.15
const REACTION_MAX := 0.3
## Mistakes: now and then the bot notices another player's bomb late
## ([constant LATE_MIN]..[constant LATE_MAX] s). The chance grows with the round's age,
## so rounds between bots end.
const LATE_CHANCE := 0.08
const LATE_CHANCE_GROWTH := 0.006
const LATE_CHANCE_MAX := 0.45
const LATE_MIN := 1.5
const LATE_MAX := 3.0
## Pause between two goals (seconds).
const THINK_MIN := 0.1
const THINK_MAX := 0.3
## Power-ups further than this (in steps) are ignored.
const POWER_UP_REACH := 8
## Brick spots further than this (in steps) are ignored.
const BRICK_REACH := 20
## With the Glove: chance, per decision, to push a next-door bomb toward an enemy in line.
const PUSH_CHANCE := 0.7
## Enemies further than this (in cells) behind a bomb are not worth a push.
const PUSH_REACH := 8
## Chance, per decision, to bomb an enemy that is in the blast line but could escape
## (at least; the hunt chance below takes over when larger). When the bomb would trap
## the enemy (no escape for it), the bot always bombs.
const HUNT_BOMB_CHANCE := 0.4
## A hunt goal is re-chosen after this many seconds (the enemy moves).
const HUNT_GOAL_TIME := 1.5
## Enemies further than this (in steps) are only hunted when there is nothing else to do.
const HUNT_REACH := 8
## Chance to hunt a near enemy rather than break bricks: grows with the round's age,
## so rounds end.
const HUNT_CHANCE := 0.3
const HUNT_CHANCE_GROWTH := 0.01
const HUNT_CHANCE_MAX := 0.8
## A bomb the bot asked for counts as placed for this long, until the snapshot shows it.
const PENDING_BOMB_TIME := 0.5
## No progress for this long while moving: give up the goal.
const STUCK_TIME := 0.5
## Spots where a bomb had no escape are skipped for this long (seconds).
const BAD_SPOT_TIME := 3.0
## Distance (world units) at which a cell centre counts as reached.
const ARRIVE := 0.5
const NO_CELL := Vector2i(-9999, -9999)
const DIRECTIONS: Array[Vector2i] = [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]

enum Goal { NONE, ESCAPE, POWER_UP, BRICK, HUNT, WANDER }
## Difficulty. [constant NORMAL] uses the constants above as they are.
enum Level { EASY, NORMAL, HARD }


## All the numbers that make a level. Defaults are the Normal level.
class Profile:
	extends RefCounted
	var safety_margin := BotBrain.SAFETY_MARGIN
	var reaction_min := BotBrain.REACTION_MIN
	var reaction_max := BotBrain.REACTION_MAX
	var late_chance := BotBrain.LATE_CHANCE
	var late_growth := BotBrain.LATE_CHANCE_GROWTH
	var late_max_chance := BotBrain.LATE_CHANCE_MAX
	var late_min := BotBrain.LATE_MIN
	var late_max := BotBrain.LATE_MAX
	var think_min := BotBrain.THINK_MIN
	var think_max := BotBrain.THINK_MAX
	var power_up_reach := BotBrain.POWER_UP_REACH
	var push_chance := BotBrain.PUSH_CHANCE
	var hunt_bomb_chance := BotBrain.HUNT_BOMB_CHANCE
	var hunt_reach := BotBrain.HUNT_REACH
	var hunt_chance := BotBrain.HUNT_CHANCE
	var hunt_growth := BotBrain.HUNT_CHANCE_GROWTH
	var hunt_max := BotBrain.HUNT_CHANCE_MAX
	## Chance, per bomb, to accept an escape with no safety margin.
	var risky_bomb_chance := 0.0

	static func for_level(level: Level) -> Profile:
		var profile := Profile.new()
		match level:
			Level.EASY:
				profile.safety_margin = 0.1
				profile.reaction_min = 0.4
				profile.reaction_max = 0.8
				profile.late_chance = 0.2
				profile.late_max_chance = 0.5
				profile.think_min = 0.3
				profile.think_max = 0.8
				profile.power_up_reach = 4
				profile.push_chance = 0.2
				profile.hunt_bomb_chance = 0.1
				profile.hunt_reach = 5
				profile.hunt_chance = 0.05
				profile.hunt_growth = 0.004
				profile.hunt_max = 0.4
				profile.risky_bomb_chance = 0.15
			Level.HARD:
				profile.safety_margin = 0.25
				profile.reaction_min = 0.05
				profile.reaction_max = 0.12
				profile.late_chance = 0.01
				profile.late_growth = 0.002
				profile.late_max_chance = 0.2
				profile.late_min = 1.0
				profile.late_max = 2.0
				profile.think_min = 0.05
				profile.think_max = 0.15
				profile.power_up_reach = 12
				profile.push_chance = 1.0
				profile.hunt_bomb_chance = 0.75
				profile.hunt_reach = 12
				profile.hunt_chance = 0.5
				profile.hunt_growth = 0.015
				profile.hunt_max = 0.9
		return profile


## One bomb on the field.
class BombInfo:
	extends RefCounted
	## Stable id of the bomb (e.g. the node's instance id), so a sliding bomb stays known.
	var id := 0
	var cell := Vector2i.ZERO
	var flame_range := 1
	## Seconds before it explodes.
	var time_left := 0.0
	var owner_id := 0


## What the bot knows this frame. Positions are world units, speed is cells per second.
class Snapshot:
	extends RefCounted
	var grid: ArenaGrid
	var bombs: Array[BotBrain.BombInfo] = []
	## Burning cell -> seconds left.
	var flames: Dictionary[Vector2i, float] = {}
	## Power-up cell -> PowerUp.Kind (any kind is worth taking).
	var power_ups: Dictionary[Vector2i, int] = {}
	## The bot's own player id (its own bombs are seen at once).
	var me_id := 0
	var position := Vector2.ZERO
	var speed := Tuning.BASE_SPEED
	var bombs_left := 1
	var flame_range := Tuning.BASE_FLAME_RANGE
	## True with the Glove (the bot may push bombs).
	var can_push := false
	## Positions of the other living players.
	var enemies: Array[Vector2] = []

	func add_bomb(bomb_id: int, cell: Vector2i, bomb_range: int, time_left: float, owner: int) -> void:
		var bomb := BotBrain.BombInfo.new()
		bomb.id = bomb_id
		bomb.cell = cell
		bomb.flame_range = bomb_range
		bomb.time_left = time_left
		bomb.owner_id = owner
		bombs.append(bomb)


## What the bot does this frame.
class Intent:
	extends RefCounted
	## Direction to move (ZERO = stay). Move with [method Movement.move].
	var direction := Vector2i.ZERO
	## Longest move this frame, in world units, so the bot stops on cell centres.
	var max_distance := 0.0
	## True on the frame the bot wants to drop a bomb on its cell.
	var drop_bomb := false
	## Non-ZERO on the frame the bot wants to push the bomb next to it that way (Glove).
	var push_direction := Vector2i.ZERO


## Reaction delay range for other players' bombs (tests set both to 0).
var reaction_min := REACTION_MIN
var reaction_max := REACTION_MAX
var level := Level.NORMAL
## Whether the bot sometimes notices bombs late (tests turn it off).
var mistakes := true

var _profile: Profile
var _rng := RandomNumberGenerator.new()
var _goal := Goal.NONE
var _goal_cell := NO_CELL
var _goal_age := 0.0
## Seconds since this brain started (the round's age).
var _age := 0.0
## Cells still to reach, in order; [0] is the next cell centre to walk to.
var _path: Array[Vector2i] = []
var _think_left := 0.0
var _stuck_time := 0.0
var _last_position := Vector2(INF, INF)
## Bomb id -> seconds left before the bot notices it (<= 0: noticed).
var _noticed: Dictionary[int, float] = {}
var _pending_cell := NO_CELL
var _pending_time := 0.0
var _pending_range := 0
## Cell -> seconds left during which it is not chosen as a bomb spot.
var _bad_spots: Dictionary[Vector2i, float] = {}

# Per-update state.
var _snap: Snapshot
var _bombs: Dictionary[Vector2i, BombInfo] = {}
var _danger: Dictionary[Vector2i, Vector2] = {}
var _cell := Vector2i.ZERO
var _speed_px := 1.0
## Safety margin in use (smaller while the bot judges a risky bomb).
var _margin := SAFETY_MARGIN


func _init(bot_level := Level.NORMAL) -> void:
	level = bot_level
	_profile = Profile.for_level(bot_level)
	reaction_min = _profile.reaction_min
	reaction_max = _profile.reaction_max
	_rng.randomize()
	_think_left = _rng.randf_range(_profile.think_min, _profile.think_max)


## Fixes the random choices (tests).
func set_seed(value: int) -> void:
	_rng.seed = value


## Current goal, for debugging and tests.
func goal() -> Goal:
	return _goal


## Decides this frame's move and bomb. [param delta] is the frame time.
func update(snapshot: Snapshot, delta: float) -> Intent:
	_snap = snapshot
	_margin = _profile.safety_margin
	_cell = ArenaGrid.world_to_cell(snapshot.position)
	_speed_px = maxf(snapshot.speed, 0.1) * ArenaGrid.CELL_SIZE
	_goal_age += delta
	_age += delta
	_think_left -= delta
	_age_timers(delta)
	_perceive(delta)
	_danger = danger_map(snapshot.grid, _bombs, snapshot.flames)

	var intent := Intent.new()
	if _snap.position.distance_to(_last_position) < 0.01 and not _path.is_empty():
		_stuck_time += delta
	else:
		_stuck_time = 0.0
	_last_position = _snap.position
	if _stuck_time > STUCK_TIME:
		_drop_goal()

	if _in_danger(_cell):
		if _goal != Goal.ESCAPE or not _path_is_safe(_path, true):
			_plan_escape()
	elif not _path.is_empty() and not _path_is_safe(_path, _goal == Goal.ESCAPE):
		_drop_goal()
	elif _goal == Goal.POWER_UP and not _snap.power_ups.has(_goal_cell):
		_drop_goal()
	elif _goal == Goal.HUNT and _goal_age > HUNT_GOAL_TIME:
		_drop_goal()

	_follow_path(intent)
	if _path.is_empty() and intent.direction == Vector2i.ZERO:
		_on_goal_reached(intent)
	if _path.is_empty() and _goal == Goal.NONE and _think_left <= 0.0 and not intent.drop_bomb:
		_think(intent)
		_follow_path(intent)
	return intent


# --- Perception ------------------------------------------------------------------

func _age_timers(delta: float) -> void:
	for cell: Vector2i in _bad_spots.keys():
		_bad_spots[cell] -= delta
		if _bad_spots[cell] <= 0.0:
			_bad_spots.erase(cell)
	_pending_time -= delta
	if _pending_time <= 0.0:
		_pending_cell = NO_CELL


## Builds [member _bombs]: own bombs at once, others after the reaction delay, plus the
## bomb the bot just asked for.
func _perceive(delta: float) -> void:
	_bombs.clear()
	var alive_ids: Dictionary[int, bool] = {}
	for bomb: BombInfo in _snap.bombs:
		alive_ids[bomb.id] = true
		if not _noticed.has(bomb.id):
			var delay := 0.0
			if bomb.owner_id != _snap.me_id:
				delay = _rng.randf_range(reaction_min, reaction_max)
				var late_chance := minf(_profile.late_chance + _profile.late_growth * _age,
						_profile.late_max_chance)
				if mistakes and _rng.randf() < late_chance:
					delay = _rng.randf_range(_profile.late_min, _profile.late_max)
			_noticed[bomb.id] = delay
		else:
			_noticed[bomb.id] -= delta
		if _noticed[bomb.id] <= 0.0:
			_bombs[bomb.cell] = bomb
		if bomb.cell == _pending_cell:
			_pending_cell = NO_CELL
	for id: int in _noticed.keys():
		if not alive_ids.has(id):
			_noticed.erase(id)
	if _pending_cell != NO_CELL and not _bombs.has(_pending_cell):
		var pending := BombInfo.new()
		pending.cell = _pending_cell
		pending.flame_range = _pending_range
		pending.time_left = Tuning.BOMB_FUSE - (PENDING_BOMB_TIME - _pending_time)
		pending.owner_id = _snap.me_id
		_bombs[_pending_cell] = pending


## Lethal time windows: cell -> Vector2(start, end), seconds from now. Bombs explode
## in fuse order; a chain explodes at the time of its first bomb.
static func danger_map(grid: ArenaGrid, bombs: Dictionary[Vector2i, BombInfo],
		flames: Dictionary[Vector2i, float]) -> Dictionary[Vector2i, Vector2]:
	var danger: Dictionary[Vector2i, Vector2] = {}
	for cell: Vector2i in flames:
		_add_window(danger, cell, 0.0, flames[cell])
	if bombs.is_empty():
		return danger
	var field := ArenaGrid.from_array(grid.to_array())
	var ranges: Dictionary[Vector2i, int] = {}
	var times: Dictionary[Vector2i, float] = {}
	for cell: Vector2i in bombs:
		ranges[cell] = bombs[cell].flame_range
		times[cell] = maxf(bombs[cell].time_left, 0.0)
	while not times.is_empty():
		var first := NO_CELL
		for cell: Vector2i in times:
			if first == NO_CELL or times[cell] < times[first]:
				first = cell
		var start := times[first]
		var blast := Explosion.compute(field, ranges, [first])
		for cell: Vector2i in blast.exploded_bombs:
			times.erase(cell)
			ranges.erase(cell)
		for cell: Vector2i in blast.flames:
			_add_window(danger, cell, start, start + Tuning.FLAME_LIFETIME)
		for cell: Vector2i in blast.destroyed_bricks:
			field.set_cell(cell, ArenaGrid.Cell.FLOOR)
	return danger


static func _add_window(danger: Dictionary[Vector2i, Vector2], cell: Vector2i, start: float,
		end: float) -> void:
	if danger.has(cell):
		var old := danger[cell]
		danger[cell] = Vector2(minf(old.x, start), maxf(old.y, end))
	else:
		danger[cell] = Vector2(start, end)


func _in_danger(cell: Vector2i) -> bool:
	return _danger.has(cell)


# --- Path safety -----------------------------------------------------------------

## True if the bot may walk [param path] from its position now. [param escaping]
## allows crossing a blast zone before it blows (see class doc).
func _path_is_safe(path: Array[Vector2i], escaping: bool) -> bool:
	if path.is_empty():
		return not _in_danger(_cell)
	var lead := _lead_time(path[0])
	var half := 0.5 * ArenaGrid.CELL_SIZE / _speed_px
	if path[0] != _cell and not _cell_ok(_cell, 0.0, maxf(lead - half, 0.0), true):
		return false
	for index: int in path.size():
		var cell := path[index]
		if cell != _cell and _is_blocked(cell):
			return false
		var step := 2.0 * half
		var enter := maxf(lead + (index - 0.5) * step, 0.0)
		var leave := INF if index == path.size() - 1 else lead + (index + 0.5) * step
		if index == 0 and path[0] == _cell:
			enter = 0.0
		if not _cell_ok(cell, enter, leave, escaping):
			return false
	return true


## Seconds to reach the centre of [param cell] (the first path cell) from the position.
func _lead_time(cell: Vector2i) -> float:
	var offset := ArenaGrid.cell_to_world(cell) - _snap.position
	return (absf(offset.x) + absf(offset.y)) / _speed_px


## True if being in [param cell] from [param enter] to [param leave] (seconds) is safe.
func _cell_ok(cell: Vector2i, enter: float, leave: float, escaping: bool) -> bool:
	if not _danger.has(cell):
		return true
	var window := _danger[cell]
	if enter >= window.y + _margin:
		return true
	if not escaping or leave == INF:
		return false
	return leave <= window.x - _margin


func _is_blocked(cell: Vector2i) -> bool:
	return _snap.grid.is_solid(cell) or _bombs.has(cell)


## Breadth-first search from the bot's cell through free cells, keeping only cells
## that are safe to cross at the time the bot gets there. Returns cell -> parent
## (the start maps to itself). [param depth_out] receives cell -> steps.
func _search(escaping: bool, depth_out: Dictionary[Vector2i, int]) -> Dictionary[Vector2i, Vector2i]:
	var parents: Dictionary[Vector2i, Vector2i] = {_cell: _cell}
	depth_out.clear()
	depth_out[_cell] = 0
	var lead := _lead_time(_cell)
	var step := ArenaGrid.CELL_SIZE / _speed_px
	var queue: Array[Vector2i] = [_cell]
	var head := 0
	while head < queue.size():
		var current := queue[head]
		head += 1
		var depth := depth_out[current]
		# The bot passes through [current] on the way to its children.
		var leave := lead + (depth + 0.5) * step
		var enter := 0.0 if depth == 0 else lead + (depth - 0.5) * step
		if not _cell_ok(current, enter, leave, escaping):
			continue
		for direction: Vector2i in DIRECTIONS:
			var next := current + direction
			if parents.has(next) or _is_blocked(next):
				continue
			parents[next] = current
			depth_out[next] = depth + 1
			queue.append(next)
	return parents


## True if the bot may stop in [param cell] after [param depth] steps.
func _can_stay(cell: Vector2i, depth: int) -> bool:
	var step := ArenaGrid.CELL_SIZE / _speed_px
	var enter := 0.0 if depth == 0 else _lead_time(_cell) + (depth - 0.5) * step
	return _cell_ok(cell, enter, INF, false)


## Path from the bot's cell to [param target] (start cell included).
static func _path_to(parents: Dictionary[Vector2i, Vector2i], target: Vector2i) -> Array[Vector2i]:
	var path: Array[Vector2i] = [target]
	while parents[path[0]] != path[0]:
		path.push_front(parents[path[0]])
	return path


# --- Planning --------------------------------------------------------------------

func _drop_goal() -> void:
	_goal = Goal.NONE
	_goal_cell = NO_CELL
	_path.clear()
	_stuck_time = 0.0


func _set_goal(kind: Goal, path: Array[Vector2i]) -> void:
	_goal = kind
	_goal_cell = path.back()
	_goal_age = 0.0
	_path = path


## Nearest cell where the bot can stay, reachable in time. Falls back to the
## reachable cell whose danger starts last.
func _plan_escape() -> void:
	var depths: Dictionary[Vector2i, int] = {}
	var parents := _search(true, depths)
	var best := NO_CELL
	for cell: Vector2i in parents:
		if _can_stay(cell, depths[cell]):
			if best == NO_CELL or depths[cell] < depths[best]:
				best = cell
	if best == NO_CELL:
		# No sure escape: run to the cell that burns last (or keep still).
		parents = _search_free()
		for cell: Vector2i in parents:
			var start := _danger[cell].x if _danger.has(cell) else INF
			var best_start := _danger[best].x if best != NO_CELL and _danger.has(best) else -INF
			if best == NO_CELL or start > best_start:
				best = cell
	_set_goal(Goal.ESCAPE, _path_to(parents, best))


## Plain BFS through free cells (no timing).
func _search_free() -> Dictionary[Vector2i, Vector2i]:
	var parents: Dictionary[Vector2i, Vector2i] = {_cell: _cell}
	var queue: Array[Vector2i] = [_cell]
	var head := 0
	while head < queue.size():
		var current := queue[head]
		head += 1
		for direction: Vector2i in DIRECTIONS:
			var next := current + direction
			if not parents.has(next) and not _is_blocked(next):
				parents[next] = current
				queue.append(next)
	return parents


## Picks the next goal (the bot is safe and idle).
func _think(intent: Intent) -> void:
	_think_left = _rng.randf_range(_profile.think_min, _profile.think_max)
	if _snap.can_push and _try_push(intent):
		return
	if _snap.bombs_left > 0 and _enemy_in_line(_cell):
		var chance := maxf(_profile.hunt_bomb_chance, _hunt_chance())
		if _try_drop(intent, true) or (_rng.randf() < chance and _try_drop(intent)):
			return
	var depths: Dictionary[Vector2i, int] = {}
	var parents := _search(false, depths)
	var reachable: Array[Vector2i] = []
	for cell: Vector2i in parents:
		if _can_stay(cell, depths[cell]):
			reachable.append(cell)

	# 1. A near power-up.
	var best := NO_CELL
	for cell: Vector2i in reachable:
		if _snap.power_ups.has(cell) and depths[cell] <= _profile.power_up_reach:
			if best == NO_CELL or depths[cell] < depths[best]:
				best = cell
	if best != NO_CELL:
		_set_goal(Goal.POWER_UP, _path_to(parents, best))
		return
	if _snap.bombs_left <= 0:
		_wander(reachable, depths, parents)
		return

	# 2. Sometimes (more and more often), a near spot with an enemy in the blast line.
	var hunt := _hunt_spot(reachable, depths)
	if hunt != NO_CELL and depths[hunt] <= _profile.hunt_reach and _rng.randf() < _hunt_chance():
		_set_goal(Goal.HUNT, _path_to(parents, hunt))
		return

	# 3. A spot where a bomb breaks bricks.
	var best_score := -INF
	for cell: Vector2i in reachable:
		if depths[cell] > BRICK_REACH or _bad_spots.has(cell) or _bombs.has(cell):
			continue
		var bricks := _bricks_hit(cell)
		if bricks == 0:
			continue
		var score := bricks * 3.0 - depths[cell] * 0.7 + _rng.randf_range(0.0, 1.5)
		if score > best_score:
			best_score = score
			best = cell
	if best != NO_CELL:
		_set_goal(Goal.BRICK, _path_to(parents, best))
		return

	# 4. Any spot with an enemy in the blast line.
	if hunt != NO_CELL:
		_set_goal(Goal.HUNT, _path_to(parents, hunt))
		return
	_wander(reachable, depths, parents)


func _hunt_chance() -> float:
	return minf(_profile.hunt_chance + _profile.hunt_growth * _age, _profile.hunt_max)


## Nearest reachable cell (not the bot's own) with an enemy in the blast line.
func _hunt_spot(reachable: Array[Vector2i], depths: Dictionary[Vector2i, int]) -> Vector2i:
	var best := NO_CELL
	for cell: Vector2i in reachable:
		if cell == _cell or _bad_spots.has(cell) or not _enemy_in_line(cell):
			continue
		if best == NO_CELL or depths[cell] < depths[best]:
			best = cell
	return best


func _wander(reachable: Array[Vector2i], depths: Dictionary[Vector2i, int],
		parents: Dictionary[Vector2i, Vector2i]) -> void:
	var options: Array[Vector2i] = []
	for cell: Vector2i in reachable:
		if depths[cell] >= 1 and depths[cell] <= 3:
			options.append(cell)
	if options.is_empty():
		return
	_set_goal(Goal.WANDER, _path_to(parents, options[_rng.randi_range(0, options.size() - 1)]))


## At the end of a path: bomb the spot if that was the goal, then think again soon.
func _on_goal_reached(intent: Intent) -> void:
	var kind := _goal
	if kind == Goal.NONE:
		return
	_drop_goal()
	_think_left = _rng.randf_range(_profile.think_min, _profile.think_max)
	if kind == Goal.BRICK and _bricks_hit(_cell) > 0 and _snap.bombs_left > 0:
		if not _try_drop(intent):
			_bad_spots[_cell] = BAD_SPOT_TIME
	elif kind == Goal.HUNT and _snap.bombs_left > 0 and _enemy_in_line(_cell):
		if not _try_drop(intent, true) and not _try_drop(intent):
			_bad_spots[_cell] = BAD_SPOT_TIME


## Drops a bomb on the bot's cell if an escape exists with it; then flees.
## With [param only_trap], only if the bomb also leaves an enemy without escape.
func _try_drop(intent: Intent, only_trap := false) -> bool:
	if _bombs.has(_cell) or _snap.bombs_left <= 0 or _in_danger(_cell):
		return false
	var mine := BombInfo.new()
	mine.cell = _cell
	mine.flame_range = _snap.flame_range
	mine.time_left = Tuning.BOMB_FUSE
	mine.owner_id = _snap.me_id
	var saved := _danger
	var with_mine: Dictionary[Vector2i, BombInfo] = _bombs.duplicate()
	with_mine[_cell] = mine
	_danger = danger_map(_snap.grid, with_mine, _snap.flames)
	var depths: Dictionary[Vector2i, int] = {}
	var parents := _search(true, depths)
	var best := _nearest_stay(parents, depths)
	if best == NO_CELL and _rng.randf() < _profile.risky_bomb_chance:
		_margin = 0.0
		parents = _search(true, depths)
		best = _nearest_stay(parents, depths)
		_margin = _profile.safety_margin
	if best == NO_CELL:
		_danger = saved
		return false
	if only_trap:
		# Enemies cannot walk through the new bomb.
		_bombs[_cell] = mine
		var trapped := _traps_enemy()
		_bombs.erase(_cell)
		if not trapped:
			_danger = saved
			return false
	intent.drop_bomb = true
	_pending_cell = _cell
	_pending_range = _snap.flame_range
	_pending_time = PENDING_BOMB_TIME
	_bombs[_cell] = mine
	_set_goal(Goal.ESCAPE, _path_to(parents, best))
	return true


func _nearest_stay(parents: Dictionary[Vector2i, Vector2i],
		depths: Dictionary[Vector2i, int]) -> Vector2i:
	var best := NO_CELL
	for cell: Vector2i in parents:
		if _can_stay(cell, depths[cell]) and (best == NO_CELL or depths[cell] < depths[best]):
			best = cell
	return best


## True if some enemy has no escape from the current danger map (it runs at the
## bot's speed, from its cell centre).
func _traps_enemy() -> bool:
	for position: Vector2 in _snap.enemies:
		if not _has_escape_from(ArenaGrid.world_to_cell(position)):
			return true
	return false


## True if a player on [param start] can reach a cell where it may stay, in time.
func _has_escape_from(start: Vector2i) -> bool:
	var step := ArenaGrid.CELL_SIZE / _speed_px
	var depths: Dictionary[Vector2i, int] = {start: 0}
	var queue: Array[Vector2i] = [start]
	var head := 0
	while head < queue.size():
		var current := queue[head]
		head += 1
		var depth := depths[current]
		var enter := 0.0 if depth == 0 else (depth - 0.5) * step
		if _cell_ok(current, enter, INF, false):
			return true
		if not _cell_ok(current, enter, (depth + 0.5) * step, true):
			continue
		for direction: Vector2i in DIRECTIONS:
			var next := current + direction
			if not depths.has(next) and not _is_blocked(next):
				depths[next] = depth + 1
				queue.append(next)
	return false


## With the Glove: pushes a next-door bomb toward an enemy standing in line behind it.
## The bot must be on its cell centre (the push needs contact).
func _try_push(intent: Intent) -> bool:
	if _lead_time(_cell) * _speed_px > ARRIVE:
		return false
	var enemy_cells: Array[Vector2i] = []
	for position: Vector2 in _snap.enemies:
		enemy_cells.append(ArenaGrid.world_to_cell(position))
	for direction: Vector2i in DIRECTIONS:
		if not _bombs.has(_cell + direction):
			continue
		for step: int in range(2, PUSH_REACH + 2):
			var target := _cell + direction * step
			if _is_blocked(target):
				break
			if enemy_cells.has(target):
				if _rng.randf() < _profile.push_chance:
					intent.push_direction = direction
					return true
				return false
	return false


## Bricks a bomb on [param cell] would break with the bot's range.
func _bricks_hit(cell: Vector2i) -> int:
	var count := 0
	for direction: Vector2i in DIRECTIONS:
		for step: int in range(1, _snap.flame_range + 1):
			var kind := _snap.grid.get_cell(cell + direction * step)
			if kind == ArenaGrid.Cell.BRICK:
				count += 1
			if kind != ArenaGrid.Cell.FLOOR:
				break
	return count


## True if an enemy stands in the blast line of a bomb on [param cell].
func _enemy_in_line(cell: Vector2i) -> bool:
	var enemy_cells: Array[Vector2i] = []
	for position: Vector2 in _snap.enemies:
		enemy_cells.append(ArenaGrid.world_to_cell(position))
	if enemy_cells.has(cell):
		return true
	for direction: Vector2i in DIRECTIONS:
		for step: int in range(1, _snap.flame_range + 1):
			var target := cell + direction * step
			if _snap.grid.is_solid(target):
				break
			if enemy_cells.has(target):
				return true
	return false


# --- Path following --------------------------------------------------------------

## Sets the intent's direction toward the next cell centre of the path.
func _follow_path(intent: Intent) -> void:
	intent.direction = Vector2i.ZERO
	intent.max_distance = 0.0
	while not _path.is_empty():
		var target := ArenaGrid.cell_to_world(_path[0])
		var offset := target - _snap.position
		if absf(offset.x) + absf(offset.y) < ARRIVE:
			_path.pop_front()
			continue
		# Already on the way to the next cell, in line: skip back-stepping.
		if _path.size() >= 2 and _between(_snap.position, target, ArenaGrid.cell_to_world(_path[1])):
			_path.pop_front()
			continue
		var along_x := absf(offset.x) >= ARRIVE
		var along_y := absf(offset.y) >= ARRIVE
		# Off the lane: centre on the short axis first (always free inside a cell).
		if along_x and along_y:
			along_x = absf(offset.x) < absf(offset.y)
		if along_x:
			intent.direction = Vector2i(int(signf(offset.x)), 0)
			intent.max_distance = absf(offset.x)
		else:
			intent.direction = Vector2i(0, int(signf(offset.y)))
			intent.max_distance = absf(offset.y)
		return


## True if [param point] lies on the straight segment between two cell centres.
static func _between(point: Vector2, from: Vector2, to: Vector2) -> bool:
	if absf(from.x - to.x) < ARRIVE:
		return absf(point.x - from.x) < ARRIVE and (point.y - from.y) * (to.y - point.y) > 0.0
	if absf(from.y - to.y) < ARRIVE:
		return absf(point.y - from.y) < ARRIVE and (point.x - from.x) * (to.x - point.x) > 0.0
	return false
