class_name BotTunnels
extends RefCounted
## Reef tunnels for BotBrain. A friend of the brain like BotItems: it reads the brain's private state,
## bound only during update().

## Never caught, or never out: a time that does not come.
const NOT_CAUGHT := INF
const DEADLY := -INF
## A ride costs a plan as much as this many steps: too many for wandering back and forth through a vent.
const RIDE_STEPS := 3

var brain: BotBrain


static func is_ride(from: Vector2i, to: Vector2i) -> bool:
	return Tunnels.exit_of(from) == to


## Walking into `cell` at `enter`, on its centre at `arrive`: when the bot comes out at the other end, NOT_CAUGHT
## when the vent lets it pass, DEADLY when it would not get out alive.
func ride(cell: Vector2i, enter: float, arrive: float, escaping: bool) -> float:
	var slack := _catch_time()
	var caught := _caught_between(cell, arrive - slack, arrive + slack)
	return caught if caught == NOT_CAUGHT else _way_out(cell, enter, caught, escaping)


## The same from the bot's own cell, a vent about to carry it.
func ride_from_start(escaping: bool) -> float:
	var caught := _caught_at(brain._cell, 0.0)
	return DEADLY if caught == NOT_CAUGHT else _way_out(brain._cell, 0.0, caught, escaping)


func leaves_in_time(cell: Vector2i, enter: float, leave: float) -> bool:
	return leave <= _caught_at(cell, enter)


func can_stay(cell: Vector2i, enter: float) -> bool:
	var caught := _caught_at(cell, enter)
	if caught == NOT_CAUGHT:
		return brain._cell_ok(cell, enter, INF, false)
	var out := _way_out(cell, enter, caught, true)
	return out != DEADLY and brain._cell_ok(Tunnels.exit_of(cell), out, INF, false)


## The other end of `cell` when it is an open vent, else `cell`.
func landing(cell: Vector2i) -> Vector2i:
	return Tunnels.exit_of(cell) if _caught_between(cell, 0.0, 0.0) != NOT_CAUGHT else cell


## When a bot on `cell` since `enter` is caught. Who came in while the vent was open came out of it, and has to
## leave the cell first.
func _caught_at(cell: Vector2i, enter: float) -> float:
	if not brain._snap.tunnels.has(cell):
		return NOT_CAUGHT
	if cell == brain._cell and enter <= 0.0:
		return _caught_between(cell, brain._start_time(cell) - _catch_time(), INF) if brain._snap.vent_armed \
				else NOT_CAUGHT
	return NOT_CAUGHT if _opens_at(cell) <= enter else _caught_between(cell, enter, INF)


## When the vent catches a bot that is near its middle from `from` to `to`.
func _caught_between(cell: Vector2i, from: float, to: float) -> float:
	if not brain._snap.tunnels.has(cell):
		return NOT_CAUGHT
	var caught := maxf(maxf(from, _opens_at(cell)), 0.0)
	return caught if caught <= to and caught < brain._snap.tunnels[cell].y else NOT_CAUGHT


## A bomb or flames shut the tunnel only until they are gone: whoever is on the other vent then rides.
func _opens_at(cell: Vector2i) -> float:
	return maxf(brain._snap.tunnels[cell].x, maxf(_corked_for(cell), _corked_for(Tunnels.exit_of(cell))))


func _way_out(cell: Vector2i, enter: float, caught: float, escaping: bool) -> float:
	var exit := Tunnels.exit_of(cell)
	var out := caught + Tuning.BUBBLE_TIME
	# A cork is gone by the time the vent catches.
	if (brain._is_blocked(exit) and not brain._bombs.has(exit)) or not brain._cell_ok(cell, enter, out, escaping) \
			or brain._entry_wait(exit, out, 0.5 * _cell_time()) > 0.0:
		return DEADLY
	return out


func _corked_for(cell: Vector2i) -> float:
	if brain._snap.grid.is_solid(cell):
		return INF
	# A bomb under the bot itself is known at once, even one it only thinks of dropping.
	if not brain._bombs.has(cell) and not (cell == brain._cell and brain._solid_bombs.has(cell)):
		return brain._snap.flames.get(cell, 0.0)
	return minf(brain._burn_start(cell), Tuning.BOMB_FUSE) + Tuning.FLAME_LIFETIME


func _catch_time() -> float:
	return Tuning.BUBBLE_CATCH * _cell_time()


func _cell_time() -> float:
	return 1.0 / maxf(brain._snap.speed, BotBrain.MIN_PLAN_SPEED)
