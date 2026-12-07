class_name BotBrain
extends RefCounted

const SAFETY_MARGIN := 0.2
const REACTION_MIN := 0.15
const REACTION_MAX := 0.3
const LATE_CHANCE := 0.08
const LATE_CHANCE_GROWTH := 0.006
const LATE_CHANCE_MAX := 0.45
const LATE_MIN := 1.5
const LATE_MAX := 3.0
const THINK_MIN := 0.1
const THINK_MAX := 0.3
const POWER_UP_REACH := 8
const BRICK_REACH := 20
const BRICK_VALUE := 3.0
const TREE_VALUE := 2.0
const WATER_PENALTY := 0.5
const PUSH_CHANCE := 0.7
const PUSH_REACH := 8
const HUNT_BOMB_CHANCE := 0.4
const HUNT_GOAL_TIME := 1.5
const HUNT_REACH := 8
const HUNT_CHANCE := 0.3
const HUNT_CHANCE_GROWTH := 0.01
const HUNT_CHANCE_MAX := 0.8
const PENDING_BOMB_TIME := 0.5
const STUCK_TIME := 0.5
const STILL_TIME := 1.0
const BLOCK_TIME := 2.0
const BAD_SPOT_TIME := 3.0
const ARRIVE := 0.5
const WATER_SLACK := 0.3 * ArenaGrid.CELL_SIZE
const DRIFT_HORIZON := 8
const MIN_UPSTREAM_SPEED := 0.25
const ITEM_WAIT := 0.5
const MINE_ZONE_PENALTY := 1.0
const MINE_ROOM := 8
const DODGE_WAIT := 0.5
const PINEAPPLE_MIN_VALUE := 6.0
const PINEAPPLE_ENEMY_VALUE := 6.0
const PINEAPPLE_REACH := 8
const CLOSING_HORIZON := 2.0
const SHELTER_SLACK := 1.5
const CUT_OFF_TIME := 3.0
const CLOSING_SOON := 6.0
const MAX_WAIT := 1.5
const NO_CELL := Vector2i(-9999, -9999)
const DIRECTIONS: Array[Vector2i] = [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]

enum Goal { NONE, ESCAPE, POWER_UP, BRICK, HUNT, WANDER, ITEM, DODGE }
enum Level { EASY, NORMAL, HARD }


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
	var risky_bomb_chance := 0.0
	var item_use_chance := 0.8
	var banana_range := 6
	var banana_miss_chance := 0.0
	var item_patience := 10.0
	var dodge_items := true
	var hammer_hunt := false
	var quick_items := false
	var mine_reach := 8
	var careful_mines := true
	var random_throw_chance := 0.0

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
				profile.item_use_chance = 0.35
				profile.banana_range = 4
				profile.banana_miss_chance = 0.3
				profile.item_patience = 12.0
				profile.dodge_items = false
				profile.mine_reach = 3
				profile.careful_mines = false
				profile.random_throw_chance = 0.15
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
				profile.item_use_chance = 1.0
				profile.banana_range = 9
				profile.item_patience = 8.0
				profile.hammer_hunt = true
				profile.quick_items = true
				profile.mine_reach = 12
		return profile


class BombInfo:
	extends RefCounted
	var id := 0
	var cell := Vector2i.ZERO
	var flame_range := 1
	var time_left := 0.0
	var owner_id := 0
	var drift_left := -1.0


class MineInfo:
	extends RefCounted
	var cell := Vector2i.ZERO
	var flame_range := 1
	var armed := false


class EnemyInfo:
	extends RefCounted
	var id := 0
	var position := Vector2.ZERO
	var facing := Vector2i.DOWN
	var item := PowerUp.Kind.NONE


class Snapshot:
	extends RefCounted
	var grid: ArenaGrid
	var bombs: Array[BotBrain.BombInfo] = []
	var flames: Dictionary[Vector2i, float] = {}
	var power_ups: Dictionary[Vector2i, int] = {}
	var me_id := 0
	var position := Vector2.ZERO
	var speed := Tuning.BASE_SPEED
	var bombs_left := 1
	var flame_range := Tuning.BASE_FLAME_RANGE
	var can_push := false
	var enemies: Array[Vector2] = []
	var enemy_details: Array[BotBrain.EnemyInfo] = []
	var item := PowerUp.Kind.NONE
	var item_uses := 0
	var mines: Array[BotBrain.MineInfo] = []
	var pineapples: Array[BotBrain.BombInfo] = []
	var confused := false
	var frozen_left := 0.0
	var closing: Dictionary[Vector2i, float] = {}
	var hurry := false

	func add_enemy(enemy_id: int, enemy_position: Vector2, enemy_facing: Vector2i,
			enemy_item := PowerUp.Kind.NONE) -> void:
		var enemy := BotBrain.EnemyInfo.new()
		enemy.id = enemy_id
		enemy.position = enemy_position
		enemy.facing = enemy_facing
		enemy.item = enemy_item
		enemy_details.append(enemy)
		enemies.append(enemy_position)

	func add_mine(cell: Vector2i, mine_range: int, armed: bool) -> void:
		var mine := BotBrain.MineInfo.new()
		mine.cell = cell
		mine.flame_range = mine_range
		mine.armed = armed
		mines.append(mine)

	func add_pineapple(cell: Vector2i, pineapple_range: int, time_left: float) -> void:
		pineapples.append(BotBrain.pineapple_info(cell, pineapple_range, time_left))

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


class Intent:
	extends RefCounted
	var direction := Vector2i.ZERO
	var max_distance := 0.0
	var drop_bomb := false
	var push_direction := Vector2i.ZERO
	var use_item := false
	var face := Vector2i.ZERO


class Route:
	extends RefCounted
	var cells: Array[Vector2i] = []
	var arrivals := PackedFloat32Array()


class Reach:
	extends RefCounted
	var parents: Dictionary[Vector2i, Vector2i] = {}
	var depths: Dictionary[Vector2i, int] = {}
	var enters: Dictionary[Vector2i, float] = {}


var reaction_min := REACTION_MIN
var reaction_max := REACTION_MAX
var level := Level.NORMAL
var mistakes := true

var _profile: Profile
var _rng := RandomNumberGenerator.new()
var _goal := Goal.NONE
var _goal_cell := NO_CELL
var _goal_age := 0.0
var _age := 0.0
var _path: Array[Vector2i] = []
var _think_left := 0.0
var _stuck_time := 0.0
var _heading := NO_CELL
var _progress_cell := NO_CELL
var _progress_best := INF
var _noticed: Dictionary[int, float] = {}
var _bomb_cells: Dictionary[int, Vector2i] = {}
var _bomb_drift_age: Dictionary[int, float] = {}
var _pending_cell := NO_CELL
var _pending_time := 0.0
var _pending_range := 0
var _bad_spots: Dictionary[Vector2i, float] = {}
var _blocked_cells: Dictionary[Vector2i, float] = {}
var _still_time := 0.0
var _last_position := Vector2.INF
var _correcting := Vector2i.ZERO
var _item_wait := 0.0
var _item_held := 0.0
var _dodge_wait := 0.0
var _goal_follows_enemy := false
var _holding := false
var _drop_cell := NO_CELL
var _drop_danger: Dictionary[Vector2i, PackedVector2Array] = {}
var _no_windows := PackedVector2Array()

var _snap: Snapshot
var _delta := 0.0
var _bombs: Dictionary[Vector2i, BombInfo] = {}
var _solid_bombs: Dictionary[Vector2i, bool] = {}
var _danger: Dictionary[Vector2i, PackedVector2Array] = {}
var _cell := Vector2i.ZERO
var _speed_px := 1.0
var _margin := SAFETY_MARGIN
var _mine_cells: Dictionary[Vector2i, bool] = {}
var _mine_zone: Dictionary[Vector2i, bool] = {}
var _mine_ranges: Dictionary[Vector2i, int] = {}
var _free_area: Dictionary[Vector2i, Vector2i] = {}


func _init(bot_level := Level.NORMAL) -> void:
	level = bot_level
	_profile = Profile.for_level(bot_level)
	reaction_min = _profile.reaction_min
	reaction_max = _profile.reaction_max
	_rng.randomize()
	_think_left = _rng.randf_range(_profile.think_min, _profile.think_max)


func set_seed(value: int) -> void:
	_rng.seed = value


func goal() -> Goal:
	return _goal


func update(snapshot: Snapshot, delta: float) -> Intent:
	_snap = snapshot
	_delta = delta
	_drop_cell = NO_CELL
	_margin = _profile.safety_margin
	_cell = ArenaGrid.world_to_cell(snapshot.position)
	_speed_px = maxf(snapshot.speed, 0.1) * ArenaGrid.CELL_SIZE
	_goal_age += delta
	_age += delta
	_think_left -= delta
	_age_timers(delta)
	_item_held = _item_held + delta if snapshot.item != PowerUp.Kind.NONE else 0.0
	_perceive(delta)
	_read_mines()
	_free_area.clear()
	_mine_ranges.clear()
	for mine: MineInfo in snapshot.mines:
		_mine_ranges[mine.cell] = mine.flame_range
	_danger = danger_map(snapshot.grid, _with_pineapples(_bombs), snapshot.flames, _mine_ranges,
			snapshot.closing)

	var intent := Intent.new()
	if snapshot.frozen_left > 0.0:
		_stuck_time = 0.0
		return intent
	_track_progress(delta)
	if _stuck_time > STUCK_TIME or (_still_time > STILL_TIME and not _path.is_empty()):
		# Bumped into a bomb not noticed yet: it counts from now on.
		if _heading != _cell and _solid_bombs.has(_heading) and not _bombs.has(_heading):
			_blocked_cells[_heading] = BLOCK_TIME
		_drop_goal()
		_think_left = 0.0

	if _threatened():
		if _goal != Goal.ESCAPE or not _path_is_safe(_path, true):
			_plan_escape()
	elif not _path.is_empty() and not _path_is_safe(_path, _goal == Goal.ESCAPE):
		_drop_goal()
	elif _goal == Goal.POWER_UP and not _snap.power_ups.has(_goal_cell):
		_drop_goal()
	elif (_goal == Goal.HUNT or _goal_follows_enemy) and _goal_age > HUNT_GOAL_TIME:
		_drop_goal()
	elif _goal == Goal.ITEM and _snap.item == PowerUp.Kind.NONE:
		_drop_goal()
	elif _goal != Goal.DODGE and _dodge_wait <= 0.0 and _profile.dodge_items \
			and _item_threats().has(_cell):
		if not (_snap.item == PowerUp.Kind.BANANA and _try_banana(intent)):
			_plan_dodge()
	elif _profile.quick_items and _snap.item == PowerUp.Kind.BANANA and _line_shot(_cell):
		_try_banana(intent)
	if intent.use_item:
		return intent

	_follow_path(intent)
	_hold_for_flames(intent)
	if _path.is_empty() and intent.direction == Vector2i.ZERO:
		_on_goal_reached(intent)
	if _path.is_empty() and _goal == Goal.NONE and _think_left <= 0.0 and not intent.drop_bomb \
			and not intent.use_item:
		_think(intent)
		_follow_path(intent)
		_hold_for_flames(intent)
	return intent


func _track_progress(delta: float) -> void:
	if _snap.position.distance_to(_last_position) < 0.5:
		_still_time = 0.0 if _holding else _still_time + delta
	else:
		_still_time = 0.0
		_last_position = _snap.position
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


func _age_timers(delta: float) -> void:
	for timers: Dictionary[Vector2i, float] in [_bad_spots, _blocked_cells]:
		for cell: Vector2i in timers.keys():
			timers[cell] -= delta
			if timers[cell] <= 0.0:
				timers.erase(cell)
	_pending_time -= delta
	if _pending_time <= 0.0:
		_pending_cell = NO_CELL
	_item_wait -= delta
	_dodge_wait -= delta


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


static func pineapple_info(cell: Vector2i, pineapple_range: int, time_left: float) -> BombInfo:
	var info := BombInfo.new()
	info.cell = cell
	info.flame_range = pineapple_range
	info.time_left = maxf(time_left, 0.0)
	info.drift_left = info.time_left
	return info


func _with_pineapples(bombs: Dictionary[Vector2i, BombInfo],
		extra: BombInfo = null) -> Dictionary[Vector2i, BombInfo]:
	if _snap.pineapples.is_empty() and extra == null:
		return bombs
	var result := bombs.duplicate()
	var flying := _snap.pineapples.duplicate()
	if extra != null:
		flying.append(extra)
	for pineapple: BombInfo in flying:
		var old: BombInfo = result.get(pineapple.cell)
		var merged := pineapple_info(pineapple.cell, pineapple.flame_range, pineapple.time_left)
		if old == null:
			result[pineapple.cell] = merged
		elif pineapple.time_left < old.time_left:
			merged.flame_range = maxi(merged.flame_range, old.flame_range)
			result[pineapple.cell] = merged
		elif pineapple.flame_range > old.flame_range:
			# Never write to the shared BombInfo.
			var wider := BombInfo.new()
			wider.id = old.id
			wider.cell = old.cell
			wider.flame_range = pineapple.flame_range
			wider.time_left = old.time_left
			wider.owner_id = old.owner_id
			wider.drift_left = old.drift_left
			result[pineapple.cell] = wider
	return result


static func danger_map(grid: ArenaGrid, bombs: Dictionary[Vector2i, BombInfo],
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
	var current: Array[Vector2i] = [NO_CELL]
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
		var first := NO_CELL
		for key: Vector2i in blow_at:
			if first == NO_CELL or blow_at[key] < blow_at[first]:
				first = key
		var start := blow_at[first]
		var ranges: Dictionary[Vector2i, int] = {}
		var keys: Dictionary[Vector2i, Vector2i] = {}
		for key: Vector2i in blow_at:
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


# When the first danger window of a cell starts (INF if never).
func _burn_start(cell: Vector2i) -> float:
	var first := INF
	for window: Vector2 in _danger.get(cell, _no_windows):
		first = minf(first, window.x)
	return first


func _burning_now(cell: Vector2i) -> bool:
	for window: Vector2 in _danger.get(cell, _no_windows):
		if window.x <= 0.0 and window.y > 0.0:
			return true
	return false


# How long to wait before entering the cell (at time `enter`) so that no danger window
# is crossed; INF when waiting does not help.
func _entry_wait(cell: Vector2i, enter: float) -> float:
	var windows: PackedVector2Array = _danger.get(cell, _no_windows)
	var time := enter
	var moved := true
	while moved:
		moved = false
		for window: Vector2 in windows:
			if time > window.x - _margin and time < window.y + _margin:
				if window.y == INF:
					return INF
				time = window.y + _margin
				moved = true
	if time - enter > MAX_WAIT:
		return INF
	return time - enter


func _in_danger(cell: Vector2i) -> bool:
	return _danger.has(cell)


func _threatened() -> bool:
	return _in_danger(_cell) or not _can_stay(_cell, 0.0)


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


func _step_time(cell: Vector2i, direction: Vector2i) -> float:
	return 0.5 * (_cross_time(cell, direction) + _cross_time(cell + direction, direction))


func _start_time(cell: Vector2i) -> float:
	var offset := ArenaGrid.cell_to_world(cell) - _snap.position
	var cells := (absf(offset.x) + absf(offset.y)) / ArenaGrid.CELL_SIZE
	if cell == _cell:
		return cells / maxf(_snap.speed, 0.1)
	return cells * _step_time(_cell, cell - _cell)


func _path_is_safe(path: Array[Vector2i], escaping: bool) -> bool:
	if path.is_empty():
		return _can_stay(_cell, 0.0)
	var cells: Array[Vector2i] = path.duplicate()
	if cells[0] != _cell:
		cells.push_front(_cell)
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
		var wait := _entry_wait(cells[index + 1], leave)
		if wait == INF:
			return false
		leave += wait
		next_arrive += wait
		if not _cell_ok(cell, enter, leave, escaping):
			return false
		enter = leave
		arrive = next_arrive
	return true


func _lead_time(cell: Vector2i) -> float:
	var offset := ArenaGrid.cell_to_world(cell) - _snap.position
	return (absf(offset.x) + absf(offset.y)) / _speed_px


func _cell_ok(cell: Vector2i, enter: float, leave: float, escaping: bool) -> bool:
	var windows: PackedVector2Array = _danger.get(cell, _no_windows)
	for window: Vector2 in windows:
		if enter >= window.y + _margin:
			continue
		# A cell that only closes later can be crossed before its block lands.
		var crossable := escaping or window.x >= _closing_time(cell) - 0.001
		if not crossable or leave == INF or leave > window.x - _margin:
			return false
	return true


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
	return _snap.grid.is_solid(cell) or _bombs.has(cell) or _mine_cells.has(cell) \
			or _blocked_cells.has(cell)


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
		for direction: Vector2i in DIRECTIONS:
			var next := current + direction
			if done.has(next) or _is_blocked(next):
				continue
			var step := _step_time(current, direction)
			var time := _start_time(next) if current == _cell else arrive[current] + step
			var leave := maxf(time - 0.5 * step, 0.0)
			# Wait on this cell while a flame burns out on the next one.
			var wait := _entry_wait(next, leave)
			if wait == INF:
				continue
			leave += wait
			time += wait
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


static func _path_to(parents: Dictionary[Vector2i, Vector2i], target: Vector2i) -> Array[Vector2i]:
	var path: Array[Vector2i] = [target]
	while parents[path[0]] != path[0]:
		path.push_front(parents[path[0]])
	return path


func _drop_goal() -> void:
	_goal = Goal.NONE
	_goal_cell = NO_CELL
	_goal_follows_enemy = false
	_path.clear()
	_stuck_time = 0.0
	_still_time = 0.0
	_progress_cell = NO_CELL
	_correcting = Vector2i.ZERO


func _set_goal(kind: Goal, path: Array[Vector2i]) -> void:
	_goal = kind
	_goal_cell = path.back()
	_goal_age = 0.0
	_goal_follows_enemy = false
	_path = path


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
		parents = _search_free(true)
		for cell: Vector2i in parents:
			var start := _burn_start(cell)
			var best_start := _burn_start(best) if best != NO_CELL else -INF
			if best == NO_CELL or start > best_start:
				best = cell
	_set_goal(Goal.ESCAPE, _path_to(parents, best))


func _best_stay(reach: Reach) -> Vector2i:
	var best := NO_CELL
	var best_cost := INF
	for cell: Vector2i in reach.parents:
		if not _can_stay(cell, reach.enters[cell]):
			continue
		var cost := reach.enters[cell]
		if _snap.grid.is_water(cell):
			cost += _profile.water_penalty
		if _mine_zone.has(cell):
			cost += MINE_ZONE_PENALTY
		cost += maxf(CLOSING_SOON - _closing_time(cell), 0.0)
		if cost < best_cost:
			best = cell
			best_cost = cost
	return best


func _search_free(avoid_flames := false) -> Dictionary[Vector2i, Vector2i]:
	var parents: Dictionary[Vector2i, Vector2i] = {_cell: _cell}
	var queue: Array[Vector2i] = [_cell]
	var head := 0
	while head < queue.size():
		var current := queue[head]
		head += 1
		for direction: Vector2i in DIRECTIONS:
			var next := current + direction
			if not parents.has(next) and not _is_blocked(next) \
					and not (avoid_flames and _burning_now(next)):
				parents[next] = current
				queue.append(next)
	return parents


func _think(intent: Intent) -> void:
	_think_left = _rng.randf_range(_profile.think_min, _profile.think_max)
	if _snap.can_push and _try_push(intent):
		return
	if not _snap.confused and _use_item_now(intent):
		return
	if _can_bomb() and _enemy_in_line(_cell):
		var chance := maxf(_profile.hunt_bomb_chance, _hunt_chance())
		if _try_drop(intent, true) or (_rng.randf() < chance and _try_drop(intent)):
			return
	var reach := _search(false)
	var depths := reach.depths
	var reachable: Array[Vector2i] = []
	for cell: Vector2i in reach.parents:
		if _can_stay(cell, reach.enters[cell]):
			reachable.append(cell)
	if _snap.hurry and _take_shelter(intent, reachable, reach):
		return

	# 1. A near power-up (confused: only next door).
	var power_up_reach := 1 if _snap.confused else _profile.power_up_reach
	var best := NO_CELL
	for cell: Vector2i in reachable:
		if _snap.power_ups.has(cell) and depths[cell] <= power_up_reach:
			if best == NO_CELL or depths[cell] < depths[best]:
				best = cell
	if best != NO_CELL:
		_set_goal(Goal.POWER_UP, _path_to(reach.parents, best))
		return
	if _snap.confused:
		return
	if _mine_zone.has(_cell) and _leave_mine_zone(reachable, reach):
		return
	if _snap.item != PowerUp.Kind.NONE:
		_think_item(intent, reachable, reach)
		return
	if not _can_bomb():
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
		if _mine_zone.has(cell):
			score -= BRICK_VALUE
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


# Sudden death: head for the cells that close last, then play on among them.
func _take_shelter(intent: Intent, reachable: Array[Vector2i], reach: Reach) -> bool:
	var best := NO_CELL
	for cell: Vector2i in reachable:
		if best == NO_CELL or _closing_time(cell) > _closing_time(best) \
				or (_closing_time(cell) == _closing_time(best) and reach.depths[cell] < reach.depths[best]):
			best = cell
	if best == NO_CELL:
		return false
	var latest := -INF
	for cell: Vector2i in _snap.closing:
		latest = maxf(latest, _snap.closing[cell])
	if _closing_time(best) < latest - CUT_OFF_TIME and not _snap.confused:
		# Cut off: an item in hand keeps the bomb button busy, so use it up first.
		if _snap.item != PowerUp.Kind.NONE and _dump_item(intent):
			return true
		var dig := _dig_spot(reachable, reach.depths) if _can_bomb() else NO_CELL
		if dig != NO_CELL:
			_set_goal(Goal.BRICK, _path_to(reach.parents, dig))
			return true
	var floor_time := _closing_time(best) - SHELTER_SLACK
	if _closing_time(_cell) < floor_time:
		_set_goal(Goal.WANDER, _path_to(reach.parents, best))
		return true
	for index: int in range(reachable.size() - 1, -1, -1):
		if _closing_time(reachable[index]) < floor_time:
			reachable.remove_at(index)
	return false


# A spot whose bomb opens bricks toward cells that close later.
func _dig_spot(reachable: Array[Vector2i], depths: Dictionary[Vector2i, int]) -> Vector2i:
	var best := NO_CELL
	var best_gain := 0.0
	for cell: Vector2i in reachable:
		if _bombs.has(cell) or _bad_spots.has(cell) or _snap.grid.is_water(cell):
			continue
		for direction: Vector2i in DIRECTIONS:
			for step: int in range(1, _snap.flame_range + 1):
				var target := cell + direction * step
				var kind := _snap.grid.get_cell(target)
				if kind == ArenaGrid.Cell.BRICK:
					var gain := _closing_time(target) - _closing_time(cell) - depths[cell] * Tuning.CLOSE_INTERVAL
					if gain > best_gain:
						best = cell
						best_gain = gain
				if kind != ArenaGrid.Cell.FLOOR:
					break
	return best


func _closing_time(cell: Vector2i) -> float:
	return _snap.closing.get(cell, INF)


func _can_bomb() -> bool:
	return _snap.bombs_left > 0 and _snap.item == PowerUp.Kind.NONE and not _snap.confused


func _hunt_chance() -> float:
	return minf(_profile.hunt_chance + _profile.hunt_growth * _age, _profile.hunt_max)


func _hunt_spot(reachable: Array[Vector2i], depths: Dictionary[Vector2i, int]) -> Vector2i:
	var best := NO_CELL
	for cell: Vector2i in reachable:
		if cell == _cell or _bad_spots.has(cell) or _snap.grid.is_water(cell) \
				or not _enemy_in_line(cell):
			continue
		if best == NO_CELL or depths[cell] < depths[best]:
			best = cell
	return best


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
	var outside: Array[Vector2i] = []
	for cell: Vector2i in options:
		if not _mine_zone.has(cell):
			outside.append(cell)
	if not outside.is_empty():
		options = outside
	if options.is_empty():
		return
	_set_goal(Goal.WANDER, _path_to(reach.parents, options[_rng.randi_range(0, options.size() - 1)]))


func _on_goal_reached(intent: Intent) -> void:
	var kind := _goal
	if kind == Goal.NONE:
		return
	_drop_goal()
	_think_left = _rng.randf_range(_profile.think_min, _profile.think_max)
	if kind == Goal.BRICK and _spot_value(_cell) > 0.0 and _can_bomb():
		if not _try_drop(intent):
			_bad_spots[_cell] = BAD_SPOT_TIME
	elif kind == Goal.HUNT and _can_bomb() and _enemy_in_line(_cell):
		if not _try_drop(intent, true) and not _try_drop(intent):
			_bad_spots[_cell] = BAD_SPOT_TIME
	elif kind == Goal.ITEM and not _use_item_at_spot(intent):
		_bad_spots[_cell] = BAD_SPOT_TIME


func _try_drop(intent: Intent, only_trap := false) -> bool:
	if _bombs.has(_cell) or not _can_bomb() or _in_danger(_cell):
		return false
	var mine := BombInfo.new()
	mine.cell = _cell
	mine.flame_range = _snap.flame_range
	mine.time_left = Tuning.BOMB_FUSE
	mine.owner_id = _snap.me_id
	mine.drift_left = 0.0
	var saved := _danger
	# Asking again from the same cell in the same update (trap, then plain) reuses the map.
	if _drop_cell != _cell:
		var with_mine: Dictionary[Vector2i, BombInfo] = _bombs.duplicate()
		with_mine[_cell] = mine
		_drop_danger = danger_map(_snap.grid, _with_pineapples(with_mine), _snap.flames,
				_mine_ranges, _snap.closing)
		_drop_cell = _cell
	_danger = _drop_danger
	var had_solid := _solid_bombs.has(_cell)
	_solid_bombs[_cell] = true
	var reach := _search(true)
	var best := _best_stay(reach)
	if best == NO_CELL and _rng.randf() < _profile.risky_bomb_chance:
		_margin = 0.0
		reach = _search(true)
		best = _best_stay(reach)
		_margin = _profile.safety_margin
	var dropped := best != NO_CELL
	if dropped and only_trap:
		_bombs[_cell] = mine
		dropped = _traps_enemy()
		_bombs.erase(_cell)
	if not dropped:
		_danger = saved
		if not had_solid:
			_solid_bombs.erase(_cell)
		return false
	intent.drop_bomb = true
	_pending_cell = _cell
	_pending_range = _snap.flame_range
	_pending_time = PENDING_BOMB_TIME
	_bombs[_cell] = mine
	_set_goal(Goal.ESCAPE, _path_to(reach.parents, best))
	return true


func _traps_enemy() -> bool:
	for position: Vector2 in _snap.enemies:
		if not _has_escape_from(ArenaGrid.world_to_cell(position)):
			return true
	return false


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


func _read_mines() -> void:
	_mine_cells.clear()
	_mine_zone.clear()
	if _snap.mines.is_empty():
		return
	var ranges: Dictionary[Vector2i, int] = {}
	var cells: Array[Vector2i] = []
	for mine: MineInfo in _snap.mines:
		ranges[mine.cell] = mine.flame_range
		cells.append(mine.cell)
		if mine.cell != _cell or mine.armed:
			_mine_cells[mine.cell] = true
	for cell: Vector2i in Explosion.compute(_snap.grid, ranges, cells, [], false).links:
		_mine_zone[cell] = true


func _free_cells() -> Dictionary[Vector2i, Vector2i]:
	if _free_area.is_empty():
		_free_area = _search_free()
	return _free_area


func _use_item_now(intent: Intent) -> bool:
	match _snap.item:
		PowerUp.Kind.BANANA:
			return _try_banana(intent)
		PowerUp.Kind.HAMMER:
			return _try_hammer(intent)
		PowerUp.Kind.PINEAPPLE:
			return _try_pineapple(intent)
	return false


func _use_item_at_spot(intent: Intent) -> bool:
	if _snap.item == PowerUp.Kind.MINE:
		return _try_mine(intent)
	return _use_item_now(intent)


func _think_item(intent: Intent, reachable: Array[Vector2i], reach: Reach) -> void:
	var spot := NO_CELL
	match _snap.item:
		PowerUp.Kind.BANANA:
			spot = _banana_spot(reachable, reach.depths)
		PowerUp.Kind.HAMMER:
			spot = _hammer_spot(reachable, reach.depths)
		PowerUp.Kind.MINE:
			spot = _mine_spot(reachable, reach.depths)
		PowerUp.Kind.PINEAPPLE:
			spot = _pineapple_spot(reachable, reach.depths)
	if spot != NO_CELL:
		var follows := _goal_follows_enemy
		_set_goal(Goal.ITEM, _path_to(reach.parents, spot))
		_goal_follows_enemy = follows
		return
	if _item_held >= _profile.item_patience and _dump_item(intent):
		return
	_wander(reachable, reach)


func _use(intent: Intent, direction: Vector2i, sure := false) -> bool:
	if _item_wait > 0.0 or (not sure and _rng.randf() >= _profile.item_use_chance):
		return false
	intent.use_item = true
	intent.face = direction
	intent.direction = Vector2i.ZERO
	intent.max_distance = 0.0
	_drop_goal()
	_item_wait = ITEM_WAIT
	return true


func _safe_to_freeze() -> bool:
	return not _snap.grid.is_water(_cell) and not _danger.has(_cell) and _can_stay(_cell, 0.0)


func _enemy_cells() -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for position: Vector2 in _snap.enemies:
		cells.append(ArenaGrid.world_to_cell(position))
	return cells


func _try_banana(intent: Intent) -> bool:
	if _snap.item != PowerUp.Kind.BANANA or not _safe_to_freeze():
		return false
	var direction := _banana_direction()
	if direction == Vector2i.ZERO and _rng.randf() < _profile.banana_miss_chance:
		direction = _near_miss_direction()
	return direction != Vector2i.ZERO and _use(intent, direction)


func _banana_direction() -> Vector2i:
	var players: Dictionary[int, Vector2] = {}
	for index: int in _snap.enemies.size():
		players[index + 1] = _snap.enemies[index]
	var start := Items.peel_start(_cell)
	var reach := _profile.banana_range * ArenaGrid.CELL_SIZE
	for direction: Vector2i in DIRECTIONS:
		var roughly_ahead := false
		for position: Vector2 in _snap.enemies:
			var offset := position - start
			var along := offset.dot(Vector2(direction))
			var across := absf(offset.dot(Vector2(direction.y, direction.x)))
			roughly_ahead = roughly_ahead or (along >= 0.0 and along <= reach + ArenaGrid.CELL_SIZE \
					and across < ArenaGrid.CELL_SIZE)
		if roughly_ahead and Items.trace_peel(_snap.grid, start, direction, reach, _solid_bombs,
				players, _cell).victim != 0:
			return direction
	return Vector2i.ZERO


func _near_miss_direction() -> Vector2i:
	for enemy: Vector2i in _enemy_cells():
		var offset := enemy - _cell
		if absi(offset.y) == 1 and absi(offset.x) >= 1 and absi(offset.x) <= _profile.banana_range:
			return Vector2i(signi(offset.x), 0)
		if absi(offset.x) == 1 and absi(offset.y) >= 1 and absi(offset.y) <= _profile.banana_range:
			return Vector2i(0, signi(offset.y))
	return Vector2i.ZERO


func _line_shot(from: Vector2i) -> bool:
	for enemy: Vector2i in _enemy_cells():
		var offset := enemy - from
		if (offset.x != 0 and offset.y != 0) or offset == Vector2i.ZERO:
			continue
		var distance := absi(offset.x) + absi(offset.y)
		if distance > _profile.banana_range:
			continue
		var direction := offset / distance
		var clear := true
		for step: int in range(1, distance):
			var cell := from + direction * step
			if _snap.grid.is_solid(cell) or _solid_bombs.has(cell):
				clear = false
				break
		if clear:
			return true
	return false


func _banana_spot(reachable: Array[Vector2i], depths: Dictionary[Vector2i, int]) -> Vector2i:
	var best := NO_CELL
	for cell: Vector2i in reachable:
		if depths[cell] > _profile.hunt_reach or _bad_spots.has(cell) or _snap.grid.is_water(cell) \
				or _danger.has(cell) or not _line_shot(cell):
			continue
		if best == NO_CELL or depths[cell] < depths[best]:
			best = cell
	_goal_follows_enemy = true
	return best


func _try_hammer(intent: Intent) -> bool:
	if _snap.item != PowerUp.Kind.HAMMER or not _safe_to_freeze():
		return false
	var enemies := _enemy_cells()
	for direction: Vector2i in DIRECTIONS:
		if enemies.has(Items.hammer_target(_cell, direction)) \
				and not _solid_bombs.has(Items.hammer_target(_cell, direction)):
			return _use(intent, direction)
	for direction: Vector2i in DIRECTIONS:
		if _smash_worth(Items.hammer_target(_cell, direction), direction):
			return _use(intent, direction)
	return false


func _smash_worth(target: Vector2i, direction: Vector2i) -> bool:
	if _solid_bombs.has(target):
		return false
	match _snap.grid.get_cell(target):
		ArenaGrid.Cell.BRICK:
			return true
		ArenaGrid.Cell.TREE:
			return true
		ArenaGrid.Cell.ROCK:
			var behind := target + direction
			if _snap.power_ups.has(behind) or _snap.grid.get_cell(behind) == ArenaGrid.Cell.TREE:
				return true
			return ArenaGrid.is_inside(behind) and _snap.grid.get_cell(behind) == ArenaGrid.Cell.FLOOR \
					and not _free_cells().has(behind)
	return false


func _hammer_spot(reachable: Array[Vector2i], depths: Dictionary[Vector2i, int]) -> Vector2i:
	var enemies := _enemy_cells()
	var best := NO_CELL
	var best_score := -INF
	var best_follows := false
	for cell: Vector2i in reachable:
		if depths[cell] > BRICK_REACH or _bad_spots.has(cell) or _snap.grid.is_water(cell) \
				or _danger.has(cell):
			continue
		var value := 0.0
		var follows := false
		for direction: Vector2i in DIRECTIONS:
			var target := cell + direction
			if _profile.hammer_hunt and enemies.has(target) and not _solid_bombs.has(target) and depths[cell] <= _profile.hunt_reach:
				value = 6.0
				follows = true
			elif _smash_worth(target, direction):
				var worth := BRICK_VALUE if _snap.grid.get_cell(target) == ArenaGrid.Cell.BRICK else 2.0
				value = maxf(value, worth)
		if value <= 0.0:
			continue
		var score := value - depths[cell] * 0.7 + _rng.randf_range(0.0, 1.5)
		if score > best_score:
			best_score = score
			best = cell
			best_follows = follows
	_goal_follows_enemy = best_follows
	return best


func _try_mine(intent: Intent) -> bool:
	if _snap.item != PowerUp.Kind.MINE or not _can_bury(_cell) or not _leaves_room(_cell):
		return false
	return _use(intent, Vector2i.ZERO, true)


func _can_bury(cell: Vector2i) -> bool:
	var mines: Dictionary[Vector2i, bool] = {}
	for mine: MineInfo in _snap.mines:
		mines[mine.cell] = true
	return Items.can_bury(_snap.grid, cell, _solid_bombs, mines, _snap.flames)


func _leaves_room(cell: Vector2i) -> bool:
	var needed := mini(MINE_ROOM, _free_cells().size() - 1)
	if needed <= 0:
		return false
	var seen: Dictionary[Vector2i, bool] = {cell: true}
	var queue: Array[Vector2i] = [cell]
	var head := 0
	while head < queue.size():
		var current := queue[head]
		head += 1
		for direction: Vector2i in DIRECTIONS:
			var next := current + direction
			if seen.has(next) or _is_blocked(next) or _mine_zone.has(next):
				continue
			seen[next] = true
			queue.append(next)
			if seen.size() > needed:
				return true
	return false


func _mine_spot(reachable: Array[Vector2i], depths: Dictionary[Vector2i, int]) -> Vector2i:
	var enemies := _enemy_cells()
	var best := NO_CELL
	var best_score := -INF
	for cell: Vector2i in reachable:
		if depths[cell] > _profile.mine_reach or _bad_spots.has(cell) or _mine_zone.has(cell) \
				or _danger.has(cell) or not _can_bury(cell):
			continue
		var score := _rng.randf_range(0.0, 1.0) - depths[cell] * 0.3
		if _profile.careful_mines:
			score += _mine_value(cell, enemies)
		if score > best_score and _leaves_room(cell):
			best_score = score
			best = cell
	return best


func _mine_value(cell: Vector2i, enemies: Array[Vector2i]) -> float:
	var value := 0.0
	var open: Array[Vector2i] = []
	for direction: Vector2i in DIRECTIONS:
		if not _snap.grid.is_solid(cell + direction):
			open.append(direction)
		if _snap.power_ups.has(cell + direction):
			value += 2.5
	if open.size() == 2 and open[0] == -open[1]:
		value += 2.0
	if _snap.power_ups.has(cell):
		value += 3.0
	for enemy: Vector2i in enemies:
		var distance := absi(enemy.x - cell.x) + absi(enemy.y - cell.y)
		value += maxf(6 - distance, 0) * 0.4
	return value


func _dump_item(intent: Intent) -> bool:
	match _snap.item:
		PowerUp.Kind.MINE:
			return _can_bury(_cell) and _leaves_room(_cell) and _use(intent, Vector2i.ZERO, true)
		PowerUp.Kind.PINEAPPLE:
			return _try_pineapple(intent, true)
		PowerUp.Kind.BANANA, PowerUp.Kind.HAMMER:
			if not _safe_to_freeze():
				return false
			var best := Vector2i.ZERO
			var best_room := -1
			for direction: Vector2i in DIRECTIONS:
				var front := _cell + direction
				if _snap.item == PowerUp.Kind.HAMMER and (_solid_bombs.has(front) or _mine_cells.has(front)):
					continue
				var room := 0
				while room < ArenaGrid.WIDTH and not _is_blocked(_cell + direction * (room + 1)):
					room += 1
				if _snap.item == PowerUp.Kind.HAMMER and _smash_worth(_cell + direction, direction):
					room = ArenaGrid.WIDTH + 1
				if room > best_room:
					best_room = room
					best = direction
			return best != Vector2i.ZERO and _use(intent, best, true)
	return false


func _try_pineapple(intent: Intent, dump := false) -> bool:
	if _snap.item != PowerUp.Kind.PINEAPPLE or not _safe_to_freeze():
		return false
	var best := Vector2i.ZERO
	var best_value := PINEAPPLE_MIN_VALUE - 0.01
	var safe: Array[Vector2i] = []
	for direction: Vector2i in DIRECTIONS:
		var landing := Items.pineapple_landing(_snap.grid, _cell, direction)
		if not _pineapple_safe(landing):
			continue
		safe.append(direction)
		var value := _pineapple_value(landing, _enemy_cells())
		if value > best_value:
			best_value = value
			best = direction
	if best != Vector2i.ZERO:
		return _use(intent, best, dump)
	var at_random := dump or _rng.randf() < _profile.random_throw_chance
	if safe.is_empty() or not at_random:
		return false
	return _use(intent, safe[_rng.randi_range(0, safe.size() - 1)], true)


func _pineapple_safe(landing: Vector2i) -> bool:
	var throw := pineapple_info(landing, _snap.flame_range, Tuning.PINEAPPLE_FLIGHT)
	var danger := danger_map(_snap.grid, _with_pineapples(_bombs, throw), _snap.flames, _mine_ranges,
			_snap.closing)
	return not danger.has(_cell)


func _pineapple_value(landing: Vector2i, enemies: Array[Vector2i]) -> float:
	var ranges: Dictionary[Vector2i, int] = {landing: _snap.flame_range}
	var blast := Explosion.compute(_snap.grid, ranges, [landing], [], false)
	var value := BRICK_VALUE * blast.destroyed_bricks.size() + _profile.tree_value * blast.hit_trees.size()
	for enemy: Vector2i in enemies:
		if blast.has_flame(enemy):
			value += PINEAPPLE_ENEMY_VALUE
	for cell: Vector2i in _snap.power_ups:
		if blast.has_flame(cell):
			value -= 1.0
	return value


func _pineapple_spot(reachable: Array[Vector2i], depths: Dictionary[Vector2i, int]) -> Vector2i:
	var enemies := _enemy_cells()
	var best := NO_CELL
	var best_score := -INF
	var best_follows := false
	for cell: Vector2i in reachable:
		if depths[cell] > PINEAPPLE_REACH or _bad_spots.has(cell) or _snap.grid.is_water(cell) \
				or _danger.has(cell):
			continue
		var value := 0.0
		var follows := false
		for direction: Vector2i in DIRECTIONS:
			var landing := Items.pineapple_landing(_snap.grid, cell, direction)
			var ranges: Dictionary[Vector2i, int] = {landing: _snap.flame_range}
			if Explosion.compute(_snap.grid, ranges, [landing], [], false).has_flame(cell):
				continue
			var with_enemies := _pineapple_value(landing, enemies)
			if with_enemies > value:
				value = with_enemies
				follows = with_enemies > _pineapple_value(landing, [] as Array[Vector2i])
		if value < PINEAPPLE_MIN_VALUE:
			continue
		var score := value - depths[cell] * 0.7 + _rng.randf_range(0.0, 1.5)
		if score > best_score:
			best_score = score
			best = cell
			best_follows = follows
	_goal_follows_enemy = best_follows
	return best


func _leave_mine_zone(reachable: Array[Vector2i], reach: Reach) -> bool:
	var best := NO_CELL
	for cell: Vector2i in reachable:
		if _mine_zone.has(cell):
			continue
		if best == NO_CELL or reach.enters[cell] < reach.enters[best]:
			best = cell
	if best == NO_CELL:
		return false
	_set_goal(Goal.WANDER, _path_to(reach.parents, best))
	return true


func _item_threats() -> Dictionary[Vector2i, bool]:
	var cells: Dictionary[Vector2i, bool] = {}
	for enemy: EnemyInfo in _snap.enemy_details:
		var from := ArenaGrid.world_to_cell(enemy.position)
		if enemy.item == PowerUp.Kind.HAMMER:
			cells[Items.hammer_target(from, enemy.facing)] = true
		elif enemy.item == PowerUp.Kind.BANANA:
			for step: int in range(1, ArenaGrid.WIDTH):
				var cell := from + enemy.facing * step
				if _snap.grid.is_solid(cell) or _solid_bombs.has(cell):
					break
				cells[cell] = true
	return cells


func _plan_dodge() -> void:
	var threats := _item_threats()
	var reach := _search(false)
	var best := NO_CELL
	for cell: Vector2i in reach.parents:
		if threats.has(cell) or not _can_stay(cell, reach.enters[cell]):
			continue
		if best == NO_CELL or reach.enters[cell] < reach.enters[best]:
			best = cell
	if best == NO_CELL:
		_dodge_wait = DODGE_WAIT
		return
	_set_goal(Goal.DODGE, _path_to(reach.parents, best))


func _follow_path(intent: Intent) -> void:
	intent.direction = Vector2i.ZERO
	intent.max_distance = 0.0
	_heading = NO_CELL
	var flow := _snap.grid.flow(_cell)
	var drift := Vector2(flow) * Conveyor.SPEED_PIXELS * _delta
	var arrive := ARRIVE + 2.0 * drift.length()
	# On water the current pushes the bot off its lane every frame: some offset along
	# the flow is accepted, so it does not turn back and forth.
	var tolerance := Vector2(arrive, arrive)
	if flow != Vector2i.ZERO:
		tolerance[0 if flow.x != 0 else 1] = WATER_SLACK
	else:
		_correcting = Vector2i.ZERO
	while not _path.is_empty():
		var target := ArenaGrid.cell_to_world(_path[0])
		var offset := target - _snap.position
		var passing := _path.size() >= 2 and absf(offset.x) < tolerance.x and absf(offset.y) < tolerance.y
		if absf(offset.x) + absf(offset.y) < arrive or passing:
			_path.pop_front()
			_correcting = Vector2i.ZERO
			continue
		# Already on the way to the next cell, in line: skip back-stepping.
		if _path.size() >= 2 and _between(_snap.position, target, ArenaGrid.cell_to_world(_path[1])):
			_path.pop_front()
			continue
		offset -= drift
		var direction := Vector2i.ZERO
		if _correcting != Vector2i.ZERO:
			var axis := 0 if _correcting.x != 0 else 1
			if offset[axis] * _correcting[axis] > ARRIVE:
				direction = _correcting
			else:
				_correcting = Vector2i.ZERO
		if direction == Vector2i.ZERO:
			var x_move := Vector2i(int(signf(offset.x)), 0)
			var y_move := Vector2i(0, int(signf(offset.y)))
			var need_x := absf(offset.x) >= tolerance.x
			var need_y := absf(offset.y) >= tolerance.y
			if need_x and need_y:
				# Off the lane: centre on the short axis first (always free inside a cell).
				direction = y_move if absf(offset.y) <= absf(offset.x) else x_move
				if flow != Vector2i.ZERO:
					_correcting = direction
			elif need_x:
				direction = x_move
			elif need_y:
				direction = y_move
			else:
				return
		var move_axis := 0 if direction.x != 0 else 1
		intent.direction = direction
		_heading = _path[0]
		intent.max_distance = absf(offset[move_axis])
		return


# Stand still on a safe cell while the cell ahead burns out.
func _hold_for_flames(intent: Intent) -> void:
	_holding = false
	if intent.direction == Vector2i.ZERO or _heading == NO_CELL or _heading - _cell != intent.direction:
		return
	var axis := 0 if intent.direction.x != 0 else 1
	var edge := ArenaGrid.cell_to_world(_cell)[axis] + intent.direction[axis] * 0.5 * ArenaGrid.CELL_SIZE
	var enter := maxf((edge - _snap.position[axis]) * intent.direction[axis], 0.0) / _speed_px
	var wait := _entry_wait(_heading, enter)
	if wait > 0.0 and wait < INF:
		intent.direction = Vector2i.ZERO
		intent.max_distance = 0.0
		_heading = NO_CELL
		_holding = true


static func _between(point: Vector2, from: Vector2, to: Vector2) -> bool:
	if absf(from.x - to.x) < ARRIVE:
		return absf(point.x - from.x) < ARRIVE and (point.y - from.y) * (to.y - point.y) > 0.0
	if absf(from.y - to.y) < ARRIVE:
		return absf(point.y - from.y) < ARRIVE and (point.x - from.x) * (to.x - point.x) > 0.0
	return false
