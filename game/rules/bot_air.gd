class_name BotAir
extends RefCounted
## Reef air for BotBrain: when to swim to a bubble vent, which one, and how long to breathe on it. A friend
## of the brain like BotItems: it reads and writes the brain's private state, bound only during update().

## Short of a full breath by this much counts as full: the host's corrections never quite reach the top.
const FULL_SLACK := 0.2
## Breathing on an open vent never lasts longer than a full refill and this.
const STAY_SLACK := 1.0
## Low on air and out of options, a bot still heads for a vent it reaches this long before it would drown.
const LAST_GASP := 0.3
const MAX_STAY := Tuning.AIR_REFILL_TIME + STAY_SLACK
## Between two things to do, a bot this close to an open vent (in seconds) breathes once it has used this much air.
const HANDY_TIME := 1.5
const HANDY_AIR := 3.0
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


## Before the bot starts something new: true when it swims for air first, as its air would not last
## through a bomb and its blast.
func top_up() -> bool:
	if brain._snap.air == INF or brain._snap.air >= Tuning.AIR_MAX - FULL_SLACK \
			or _surely_spare(brain._profile.air_top_up):
		return false
	return _plan(brain._profile.air_top_up)


## Spare time shrinks at most twice as fast as the clock (air drains while the bot walks away from the vent),
## so a search can wait while the last one left more than `spare` seconds to spare.
func _surely_spare(spare: float) -> bool:
	return _spare - SPARE_SHRINK * (brain._age - _spare_at) > spare


## Heads for the best vent once it has no more than `spare` seconds to spare; with no vent in reach, gets as
## close to one as is safe. True when the bot is busy with its air.
func _plan(spare: float) -> bool:
	var reach := brain._search(true)
	var best := _best_vent(reach)
	if best == BotBrain.NO_CELL:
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


## `reach`: the escape search with the bomb it is about to drop. True when a vent is still in time after it.
func allows_bomb(reach: BotBrain.Reach) -> bool:
	return brain._snap.air == INF or _best_vent(reach) != BotBrain.NO_CELL and _spare > 0.0


## On the vent it swam to: true while it should stand there and breathe.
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


## The vent with the most time to spare (left in `_spare`) before the bot must leave for it. Low on air and
## out of options, the one still reached before drowning.
func _best_vent(reach: BotBrain.Reach) -> Vector2i:
	_spare_at = brain._age
	var best := _best_in_time(reach, brain._profile.air_margin, Tuning.AIR_REFILL_TIME)
	if best == BotBrain.NO_CELL and Oxygen.is_low(brain._snap.air):
		best = _best_in_time(reach, LAST_GASP - Tuning.GASP_TIME, 0.0)
		_spare = minf(_spare, 0.0)
	return best


## Reached with `margin` seconds of air left, and in time to breathe there for `refill` seconds.
func _best_in_time(reach: BotBrain.Reach, margin: float, refill: float) -> Vector2i:
	var air := brain._snap.air
	var best := BotBrain.NO_CELL
	_spare = -INF
	for vent: Vent in brain._snap.vents:
		if not _known(vent) or not reach.parents.has(vent.cell) or brain._solid_bombs.has(vent.cell) \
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


## The safe cell in reach from which a vent the bot could still breathe at is soonest reached (walking, bombs
## aside).
func _closest_to_air(reach: BotBrain.Reach) -> Vector2i:
	var steps: Dictionary[Vector2i, int] = {}
	var queue: Array[Vector2i] = []
	for vent: Vent in brain._snap.vents:
		if _known(vent) and _still_usable(vent.cell, true):
			steps[vent.cell] = 0
			queue.append(vent.cell)
	var head := 0
	while head < queue.size():
		var cell := queue[head]
		head += 1
		for direction: Vector2i in BotBrain.DIRECTIONS:
			var next := cell + direction
			if not steps.has(next) and not brain._snap.grid.is_solid(next):
				steps[next] = steps[cell] + 1
				queue.append(next)
	var speed := maxf(brain._snap.speed, 0.1)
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


## Easy and Normal bots only count on what a vent shows: open, or starting.
func _known(vent: Vent) -> bool:
	return brain._profile.air_foresight or vent.opens_in <= Tuning.VENT_WARNING


func _arrival(reach: BotBrain.Reach, cell: Vector2i) -> float:
	if cell == brain._cell:
		return brain._start_time(cell)
	return reach.enters[cell] + 0.5 / maxf(brain._snap.speed, 0.1)


## Bots never drop a bomb on a vent: it would cut off everyone's air, theirs too.
func is_vent(cell: Vector2i) -> bool:
	return _vent_at(cell) != null


func _vent_at(cell: Vector2i) -> Vent:
	for vent: Vent in brain._snap.vents:
		if vent.cell == cell:
			return vent
	return null
