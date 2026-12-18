extends "res://tests/test_case.gd"

const Vent := Oxygen.Vent
const NEVER := INF
## Seconds of air a monkey still has when it reaches the next pair at base speed, at worst.
const SWAP_MARGIN := 3.0


func test_vents_sit_on_the_mirror_axes() -> void:
	check_eq(Oxygen.CELLS.size(), 4, "four vents")
	check_eq(MapGen.mirror_cell(Oxygen.CELLS[0]), Oxygen.CELLS[1], "west and east mirror")
	check_eq(MapGen.mirror_cell(Oxygen.CELLS[2]), Oxygen.CELLS[3], "north and south mirror")
	check_eq(Oxygen.pair_of(0), Oxygen.pair_of(1), "west and east work together")
	check_eq(Oxygen.pair_of(2), Oxygen.pair_of(3), "north and south work together")
	check(Oxygen.pair_of(0) != Oxygen.pair_of(2), "two pairs")
	var corners := ArenaGrid.spawn_cells()
	for first: int in [0, 2]:
		var nearest := _to_pair(corners[0], first)
		for spawn: Vector2i in corners:
			check_eq(_to_pair(spawn, first), nearest, "%s as close to vents %d and %d" % [spawn, first, first + 1])


func test_pairs_swap_on_the_round_clock_with_a_warning() -> void:
	var interval := Tuning.VENT_INTERVAL
	var warning := Tuning.VENT_WARNING
	check_eq(Oxygen.vent_state(0, 0.0, NEVER), Vent.ON, "west opens at go")
	check_eq(Oxygen.vent_state(2, 0.0, NEVER), Vent.OFF, "north off at go")
	check_eq(Oxygen.vent_state(0, interval - warning - 0.01, NEVER), Vent.ON, "west still on before the warning")
	check_eq(Oxygen.vent_state(1, interval - warning + 0.01, NEVER), Vent.SPUTTERING, "east sputters before the swap")
	check_eq(Oxygen.vent_state(3, interval - warning + 0.01, NEVER), Vent.STARTING, "south starts before the swap")
	check_eq(Oxygen.vent_state(0, interval, NEVER), Vent.OFF, "west off after the swap")
	check_eq(Oxygen.vent_state(2, interval, NEVER), Vent.ON, "north on after the swap")
	check_eq(Oxygen.vent_state(0, 2.0 * interval + 0.5, NEVER), Vent.ON, "and back")
	check_near(Oxygen.next_swap(0.0), interval, "first swap")
	check_near(Oxygen.next_swap(interval + 1.0), 2.0 * interval, "second swap")
	check_eq(Oxygen.active_pair(-1.0), 0, "the countdown shows the first pair")


func test_a_full_breath_never_waits_out_a_closed_pair() -> void:
	check(Tuning.AIR_MAX + Tuning.GASP_TIME < Tuning.VENT_INTERVAL, "camping one pair drowns: follow the vents")


func test_every_trip_for_air_fits_in_a_breath_on_the_sand_lanes() -> void:
	var open := {}
	for cell: Vector2i in MapGen.reef_open_cells():
		open[cell] = true
	for vent: int in Oxygen.CELLS.size():
		var other := 2 if Oxygen.pair_of(vent) == 0 else 0
		var walk := minf(_walk(open, Oxygen.CELLS[vent], Oxygen.CELLS[other]),
				_walk(open, Oxygen.CELLS[vent], Oxygen.CELLS[other + 1])) / Tuning.BASE_SPEED
		check(walk + SWAP_MARGIN <= Tuning.AIR_MAX, "vent %d to the next pair in %.1f s" % [vent, walk])
	for spawn: Vector2i in ArenaGrid.spawn_cells():
		var walk := minf(_walk(open, spawn, Oxygen.CELLS[0]),
				_walk(open, spawn, Oxygen.CELLS[1])) / Tuning.BASE_SPEED
		check(walk <= Tuning.AIR_MAX / 2.0, "%s to the first pair in %.1f s" % [spawn, walk])


func test_window_matches_the_vent_states() -> void:
	var interval := Tuning.VENT_INTERVAL
	check_eq(Oxygen.window(0, 1.0, NEVER), Vector2(0.0, interval - 1.0), "west gives air until the swap")
	check_eq(Oxygen.window(2, 1.0, NEVER), Vector2(interval - 1.0, 2.0 * interval - 1.0), "north after it")
	check_eq(Oxygen.window(0, 1.0, interval - 2.0), Vector2(0.0, interval - 3.0), "west stops at sudden death")
	check_eq(Oxygen.window(2, 1.0, interval), Vector2(INF, INF), "north never opens before sudden death")
	check_eq(Oxygen.window(0, interval, interval), Vector2(INF, INF), "nothing after sudden death")
	for time: float in [0.5, interval - 1.0, interval + 2.0]:
		for vent: int in Oxygen.CELLS.size():
			var open := Oxygen.is_open(Oxygen.vent_state(vent, time, NEVER))
			check_eq(Oxygen.window(vent, time, NEVER).x == 0.0, open, "vent %d at %.1f s" % [vent, time])


func test_sudden_death_turns_every_vent_off() -> void:
	var interval := Tuning.VENT_INTERVAL
	var sudden := interval + 1.0
	check_eq(Oxygen.vent_state(2, sudden, sudden), Vent.OFF, "off at sudden death")
	check_eq(Oxygen.vent_state(2, sudden - 0.5, sudden), Vent.SPUTTERING, "sputters before sudden death")
	var near_swap := 2.0 * interval - 1.0
	check_eq(Oxygen.vent_state(0, near_swap, 2.0 * interval - 0.5), Vent.OFF, "nothing starts after sudden death")
	check(not Oxygen.refills(Oxygen.CELLS[2], sudden, sudden, {}), "no air at sudden death")


func test_only_an_open_unblocked_vent_refills() -> void:
	check(Oxygen.refills(Oxygen.CELLS[0], 1.0, NEVER, {}), "open vent")
	check(not Oxygen.refills(Oxygen.CELLS[2], 1.0, NEVER, {}), "closed vent")
	check(not Oxygen.refills(Oxygen.CELLS[0] + Vector2i.UP, 1.0, NEVER, {}), "next to the vent")
	check(not Oxygen.refills(Oxygen.CELLS[0], 1.0, NEVER, {Oxygen.CELLS[0]: true}), "a bomb blocks it")
	check(Oxygen.refills(Oxygen.CELLS[1], Tuning.VENT_INTERVAL - 0.5, NEVER, {}), "a sputtering vent still gives air")
	check(not Oxygen.refills(Oxygen.CELLS[2], Tuning.VENT_INTERVAL - 0.5, NEVER, {}), "a starting vent not yet")


func test_air_drains_then_gasps_then_drowns() -> void:
	var air := Tuning.AIR_MAX
	air = Oxygen.step(air, 1.0, false, 1.0, NEVER)
	check_near(air, Tuning.AIR_MAX - 1.0, "one second of air per second")
	check(not Oxygen.is_low(air), "not low yet")
	air = Oxygen.step(Tuning.AIR_LOW + 0.1, 0.2, false, 1.0, NEVER)
	check(Oxygen.is_low(air), "low")
	air = Oxygen.step(0.1, 0.2, false, 1.0, NEVER)
	check(Oxygen.is_gasping(air) and not Oxygen.has_drowned(air), "gasping")
	air = Oxygen.step(air, Tuning.GASP_TIME, false, 10.0, NEVER)
	check(Oxygen.has_drowned(air), "drowned after the gasp")
	check_near(air, -Tuning.GASP_TIME, "never below the drowning mark")
	check(Tuning.GASP_TIME >= 2.0, "a gasp long enough that phone lag never decides a death")


func test_air_drains_only_from_round_time_zero() -> void:
	check_near(Oxygen.step(Tuning.AIR_MAX, 0.1, false, -0.5, NEVER), Tuning.AIR_MAX, "full through the countdown")
	check_near(Oxygen.step(Tuning.AIR_MAX, 0.1, false, 0.04, NEVER), Tuning.AIR_MAX - 0.04, "only the time after go")
	check_near(Oxygen.step(Tuning.AIR_MAX, 0.1, false, 3.0, NEVER), Tuning.AIR_MAX - 0.1, "then the whole step")


func test_a_vent_refills_fast_even_while_gasping() -> void:
	var air := Oxygen.step(-Tuning.GASP_TIME + 0.1, 0.05, true, 1.0, NEVER)
	check(not Oxygen.is_gasping(air), "one breath saves you")
	air = Oxygen.step(0.0, Tuning.AIR_REFILL_TIME, true, 1.0, NEVER)
	check_near(air, Tuning.AIR_MAX, "full in the refill time")
	check_near(Oxygen.step(Tuning.AIR_MAX, 1.0, true, 1.0, NEVER), Tuning.AIR_MAX, "never above full")


func test_sudden_death_fills_every_lung() -> void:
	check_near(Oxygen.step(-1.0, 0.1, false, 20.0, 20.0), Tuning.AIR_MAX, "gasping ends at sudden death")
	check(not Oxygen.is_low(Oxygen.step(2.0, 0.1, false, 30.0, 20.0)), "no low air warning after it")


func test_warning_rearms_only_after_a_real_breath() -> void:
	check(not Oxygen.rearms_warning(Tuning.AIR_LOW + 0.1), "a corrected value near the mark does not re-arm")
	check(Oxygen.rearms_warning(Tuning.AIR_MAX), "a full breath re-arms")
	check(Tuning.AIR_LOW_REARM > Tuning.AIR_LOW, "re-arm above the low mark")
	check_near(Oxygen.share(Tuning.AIR_MAX / 2.0), 0.5, "meter share")
	check_near(Oxygen.share(-1.0), 0.0, "empty while gasping")


func _to_pair(from: Vector2i, first: int) -> int:
	var result := 1 << 30
	for vent: Vector2i in [Oxygen.CELLS[first], Oxygen.CELLS[first + 1]]:
		result = mini(result, absi(from.x - vent.x) + absi(from.y - vent.y))
	return result


## Cells walked from `from` to `to` through `open` cells only (a huge number when cut off).
func _walk(open: Dictionary, from: Vector2i, to: Vector2i) -> float:
	var steps: Dictionary[Vector2i, int] = {from: 0}
	var queue: Array[Vector2i] = [from]
	var head := 0
	while head < queue.size():
		var cell := queue[head]
		head += 1
		if cell == to:
			return steps[cell]
		for direction: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
			var next := cell + direction
			if open.has(next) and not steps.has(next):
				steps[next] = steps[cell] + 1
				queue.append(next)
	return INF
