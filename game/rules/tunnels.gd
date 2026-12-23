class_name Tunnels
extends RefCounted
## Reef: a monkey or a pushed bomb that enters an open vent comes out at its partner across the map. Vents work
## in pairs on the round clock; all of them close at sudden death.

enum Vent { OFF, STARTING, ON, SPUTTERING }

## West, east, north, south: one cell in from the middle of each edge. Vents 0 and 1 open first.
const CELLS: Array[Vector2i] = [Vector2i(2, 5), Vector2i(10, 5), Vector2i(6, 2), Vector2i(6, 8)]
const EXITS: Array[int] = [1, 0, 3, 2]
const NO_CELL := Vector2i(-1, -1)
const NO_PAIR := -1
const CATCH_PIXELS := Tuning.BUBBLE_CATCH * ArenaGrid.CELL_SIZE


static func is_vent(cell: Vector2i) -> bool:
	return CELLS.has(cell)


static func exit_of(cell: Vector2i) -> Vector2i:
	var vent := CELLS.find(cell)
	return CELLS[EXITS[vent]] if vent >= 0 else NO_CELL


static func pair_of(vent: int) -> int:
	return 0 if vent < 2 else 1


static func active_pair(time: float) -> int:
	return NO_PAIR if time < Tuning.VENT_FIRST else _swaps_by(time) % 2


static func next_swap(time: float) -> float:
	if time < Tuning.VENT_FIRST:
		return Tuning.VENT_FIRST
	return Tuning.VENT_FIRST + (_swaps_by(time) + 1) * Tuning.VENT_INTERVAL


static func vent_state(vent: int, time: float, sudden_death_at: float) -> Vent:
	if time >= sudden_death_at:
		return Vent.OFF
	var swap := next_swap(time)
	if pair_of(vent) == active_pair(time):
		return Vent.SPUTTERING if minf(swap, sudden_death_at) - time <= Tuning.VENT_WARNING else Vent.ON
	var is_next := pair_of(vent) == active_pair(swap) and swap < sudden_death_at
	return Vent.STARTING if is_next and swap - time <= Tuning.VENT_WARNING else Vent.OFF


static func is_open(state: Vent) -> bool:
	return state == Vent.ON or state == Vent.SPUTTERING


static func is_open_at(cell: Vector2i, time: float, sudden_death_at: float) -> bool:
	var vent := CELLS.find(cell)
	return vent >= 0 and is_open(vent_state(vent, time, sudden_death_at))


## Seconds from `time` until `vent` opens (0 while it is open) and until it closes; INF for both unless
## players can see it open or starting.
static func shown_window(vent: int, time: float, sudden_death_at: float) -> Vector2:
	var swap := next_swap(time)
	match vent_state(vent, time, sudden_death_at):
		Vent.ON, Vent.SPUTTERING:
			return Vector2(0.0, minf(swap, sudden_death_at) - time)
		Vent.STARTING:
			return Vector2(swap - time, minf(swap + Tuning.VENT_INTERVAL, sudden_death_at) - time)
	return Vector2(INF, INF)


## `is_blocked`: a cell holds a bomb or is solid.
static func catches(position: Vector2, time: float, sudden_death_at: float, is_blocked: Callable) -> bool:
	var cell := ArenaGrid.world_to_cell(position)
	if not is_open_at(cell, time, sudden_death_at) \
			or position.distance_to(ArenaGrid.cell_to_world(cell)) > CATCH_PIXELS:
		return false
	var entry_blocked: bool = is_blocked.call(cell)
	var exit_blocked: bool = is_blocked.call(exit_of(cell))
	return not entry_blocked and not exit_blocked


## Where a request comes from, seen from the host: a monkey last heard of in its bubble cannot act until it is
## out, and its position may arrive after its request.
static func acting_cell(known: Vector2i, in_bubble: bool) -> Vector2i:
	return exit_of(known) if in_bubble else known


## Where a monkey caught at `entry` comes out: `entry` itself when the exit is blocked by then.
static func landing_of(entry: Vector2i, is_blocked: Callable) -> Vector2i:
	var exit := exit_of(entry)
	var exit_blocked: bool = is_blocked.call(exit)
	return entry if exit_blocked else exit


## Where a bomb pushed at `time` stops on its slide to `end`: the first vent that takes it, else `end`.
static func bomb_stop(from: Vector2i, end: Vector2i, direction: Vector2i, time: float, sudden_death_at: float,
		is_blocked: Callable) -> Vector2i:
	var cell := from
	var arrival := time
	while cell != end:
		cell += direction
		arrival += 1.0 / BombSlide.SPEED
		if not is_open_at(cell, arrival, sudden_death_at):
			continue
		var exit := exit_of(cell)
		var exit_blocked: bool = exit != from and is_blocked.call(exit)
		if not exit_blocked:
			return cell
	return end


static func _swaps_by(time: float) -> int:
	return floori((time - Tuning.VENT_FIRST) / Tuning.VENT_INTERVAL)
