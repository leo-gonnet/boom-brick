class_name BotAir
extends RefCounted
## Reef air for BotBrain. A friend of the brain like BotItems: it reads and writes the brain's private state,
## bound only during update().

## Close enough to full to stop topping up and get back to play.
const FULL_SLACK := 0.2
const STAY_SLACK := 1.0
## Out of options, a vent reached this long before drowning still beats none.
const LAST_GASP := 0.3
const MAX_STAY := Tuning.AIR_REFILL_TIME + STAY_SLACK
const HANDY_TIME := 1.5
const HANDY_AIR := 3.0
## Air drains while the bot walks away from the vent: spare time shrinks up to twice as fast as the clock.
const SPARE_SHRINK := 2.0


class Vent:
	extends RefCounted
	var cell := Vector2i.ZERO
	var opens_in := 0.0
	var closes_in := 0.0


var brain: BotBrain

var _check_left := 0.0
var _stay := 0.0
var _spare := -INF
var _spare_at := 0.0
## Steps from each cell to the nearest vent through bricks, filled only while bricks wall off every vent.
var _dig_steps: Dictionary[Vector2i, int] = {}


## Sudden death fills every lung: air that lasts until then (a gasp included) is as good as endless.
static func planned_air(air: float, time_to_sudden_death: float) -> float:
	return INF if air + Tuning.GASP_TIME - LAST_GASP > time_to_sudden_death else air


func update(delta: float) -> void:
	_check_left -= delta
	if brain._snap.air == INF:
		return
	var on_vent := brain._goal == BotBrain.Goal.AIR and brain._cell == brain._goal_cell and is_vent(brain._cell)
	if _check_left > 0.0 or on_vent:
		return
	_check_left = brain._profile.air_check
	if brain._goal == BotBrain.Goal.AIR:
		brain._drop_goal()
	elif _surely_spare(brain._profile.air_top_up):
		return
	_plan(brain._profile.air_top_up)


func top_up() -> bool:
	if brain._snap.air == INF or brain._snap.air >= Tuning.AIR_MAX - FULL_SLACK \
			or _surely_spare(brain._profile.air_top_up):
		return false
	return _plan(brain._profile.air_top_up)


func _surely_spare(spare: float) -> bool:
	return _spare - SPARE_SHRINK * (brain._age - _spare_at) > spare


## True when the bot is busy with its air.
func _plan(spare: float) -> bool:
	var reach := brain._search(true)
	_dig_steps.clear()
	if not _walks_to_a_vent(reach) and not _steps_to_air().has(brain._cell):
		_dig_steps = _steps_to_air(true)
	if not _dig_steps.is_empty():
		# No spare air to trust: update() re-plans at every check until the bot breaks through.
		_spare = -INF
		return false
	var best := _best_vent(reach)
	if best == BotBrain.NO_CELL:
		if _waits_for_the_next_pair():
			return false
		best = _closest_to_air(reach)
		if best != brain._cell:
			_go(reach, best)
		return true
	var handy := spare > 0.0 and _arrival(reach, best) <= HANDY_TIME and brain._snap.air <= Tuning.AIR_MAX - HANDY_AIR
	if _spare > spare and not handy:
		return false
	_go(reach, best)
	return true


func _go(reach: BotBrain.Reach, vent: Vector2i) -> void:
	brain._set_goal(BotBrain.Goal.AIR, BotBrain._path_to(reach.parents, vent))
	_stay = 0.0
	_check_left = brain._profile.air_check


## `reach`: the escape search with the bomb it is about to drop.
func allows_bomb(reach: BotBrain.Reach) -> bool:
	if brain._snap.air == INF or is_walled_in():
		return true
	if _best_vent(reach) != BotBrain.NO_CELL:
		return _spare > 0.0
	return _waits_for_the_next_pair()


## Bots see a vent only from its warning on, like players. While the next pair is not showing yet, the bot plays on,
## as long as its air would not run low within a bomb's fuse.
func _waits_for_the_next_pair() -> bool:
	if Oxygen.is_low(brain._snap.air - Tuning.BOMB_FUSE):
		return false
	for vent: Vent in brain._snap.vents:
		if not _shown(vent):
			return true
	return false


func keeps_breathing() -> bool:
	var vent := _vent_at(brain._cell)
	if vent == null or brain._cell != brain._goal_cell or brain._solid_bombs.has(brain._cell) or _stay > MAX_STAY \
			or vent.closes_in <= 0.0:
		return false
	if vent.opens_in <= 0.0 and brain._snap.air >= Tuning.AIR_MAX - FULL_SLACK:
		return false
	if vent.opens_in >= brain._snap.air + Tuning.GASP_TIME - LAST_GASP:
		return false
	if vent.opens_in <= 0.0:
		_stay += brain._delta
	return true


## Leaves the time to spare in `_spare`.
func _best_vent(reach: BotBrain.Reach) -> Vector2i:
	_spare_at = brain._age
	var best := _best_in_time(reach, brain._profile.air_margin, Tuning.AIR_REFILL_TIME)
	if best == BotBrain.NO_CELL and Oxygen.is_low(brain._snap.air):
		best = _best_in_time(reach, LAST_GASP - Tuning.GASP_TIME, 0.0)
		_spare = minf(_spare, 0.0)
	return best


func _best_in_time(reach: BotBrain.Reach, margin: float, refill: float) -> Vector2i:
	var air := brain._snap.air
	var best := BotBrain.NO_CELL
	_spare = -INF
	for vent: Vent in brain._snap.vents:
		if not _shown(vent) or not reach.parents.has(vent.cell) or brain._solid_bombs.has(vent.cell) \
				or not brain._can_stay(vent.cell, reach.enters[vent.cell]):
			continue
		var deadline := minf(air - margin, vent.closes_in - refill)
		var arrive := _arrival(reach, vent.cell)
		if vent.opens_in > deadline or arrive > deadline:
			continue
		var spare := deadline - arrive
		if spare > _spare:
			best = vent.cell
			_spare = spare
	return best


func is_walled_in() -> bool:
	return not _dig_steps.is_empty()


## Walled in by bricks, air comes first: bombs the brick spot closest to a vent, or waits by it while its bombs are
## out. True when it has a goal.
func digs(reachable: Array[Vector2i], reach: BotBrain.Reach) -> bool:
	if not is_walled_in() or brain._snap.item != PowerUp.Kind.NONE:
		return false
	var can_bomb := brain._can_bomb()
	var best := BotBrain.NO_CELL
	for cell: Vector2i in reachable:
		if not _dig_steps.has(cell) or (can_bomb and not brain._is_brick_spot(cell, reach.depths)):
			continue
		if best == BotBrain.NO_CELL or _dig_steps[cell] < _dig_steps[best] \
				or (_dig_steps[cell] == _dig_steps[best] and reach.depths[cell] < reach.depths[best]):
			best = cell
	if best == BotBrain.NO_CELL:
		return false
	var goal := BotBrain.Goal.BRICK if can_bomb else BotBrain.Goal.WANDER
	brain._set_goal(goal, BotBrain._path_to(reach.parents, best))
	return true


func _walks_to_a_vent(reach: BotBrain.Reach) -> bool:
	return brain._snap.vents.any(func(vent: Vent) -> bool: return _shown(vent) and reach.parents.has(vent.cell))


## Steps from each cell to the nearest usable vent; `through_bricks` counts a brick as one more step.
func _steps_to_air(through_bricks := false) -> Dictionary[Vector2i, int]:
	var steps: Dictionary[Vector2i, int] = {}
	var queue: Array[Vector2i] = []
	for vent: Vent in brain._snap.vents:
		if _shown(vent) and _still_usable(vent.cell, true):
			steps[vent.cell] = 0
			queue.append(vent.cell)
	var head := 0
	while head < queue.size():
		var cell := queue[head]
		head += 1
		for direction: Vector2i in BotBrain.DIRECTIONS:
			var next := cell + direction
			var open := not brain._snap.grid.is_solid(next) \
					or (through_bricks and brain._snap.grid.get_cell(next) == ArenaGrid.Cell.BRICK)
			if not steps.has(next) and open:
				steps[next] = steps[cell] + 1
				queue.append(next)
	return steps


func _closest_to_air(reach: BotBrain.Reach) -> Vector2i:
	var steps := _steps_to_air()
	var speed := maxf(brain._snap.speed, BotBrain.MIN_PLAN_SPEED)
	var best := brain._cell
	var best_time: float = steps.get(best, INF) / speed
	for cell: Vector2i in reach.parents:
		var time: float = reach.enters[cell] + steps.get(cell, INF) / speed
		if time < best_time and brain._can_stay(cell, reach.enters[cell]):
			best = cell
			best_time = time
	return best


func _still_usable(cell: Vector2i, blocked_ok := false) -> bool:
	var vent := _vent_at(cell)
	return vent != null and (blocked_ok or not brain._solid_bombs.has(cell)) and vent.closes_in > 0.0 \
			and vent.opens_in < brain._snap.air + Tuning.GASP_TIME - LAST_GASP


func _shown(vent: Vent) -> bool:
	return vent.opens_in <= Tuning.VENT_WARNING


func _arrival(reach: BotBrain.Reach, cell: Vector2i) -> float:
	if cell == brain._cell:
		return brain._start_time(cell)
	return reach.enters[cell] + 0.5 / maxf(brain._snap.speed, BotBrain.MIN_PLAN_SPEED)


func is_vent(cell: Vector2i) -> bool:
	return _vent_at(cell) != null


func _vent_at(cell: Vector2i) -> Vent:
	for vent: Vent in brain._snap.vents:
		if vent.cell == cell:
			return vent
	return null
