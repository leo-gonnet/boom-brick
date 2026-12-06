class_name BotBrain
extends RefCounted
## The mind of one computer player. Pure logic, no nodes: the caller fills a
## [BotBrain.Snapshot] every frame, calls [method update] and applies the returned
## [BotBrain.Intent] with the normal player rules (movement, bomb request).
## Use one instance per bot and per round (it keeps a plan between frames).
## [br][br]
## [b]Danger map[/b]: every perceived bomb is exploded in fuse order with
## [method Explosion.compute] (chain reactions explode together, broken bricks open
## the way for later bombs). A bomb on water drifts along the loop
## ([method Conveyor.next_cell]) and explodes on the first cell centre it reaches once
## its fuse is out. Each flame cell gets a lethal time window
## [code][start, end][/code] in seconds from now; burning cells get [code][0, left][/code].
## [br][br]
## [b]Moving[/b]: the bot walks from cell centre to cell centre along the fastest path
## (the current speeds it up downstream and slows it upstream). A path is checked
## against the danger map with the time the bot spends in each cell, plus the level's
## safety margin:[br]
## - escape paths (the bot stands in danger) may cross a blast zone before it blows;[br]
## - every other path only uses cells whose danger is over when the bot gets there;[br]
## - the last cell of a path must stay safe from the arrival on (on water: every cell
##   the current then carries the bot through).[br]
## A bomb is dropped only if an escape path exists with that bomb added. While the bot
## overlaps a bomb ([Movement] own bomb rule), it only leaves by moves the rule allows,
## tried from its exact position.
## [br][br]
## [b]Goals[/b], by priority: escape danger, pick up a near power-up, bomb an enemy in
## the blast line, sometimes (more often as the round goes on) hunt a near enemy, walk
## to a spot where a bomb breaks bricks or shakes a banana tree (then bomb it), hunt any
## enemy, wander. The bot keeps its goal until it is reached or no longer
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
## Score of a bomb spot: per brick and (Normal) per banana tree its flames reach.
const BRICK_VALUE := 3.0
const TREE_VALUE := 2.0
## Seconds added to the cost of resting on water when choosing where to escape.
const WATER_PENALTY := 0.5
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
## No progress toward the next cell for this long: give up the goal.
const STUCK_TIME := 0.5
## Spots where a bomb had no escape are skipped for this long (seconds).
const BAD_SPOT_TIME := 3.0
## Distance (world units) at which a cell centre counts as reached.
const ARRIVE := 0.5
## Cells of drift checked when the bot would rest on water.
const DRIFT_HORIZON := 8
## Slowest speed (cells per second) assumed when walking against the current.
const MIN_UPSTREAM_SPEED := 0.25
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
	var tree_value := BotBrain.TREE_VALUE
	var water_penalty := BotBrain.WATER_PENALTY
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
				profile.tree_value = 1.0
				profile.water_penalty = 0.0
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
				profile.tree_value = 2.5
				profile.water_penalty = 1.0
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
	## Seconds before a drifting bomb reaches the centre of [member cell] (0 when it
	## rests there). Negative: unknown, the brain guesses it from the cell changes.
	var drift_left := -1.0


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

	func add_bomb(bomb_id: int, cell: Vector2i, bomb_range: int, time_left: float, owner: int,
			drift_left := -1.0) -> void:
		var bomb := BotBrain.BombInfo.new()
		bomb.id = bomb_id
		bomb.cell = cell
		bomb.flame_range = bomb_range
		bomb.time_left = time_left
		bomb.owner_id = owner
		bomb.drift_left = drift_left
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


## Result of a path search from the bot's cell.
class Reach:
	extends RefCounted
	## Cell -> previous cell (the start maps to itself).
	var parents: Dictionary[Vector2i, Vector2i] = {}
	## Cell -> steps from the start.
	var depths: Dictionary[Vector2i, int] = {}
	## Cell -> seconds until the bot enters it.
	var enters: Dictionary[Vector2i, float] = {}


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
## Cell the follower last walked toward, and the closest the bot came to its centre
## while doing so (stuck detection).
var _heading := NO_CELL
var _progress_cell := NO_CELL
var _progress_best := INF
## Bomb id -> seconds left before the bot notices it (<= 0: noticed).
var _noticed: Dictionary[int, float] = {}
## Bomb id -> last cell seen, and seconds since it started drifting into it (INF: resting).
var _bomb_cells: Dictionary[int, Vector2i] = {}
var _bomb_drift_age: Dictionary[int, float] = {}
var _pending_cell := NO_CELL
var _pending_time := 0.0
var _pending_range := 0
## Cell -> seconds left during which it is not chosen as a bomb spot.
var _bad_spots: Dictionary[Vector2i, float] = {}

# Per-update state.
var _snap: Snapshot
var _delta := 0.0
var _bombs: Dictionary[Vector2i, BombInfo] = {}
## Every bomb cell that blocks movement, noticed or not (plus the pending one).
var _solid_bombs: Dictionary[Vector2i, bool] = {}
var _danger: Dictionary[Vector2i, Vector2] = {}
var _cell := Vector2i.ZERO
var _speed_px := 1.0
## Safety margin in use (smaller while the bot judges a risky bomb).
var _margin := SAFETY_MARGIN
## Directions the bot can leave its cell by from its exact position (own bomb rule).
var _exits: Array[Vector2i] = []
## Those of [member _exits] the bot takes in a straight line, skipping its cell centre.
var _straight_exits: Array[Vector2i] = []
var _exits_known := false
## Set by [method _follow_path] when every useful move is refused.
var _refused := false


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
	_delta = delta
	_margin = _profile.safety_margin
	_cell = ArenaGrid.world_to_cell(snapshot.position)
	_speed_px = maxf(snapshot.speed, 0.1) * ArenaGrid.CELL_SIZE
	_exits_known = false
	_goal_age += delta
	_age += delta
	_think_left -= delta
	_age_timers(delta)
	_perceive(delta)
	_danger = danger_map(snapshot.grid, _bombs, snapshot.flames)

	var intent := Intent.new()
	_track_progress(delta)
	if _stuck_time > STUCK_TIME:
		_drop_goal()

	if _threatened():
		if _goal != Goal.ESCAPE or not _path_is_safe(_path, true):
			_plan_escape()
	elif not _path.is_empty() and not _path_is_safe(_path, _goal == Goal.ESCAPE):
		_drop_goal()
	elif _goal == Goal.POWER_UP and not _snap.power_ups.has(_goal_cell):
		_drop_goal()
	elif _goal == Goal.HUNT and _goal_age > HUNT_GOAL_TIME:
		_drop_goal()

	_follow_path(intent)
	if _refused:
		_drop_goal()
		if _threatened():
			_plan_escape()
			_follow_path(intent)
	if _path.is_empty() and intent.direction == Vector2i.ZERO:
		_on_goal_reached(intent)
	if _path.is_empty() and _goal == Goal.NONE and _think_left <= 0.0 and not intent.drop_bomb:
		_think(intent)
		_follow_path(intent)
	return intent


## Counts the time without getting closer to the next cell centre.
func _track_progress(delta: float) -> void:
	if _path.is_empty() or _heading == NO_CELL:
		_progress_cell = NO_CELL
		_stuck_time = 0.0
		return
	var gap := _snap.position.distance_to(ArenaGrid.cell_to_world(_heading))
	if _heading != _progress_cell or gap < _progress_best - 0.5:
		_progress_cell = _heading
		_progress_best = gap
		_stuck_time = 0.0
	else:
		_stuck_time += delta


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
	_solid_bombs.clear()
	var alive_ids: Dictionary[int, bool] = {}
	for bomb: BombInfo in _snap.bombs:
		alive_ids[bomb.id] = true
		_solid_bombs[bomb.cell] = true
		if bomb.drift_left < 0.0:
			bomb.drift_left = _guess_drift_left(bomb, delta)
		if not _noticed.has(bomb.id):
			var delay := 0.0
			if bomb.owner_id != _snap.me_id:
				delay = _rng.randf_range(reaction_min, reaction_max)
				var late_chance := minf(_profile.late_chance + _profile.late_growth * _age,
						_profile.late_max_chance)
				if mistakes and _rng.randf() < late_chance:
					delay = _rng.randf_range(_profile.late_min, _profile.late_max)
			else:
				# The bomb asked for: it may already have drifted off its cell.
				_pending_cell = NO_CELL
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
	for id: int in _bomb_cells.keys():
		if not alive_ids.has(id):
			_bomb_cells.erase(id)
			_bomb_drift_age.erase(id)
	if _pending_cell != NO_CELL and not _bombs.has(_pending_cell):
		var pending := BombInfo.new()
		pending.cell = _pending_cell
		pending.flame_range = _pending_range
		pending.time_left = Tuning.BOMB_FUSE - (PENDING_BOMB_TIME - _pending_time)
		pending.owner_id = _snap.me_id
		_bombs[_pending_cell] = pending
		_solid_bombs[_pending_cell] = true


## Seconds before [param bomb] reaches its cell centre, from the moment its cell last
## changed with the current (a drift step takes 1 / [constant Conveyor.SPEED] s).
func _guess_drift_left(bomb: BombInfo, delta: float) -> float:
	if not _bomb_cells.has(bomb.id):
		_bomb_drift_age[bomb.id] = INF
	elif _bomb_cells[bomb.id] != bomb.cell:
		var old := _bomb_cells[bomb.id]
		_bomb_drift_age[bomb.id] = 0.0 if _snap.grid.flow(old) == bomb.cell - old else INF
	else:
		_bomb_drift_age[bomb.id] += delta
	_bomb_cells[bomb.id] = bomb.cell
	return maxf(1.0 / Conveyor.SPEED - _bomb_drift_age[bomb.id], 0.0)


## Lethal time windows: cell -> Vector2(start, end), seconds from now. Bombs explode
## in fuse order (a bomb on water where the current has carried it); a chain explodes
## at the time of its first bomb, with the other bombs where they are by then.
static func danger_map(grid: ArenaGrid, bombs: Dictionary[Vector2i, BombInfo],
		flames: Dictionary[Vector2i, float]) -> Dictionary[Vector2i, Vector2]:
	var danger: Dictionary[Vector2i, Vector2] = {}
	for cell: Vector2i in flames:
		_add_window(danger, cell, 0.0, flames[cell])
	if bombs.is_empty():
		return danger
	var field := ArenaGrid.from_array(grid.to_array())
	var routes: Dictionary[Vector2i, Array] = {}
	var times: Dictionary[Vector2i, PackedFloat32Array] = {}
	var blow_at: Dictionary[Vector2i, float] = {}
	for key: Vector2i in bombs:
		var bomb := bombs[key]
		var cells: Array[Vector2i] = [key]
		var arrivals := PackedFloat32Array([maxf(bomb.drift_left, 0.0)])
		var is_taken := func(cell: Vector2i) -> bool: return cell != key and bombs.has(cell)
		while arrivals[arrivals.size() - 1] < bomb.time_left and cells.size() < 64:
			var next := Conveyor.next_cell(grid, cells.back(), is_taken)
			if next == cells.back():
				break
			cells.append(next)
			arrivals.append(arrivals[arrivals.size() - 1] + 1.0 / Conveyor.SPEED)
		routes[key] = cells
		times[key] = arrivals
		blow_at[key] = maxf(arrivals[arrivals.size() - 1], maxf(bomb.time_left, 0.0))
	while not blow_at.is_empty():
		var first := NO_CELL
		for key: Vector2i in blow_at:
			if first == NO_CELL or blow_at[key] < blow_at[first]:
				first = key
		var start := blow_at[first]
		var ranges: Dictionary[Vector2i, int] = {}
		var keys: Dictionary[Vector2i, Vector2i] = {}
		for key: Vector2i in blow_at:
			var at := _route_cell(routes[key], times[key], start)
			if key == first or not ranges.has(at):
				ranges[at] = bombs[key].flame_range
				keys[at] = key
		var origin := _route_cell(routes[first], times[first], start)
		var blast := Explosion.compute(field, ranges, [origin])
		blow_at.erase(first)
		for cell: Vector2i in blast.exploded_bombs:
			blow_at.erase(keys[cell])
		for cell: Vector2i in blast.flames:
			_add_window(danger, cell, start, start + Tuning.FLAME_LIFETIME)
		for cell: Vector2i in blast.destroyed_bricks:
			field.set_cell(cell, ArenaGrid.Cell.FLOOR)
	return danger


## Cell a drifting bomb is on (or heading to) at [param time].
static func _route_cell(cells: Array, arrivals: PackedFloat32Array, time: float) -> Vector2i:
	for index: int in arrivals.size():
		if arrivals[index] >= time:
			return cells[index]
	return cells.back()


static func _add_window(danger: Dictionary[Vector2i, Vector2], cell: Vector2i, start: float,
		end: float) -> void:
	if danger.has(cell):
		var old := danger[cell]
		danger[cell] = Vector2(minf(old.x, start), maxf(old.y, end))
	else:
		danger[cell] = Vector2(start, end)


func _in_danger(cell: Vector2i) -> bool:
	return _danger.has(cell)


## True if the bot must move: its cell will burn, or the current carries it into fire.
func _threatened() -> bool:
	return _in_danger(_cell) or not _can_stay(_cell, 0.0)


# --- Timing ----------------------------------------------------------------------

## Seconds to cross [param cell] (centre to edge and back) moving in [param direction].
func _cross_time(cell: Vector2i, direction: Vector2i) -> float:
	var speed := maxf(_snap.speed, 0.1)
	var flow := _snap.grid.flow(cell)
	var upstream := maxf(speed - Conveyor.SPEED, MIN_UPSTREAM_SPEED)
	if flow == Vector2i.ZERO:
		return 1.0 / speed
	if flow == direction:
		return 1.0 / (speed + Conveyor.SPEED)
	if flow == -direction:
		return 1.0 / upstream
	# Across: the current pushes the bot off its lane; it walks back upstream.
	return 1.0 / speed + Conveyor.SPEED / speed / upstream


## Seconds from the centre of [param cell] to the centre of the next cell that way.
func _step_time(cell: Vector2i, direction: Vector2i) -> float:
	return 0.5 * (_cross_time(cell, direction) + _cross_time(cell + direction, direction))


## Seconds from the bot's exact position to the centre of [param cell], a neighbour of
## its cell (or the cell itself).
func _start_time(cell: Vector2i) -> float:
	var offset := ArenaGrid.cell_to_world(cell) - _snap.position
	var cells := (absf(offset.x) + absf(offset.y)) / ArenaGrid.CELL_SIZE
	if cell == _cell:
		return cells / maxf(_snap.speed, 0.1)
	return cells * _step_time(_cell, cell - _cell)


# --- Path safety -----------------------------------------------------------------

## True if the bot may walk [param path] from its position now. [param escaping]
## allows crossing a blast zone before it blows (see class doc).
func _path_is_safe(path: Array[Vector2i], escaping: bool) -> bool:
	if path.is_empty():
		return _can_stay(_cell, 0.0)
	var cells: Array[Vector2i] = path.duplicate()
	if cells[0] != _cell:
		cells.push_front(_cell)
	if cells.size() >= 2 and not _first_moves().has(cells[1] - cells[0]):
		return false
	var enter := 0.0
	var arrive := 0.0
	for index: int in cells.size():
		var cell := cells[index]
		if index > 0 and _is_blocked(cell):
			return false
		if index == cells.size() - 1:
			return _can_stay(cell, enter)
		var direction := cells[index + 1] - cell
		if absi(direction.x) + absi(direction.y) != 1:
			return false
		var step := _step_time(cell, direction)
		var next_arrive := _start_time(cells[1]) if index == 0 else arrive + step
		var leave := maxf(next_arrive - 0.5 * step, 0.0)
		if not _cell_ok(cell, enter, leave, escaping):
			return false
		enter = leave
		arrive = next_arrive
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


## True if the bot may stop in [param cell] from [param enter] on. On water it does not
## stand still: every cell the current carries it through must be safe in turn.
func _can_stay(cell: Vector2i, enter: float) -> bool:
	var current := cell
	var time := enter
	for drift: int in DRIFT_HORIZON:
		var flow := _snap.grid.flow(current)
		if flow == Vector2i.ZERO or _is_blocked(current + flow):
			return _cell_ok(current, time, INF, false)
		var leave := time + 1.0 / Conveyor.SPEED
		if not _cell_ok(current, time, leave, true):
			return false
		current += flow
		time = leave
	return true


func _is_blocked(cell: Vector2i) -> bool:
	return _snap.grid.is_solid(cell) or _bombs.has(cell)


## Fastest search from the bot's position through free cells, keeping only cells that
## are safe to cross at the time the bot gets there. The first step only uses the
## moves of [method _first_moves].
func _search(escaping: bool) -> Reach:
	var reach := Reach.new()
	reach.parents[_cell] = _cell
	reach.depths[_cell] = 0
	reach.enters[_cell] = 0.0
	var arrive: Dictionary[Vector2i, float] = {_cell: _start_time(_cell)}
	var done: Dictionary[Vector2i, bool] = {}
	var open: Array[Vector2i] = [_cell]
	while not open.is_empty():
		var pick := 0
		for index: int in open.size():
			if arrive[open[index]] < arrive[open[pick]]:
				pick = index
		var current := open[pick]
		open.remove_at(pick)
		if done.has(current):
			continue
		done[current] = true
		var directions := _first_moves() if current == _cell else DIRECTIONS
		for direction: Vector2i in directions:
			var next := current + direction
			if done.has(next) or _is_blocked(next):
				continue
			var step := _step_time(current, direction)
			var time := _start_time(next) if current == _cell else arrive[current] + step
			var leave := maxf(time - 0.5 * step, 0.0)
			if arrive.has(next) and arrive[next] <= time:
				continue
			if not _cell_ok(current, reach.enters[current], leave, escaping):
				continue
			arrive[next] = time
			reach.parents[next] = current
			reach.depths[next] = reach.depths[current] + 1
			reach.enters[next] = leave
			open.append(next)
	return reach


## Path from the bot's cell to [param target] (start cell included).
static func _path_to(parents: Dictionary[Vector2i, Vector2i], target: Vector2i) -> Array[Vector2i]:
	var path: Array[Vector2i] = [target]
	while parents[path[0]] != path[0]:
		path.push_front(parents[path[0]])
	return path


# --- Own bomb rule -----------------------------------------------------------------

## Bomb cells the bot's circle overlaps: [Movement] lets it stand there, but refuses
## moves back toward their centres.
func _anchors() -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for cell: Vector2i in Movement.overlapping_cells(_snap.position):
		if _solid_bombs.has(cell):
			result.append(cell)
	return result


func _solid_check() -> Callable:
	return Movement.solid_check(_snap.grid, _solid_bombs)


## Directions the bot can take to leave its cell: all of them, except while it
## overlaps a bomb: then only those that really take it off the bomb, tried with the
## movement rules from its exact position, the way [method _follow_path] walks.
func _first_moves() -> Array[Vector2i]:
	if _exits_known:
		return _exits
	_exits_known = true
	_exits = DIRECTIONS.duplicate()
	_straight_exits = DIRECTIONS.duplicate()
	var anchors := _anchors()
	if anchors.is_empty():
		return _exits
	var solid := _solid_check()
	var leaving: Array[Vector2i] = []
	_straight_exits.clear()
	for direction: Vector2i in DIRECTIONS:
		if _leaves_straight(direction, anchors, solid):
			_straight_exits.append(direction)
			leaving.append(direction)
		elif _leaves_by_centre(direction, anchors, solid):
			leaving.append(direction)
	if not leaving.is_empty():
		_exits = leaving
	return _exits


## True if walking straight in [param direction] takes the bot off [param anchors].
func _leaves_straight(direction: Vector2i, anchors: Array[Vector2i], solid: Callable) -> bool:
	var position := _snap.position
	var ignored: Array[Vector2i] = anchors.duplicate()
	for attempt: int in 40:
		var moved := Movement.move(position, direction, 4.0, solid, ignored)
		if moved.distance_to(position) < 0.01:
			return false
		position = moved
		ignored = Movement.still_overlapping(position, ignored)
		if ignored.is_empty():
			return true
	return false


## True if walking to the bot's cell centre, then on in [param direction], takes it off
## [param anchors] (each move picked like [method _follow_path] does).
func _leaves_by_centre(direction: Vector2i, anchors: Array[Vector2i], solid: Callable) -> bool:
	var position := _snap.position
	var ignored: Array[Vector2i] = anchors.duplicate()
	var targets: Array[Vector2] = [ArenaGrid.cell_to_world(_cell),
			ArenaGrid.cell_to_world(_cell + direction)]
	for attempt: int in 60:
		var offset := targets[0] - position
		if absf(offset.x) + absf(offset.y) < ARRIVE:
			targets.pop_front()
			if targets.is_empty():
				return false
			continue
		var moves: Array[Vector2i] = []
		if absf(offset.x) >= ARRIVE:
			moves.append(Vector2i(int(signf(offset.x)), 0))
		if absf(offset.y) >= ARRIVE:
			moves.append(Vector2i(0, int(signf(offset.y))))
		if moves.size() == 2 and absf(offset.y) < absf(offset.x):
			moves.reverse()
		var moved := position
		for move: Vector2i in moves:
			var axis := 0 if move.x != 0 else 1
			moved = Movement.move(position, move, minf(4.0, absf(offset[axis])), solid, ignored)
			if moved.distance_to(position) >= 0.01:
				break
		if moved.distance_to(position) < 0.01:
			return false
		position = moved
		ignored = Movement.still_overlapping(position, ignored)
		if ignored.is_empty():
			return true
	return false


## True if a move in [param direction] would move the bot this frame.
func _may_press(direction: Vector2i) -> bool:
	var anchors := _anchors()
	if anchors.is_empty():
		return true
	var distance := maxf(_speed_px * _delta, 1.0)
	return Movement.move(_snap.position, direction, distance, _solid_check(), anchors) \
			.distance_to(_snap.position) > 0.01


# --- Planning --------------------------------------------------------------------

func _drop_goal() -> void:
	_goal = Goal.NONE
	_goal_cell = NO_CELL
	_path.clear()
	_stuck_time = 0.0
	_progress_cell = NO_CELL


func _set_goal(kind: Goal, path: Array[Vector2i]) -> void:
	_goal = kind
	_goal_cell = path.back()
	_goal_age = 0.0
	_path = path


## Fastest cell where the bot can stay, reachable in time (dry land preferred), with
## the safety margin if possible. Falls back to the reachable cell whose danger starts
## last.
func _plan_escape() -> void:
	var reach := _search(true)
	var best := _best_stay(reach)
	if best == NO_CELL:
		# A plan made with the margin can lose it on the way: keep it without.
		_margin = 0.0
		reach = _search(true)
		best = _best_stay(reach)
		_margin = _profile.safety_margin
	var parents := reach.parents
	if best == NO_CELL:
		# No sure escape: run to the cell that burns last (or keep still).
		parents = _search_free()
		for cell: Vector2i in parents:
			var start := _danger[cell].x if _danger.has(cell) else INF
			var best_start := _danger[best].x if best != NO_CELL and _danger.has(best) else -INF
			if best == NO_CELL or start > best_start:
				best = cell
	_set_goal(Goal.ESCAPE, _path_to(parents, best))


## Cell of [param reach] where the bot can stay, soonest (water costs extra).
func _best_stay(reach: Reach) -> Vector2i:
	var best := NO_CELL
	var best_cost := INF
	for cell: Vector2i in reach.parents:
		if not _can_stay(cell, reach.enters[cell]):
			continue
		var cost := reach.enters[cell]
		if _snap.grid.is_water(cell):
			cost += _profile.water_penalty
		if cost < best_cost:
			best = cell
			best_cost = cost
	return best


## Plain BFS through free cells (no timing).
func _search_free() -> Dictionary[Vector2i, Vector2i]:
	var parents: Dictionary[Vector2i, Vector2i] = {_cell: _cell}
	var queue: Array[Vector2i] = [_cell]
	var head := 0
	while head < queue.size():
		var current := queue[head]
		head += 1
		var directions := _first_moves() if current == _cell else DIRECTIONS
		for direction: Vector2i in directions:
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
	var reach := _search(false)
	var depths := reach.depths
	var reachable: Array[Vector2i] = []
	for cell: Vector2i in reach.parents:
		if _can_stay(cell, reach.enters[cell]):
			reachable.append(cell)

	# 1. A near power-up.
	var best := NO_CELL
	for cell: Vector2i in reachable:
		if _snap.power_ups.has(cell) and depths[cell] <= _profile.power_up_reach:
			if best == NO_CELL or depths[cell] < depths[best]:
				best = cell
	if best != NO_CELL:
		_set_goal(Goal.POWER_UP, _path_to(reach.parents, best))
		return
	if _snap.bombs_left <= 0:
		_wander(reachable, reach)
		return

	# 2. Sometimes (more and more often), a near spot with an enemy in the blast line.
	var hunt := _hunt_spot(reachable, depths)
	if hunt != NO_CELL and depths[hunt] <= _profile.hunt_reach and _rng.randf() < _hunt_chance():
		_set_goal(Goal.HUNT, _path_to(reach.parents, hunt))
		return

	# 3. A spot where a bomb breaks bricks or shakes a banana tree (not on water: the
	# bomb would drift away).
	var best_score := -INF
	for cell: Vector2i in reachable:
		if depths[cell] > BRICK_REACH or _bad_spots.has(cell) or _bombs.has(cell) \
				or _snap.grid.is_water(cell):
			continue
		var value := _spot_value(cell)
		if value <= 0.0:
			continue
		var score := value - depths[cell] * 0.7 + _rng.randf_range(0.0, 1.5)
		if score > best_score:
			best_score = score
			best = cell
	if best != NO_CELL:
		_set_goal(Goal.BRICK, _path_to(reach.parents, best))
		return

	# 4. Any spot with an enemy in the blast line.
	if hunt != NO_CELL:
		_set_goal(Goal.HUNT, _path_to(reach.parents, hunt))
		return
	_wander(reachable, reach)


func _hunt_chance() -> float:
	return minf(_profile.hunt_chance + _profile.hunt_growth * _age, _profile.hunt_max)


## Nearest reachable dry cell (not the bot's own) with an enemy in the blast line.
func _hunt_spot(reachable: Array[Vector2i], depths: Dictionary[Vector2i, int]) -> Vector2i:
	var best := NO_CELL
	for cell: Vector2i in reachable:
		if cell == _cell or _bad_spots.has(cell) or _snap.grid.is_water(cell) \
				or not _enemy_in_line(cell):
			continue
		if best == NO_CELL or depths[cell] < depths[best]:
			best = cell
	return best


## A random near cell, dry land when there is some.
func _wander(reachable: Array[Vector2i], reach: Reach) -> void:
	var options: Array[Vector2i] = []
	var dry: Array[Vector2i] = []
	for cell: Vector2i in reachable:
		if reach.depths[cell] >= 1 and reach.depths[cell] <= 3:
			options.append(cell)
			if not _snap.grid.is_water(cell):
				dry.append(cell)
	if not dry.is_empty():
		options = dry
	if options.is_empty():
		return
	_set_goal(Goal.WANDER, _path_to(reach.parents, options[_rng.randi_range(0, options.size() - 1)]))


## At the end of a path: bomb the spot if that was the goal, then think again soon.
func _on_goal_reached(intent: Intent) -> void:
	var kind := _goal
	if kind == Goal.NONE:
		return
	_drop_goal()
	_think_left = _rng.randf_range(_profile.think_min, _profile.think_max)
	if kind == Goal.BRICK and _spot_value(_cell) > 0.0 and _snap.bombs_left > 0:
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
	mine.drift_left = 0.0
	var saved := _danger
	var with_mine: Dictionary[Vector2i, BombInfo] = _bombs.duplicate()
	with_mine[_cell] = mine
	_danger = danger_map(_snap.grid, with_mine, _snap.flames)
	var had_solid := _solid_bombs.has(_cell)
	_solid_bombs[_cell] = true
	_exits_known = false
	var reach := _search(true)
	var best := _best_stay(reach)
	if best == NO_CELL and _rng.randf() < _profile.risky_bomb_chance:
		_margin = 0.0
		reach = _search(true)
		best = _best_stay(reach)
		_margin = _profile.safety_margin
	var dropped := best != NO_CELL
	if dropped and only_trap:
		# Enemies cannot walk through the new bomb.
		_bombs[_cell] = mine
		dropped = _traps_enemy()
		_bombs.erase(_cell)
	if not dropped:
		_danger = saved
		if not had_solid:
			_solid_bombs.erase(_cell)
		_exits_known = false
		return false
	intent.drop_bomb = true
	_pending_cell = _cell
	_pending_range = _snap.flame_range
	_pending_time = PENDING_BOMB_TIME
	_bombs[_cell] = mine
	_set_goal(Goal.ESCAPE, _path_to(reach.parents, best))
	return true


## True if some enemy has no escape from the current danger map (it runs at the
## bot's speed, from its cell centre).
func _traps_enemy() -> bool:
	for position: Vector2 in _snap.enemies:
		if not _has_escape_from(ArenaGrid.world_to_cell(position)):
			return true
	return false


## True if a player on [param start] can reach a cell where it may stay, in time.
func _has_escape_from(start: Vector2i) -> bool:
	var arrive: Dictionary[Vector2i, float] = {start: 0.0}
	var enters: Dictionary[Vector2i, float] = {start: 0.0}
	var queue: Array[Vector2i] = [start]
	var head := 0
	while head < queue.size():
		var current := queue[head]
		head += 1
		if _can_stay(current, enters[current]):
			return true
		for direction: Vector2i in DIRECTIONS:
			var next := current + direction
			if arrive.has(next) or _is_blocked(next):
				continue
			var step := _step_time(current, direction)
			var leave := arrive[current] + 0.5 * step
			if not _cell_ok(current, enters[current], leave, true):
				continue
			arrive[next] = arrive[current] + step
			enters[next] = leave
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


## Worth of a bomb on [param cell]: the bricks it breaks and the banana trees it shakes
## (each tree drops a power-up). Rocks and empty trees stop flames and count nothing.
func _spot_value(cell: Vector2i) -> float:
	var value := 0.0
	for direction: Vector2i in DIRECTIONS:
		for step: int in range(1, _snap.flame_range + 1):
			var kind := _snap.grid.get_cell(cell + direction * step)
			if kind == ArenaGrid.Cell.BRICK:
				value += BRICK_VALUE
			elif kind == ArenaGrid.Cell.TREE:
				value += _profile.tree_value
			if kind != ArenaGrid.Cell.FLOOR:
				break
	return value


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

## Sets the intent's direction toward the next cell centre of the path. On water the
## move allows for this frame's drift. Moves the own bomb rule refuses are not pressed:
## [member _refused] is set instead.
func _follow_path(intent: Intent) -> void:
	intent.direction = Vector2i.ZERO
	intent.max_distance = 0.0
	_refused = false
	_heading = NO_CELL
	var drift := Vector2(_snap.grid.flow(_cell)) * Conveyor.SPEED_PIXELS * _delta
	var arrive := ARRIVE + 2.0 * drift.length()
	while not _path.is_empty():
		var target := ArenaGrid.cell_to_world(_path[0])
		var offset := target - _snap.position
		if absf(offset.x) + absf(offset.y) < arrive:
			_path.pop_front()
			continue
		# Already on the way to the next cell, in line: skip back-stepping.
		if _path.size() >= 2 and _between(_snap.position, target, ArenaGrid.cell_to_world(_path[1])):
			_path.pop_front()
			continue
		offset -= drift
		var candidates: Array[Vector2i] = []
		var x_move := Vector2i(int(signf(offset.x)), 0)
		var y_move := Vector2i(0, int(signf(offset.y)))
		# Off the lane: centre on the short axis first (always free inside a cell).
		# On water, offsets the current makes are left to corner assist.
		if absf(offset.x) >= arrive and absf(offset.y) >= arrive:
			candidates = [x_move, y_move]
			if absf(offset.y) <= absf(offset.x):
				candidates.reverse()
		elif absf(offset.x) >= absf(offset.y) and absf(offset.x) >= ARRIVE:
			candidates = [x_move]
		elif absf(offset.y) >= ARRIVE:
			candidates = [y_move]
		else:
			return
		for direction: Vector2i in candidates:
			if _may_press(direction):
				var axis := 0 if direction.x != 0 else 1
				intent.direction = direction
				_heading = _path[0]
				intent.max_distance = absf(offset[axis])
				return
		if _path.size() >= 2 and _path[0] == _cell and not _anchors().is_empty():
			# On a bomb and the way through the centre is refused: leave straight.
			var exit := _path[1] - _path[0]
			_first_moves()
			if _straight_exits.has(exit) and _may_press(exit):
				var axis := 0 if exit.x != 0 else 1
				intent.direction = exit
				_heading = _path[1]
				intent.max_distance = absf(ArenaGrid.cell_to_world(_path[1])[axis] - _snap.position[axis])
				return
		_refused = true
		return


## True if [param point] lies on the straight segment between two cell centres.
static func _between(point: Vector2, from: Vector2, to: Vector2) -> bool:
	if absf(from.x - to.x) < ARRIVE:
		return absf(point.x - from.x) < ARRIVE and (point.y - from.y) * (to.y - point.y) > 0.0
	if absf(from.y - to.y) < ARRIVE:
		return absf(point.y - from.y) < ARRIVE and (point.x - from.x) * (to.x - point.x) > 0.0
	return false
