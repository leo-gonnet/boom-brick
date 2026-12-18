class_name Oxygen
extends RefCounted
## Reef: every monkey's air drains; standing on an open, unblocked bubble vent refills it. At zero the
## monkey gasps, then drowns. Vents work in pairs on the round clock; all of it stops at sudden death.

enum Vent { OFF, STARTING, ON, SPUTTERING }

## West, east, north, south: one cell in from the middle of each edge. Vents 0 and 1 open first.
const CELLS: Array[Vector2i] = [Vector2i(2, 5), Vector2i(10, 5), Vector2i(6, 2), Vector2i(6, 8)]
const REFILL_RATE := Tuning.AIR_MAX / Tuning.AIR_REFILL_TIME


static func pair_of(vent: int) -> int:
	return 0 if vent < 2 else 1


static func active_pair(time: float) -> int:
	return posmod(floori(maxf(time, 0.0) / Tuning.VENT_INTERVAL), 2)


static func next_swap(time: float) -> float:
	return (floori(maxf(time, 0.0) / Tuning.VENT_INTERVAL) + 1) * Tuning.VENT_INTERVAL


static func vent_state(vent: int, time: float, sudden_death_at: float) -> Vent:
	if time >= sudden_death_at:
		return Vent.OFF
	var swap := next_swap(time)
	var warning := minf(swap, sudden_death_at) - time <= Tuning.VENT_WARNING
	if pair_of(vent) == active_pair(time):
		return Vent.SPUTTERING if warning else Vent.ON
	return Vent.STARTING if warning and swap < sudden_death_at else Vent.OFF


static func is_open(state: Vent) -> bool:
	return state == Vent.ON or state == Vent.SPUTTERING


## A bomb (any cell key of `bombs`) sitting on a vent blocks it.
static func refills(cell: Vector2i, time: float, sudden_death_at: float, bombs: Dictionary) -> bool:
	var vent := CELLS.find(cell)
	return vent >= 0 and not bombs.has(cell) and is_open(vent_state(vent, time, sudden_death_at))


## `time` is the round time at the end of the step: air only drains from round time 0. Below zero the monkey is
## gasping; at -GASP_TIME it drowns. From sudden death on, air is always full.
static func step(air: float, delta: float, refilling: bool, time: float, sudden_death_at: float) -> float:
	if time >= sudden_death_at:
		return Tuning.AIR_MAX
	if refilling:
		return minf(maxf(air, 0.0) + REFILL_RATE * delta, Tuning.AIR_MAX)
	return maxf(air - clampf(time, 0.0, delta), -Tuning.GASP_TIME)


static func is_gasping(air: float) -> bool:
	return air <= 0.0


static func has_drowned(air: float) -> bool:
	return air <= -Tuning.GASP_TIME


static func is_low(air: float) -> bool:
	return air <= Tuning.AIR_LOW


## The low air warning sounds again only after the monkey has taken this much air back.
static func rearms_warning(air: float) -> bool:
	return air >= Tuning.AIR_LOW_REARM


static func share(air: float) -> float:
	return clampf(air / Tuning.AIR_MAX, 0.0, 1.0)


## Seconds from `time` until `vent` next gives air (0 while it does) and until it stops; INF for both when
## it gives no more air before sudden death.
static func window(vent: int, time: float, sudden_death_at: float) -> Vector2:
	if time >= sudden_death_at:
		return Vector2(INF, INF)
	var swap := next_swap(time)
	if pair_of(vent) == active_pair(time):
		return Vector2(0.0, minf(swap, sudden_death_at) - time)
	if swap >= sudden_death_at:
		return Vector2(INF, INF)
	return Vector2(swap - time, minf(swap + Tuning.VENT_INTERVAL, sudden_death_at) - time)
