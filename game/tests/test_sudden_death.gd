extends "res://tests/test_case.gd"

const CELL := ArenaGrid.CELL_SIZE


func _no_solid() -> Callable:
	return func(_cell: Vector2i) -> bool: return false


func test_spiral_covers_every_playable_cell_once() -> void:
	var order := SuddenDeath.spiral()
	var seen: Dictionary[Vector2i, bool] = {}
	for cell: Vector2i in order:
		check(not seen.has(cell), "%s listed once" % cell)
		seen[cell] = true
		check(cell.x >= 1 and cell.y >= 1 and cell.x <= ArenaGrid.WIDTH - 2 and cell.y <= ArenaGrid.HEIGHT - 2,
				"%s is playable" % cell)
	check_eq(order.size(), (ArenaGrid.WIDTH - 2) * (ArenaGrid.HEIGHT - 2), "every playable cell")


func test_spiral_runs_clockwise_from_top_left_inward() -> void:
	var order := SuddenDeath.spiral()
	check_eq(order[0], Vector2i(1, 1), "starts top-left")
	check_eq(order[1], Vector2i(2, 1), "goes right first")
	check_eq(order[ArenaGrid.WIDTH - 2], Vector2i(ArenaGrid.WIDTH - 2, 2), "then down the right side")
	check_eq(order[35], Vector2i(1, 2), "outer ring ends below the start")
	check_eq(order[36], Vector2i(2, 2), "next ring starts inside")
	check_eq(order.back(), Vector2i(7, 5), "ends in the centre line")
	for index: int in range(1, order.size()):
		var step := order[index] - order[index - 1]
		check_eq(absi(step.x) + absi(step.y), 1, "step %d is to a neighbour" % index)


func test_spiral_odd_sizes() -> void:
	check_eq(SuddenDeath.spiral(5, 5), [Vector2i(1, 1), Vector2i(2, 1), Vector2i(3, 1), Vector2i(3, 2),
			Vector2i(3, 3), Vector2i(2, 3), Vector2i(1, 3), Vector2i(1, 2), Vector2i(2, 2)] as Array[Vector2i],
			"3 x 3 spiral")
	check_eq(SuddenDeath.spiral(3, 5).size(), 3, "single column")


func test_schedule() -> void:
	check_near(SuddenDeath.land_time(0, 90.0), 90.0 + Tuning.CLOSE_WARNING, "first block after the warning")
	check_near(SuddenDeath.land_time(10, 90.0), 90.0 + Tuning.CLOSE_WARNING + 10 * Tuning.CLOSE_INTERVAL,
			"one block per interval")
	var total := SuddenDeath.spiral().size()
	var last := SuddenDeath.land_time(total - 1, 0.0)
	check(last > 25.0 and last < 35.0, "the arena fills in about 30 s (%.1f)" % last)
	check_eq(SuddenDeath.landed_by(89.0, 90.0, total), 0, "nothing before sudden death")
	check_eq(SuddenDeath.landed_by(SuddenDeath.land_time(0, 90.0), 90.0, total), 1, "first lands on time")
	check_eq(SuddenDeath.landed_by(SuddenDeath.land_time(5, 90.0) - 0.01, 90.0, total), 5, "sixth not yet")
	check_eq(SuddenDeath.landed_by(SuddenDeath.land_time(5, 90.0), 90.0, total), 6, "sixth on time")
	check_eq(SuddenDeath.landed_by(1000.0, 90.0, total), total, "capped at every cell")


func test_kill_needs_the_centre_in_the_cell() -> void:
	var block := Vector2i(5, 5)
	var centre := ArenaGrid.cell_to_world(block)
	check_eq(SuddenDeath.hit(centre, block), SuddenDeath.Hit.KILL, "centred player dies")
	check_eq(SuddenDeath.hit(centre + Vector2(0.45 * CELL, 0.0), block), SuddenDeath.Hit.KILL,
			"more than half inside dies")
	check_eq(SuddenDeath.hit(centre + Vector2(0.55 * CELL, 0.0), block), SuddenDeath.Hit.PUSH,
			"less than half inside is pushed")
	check_eq(SuddenDeath.hit(centre + Vector2(CELL, 0.0), block), SuddenDeath.Hit.NONE, "neighbour untouched")
	check_eq(SuddenDeath.hit(centre + Vector2(0.8 * CELL, 0.8 * CELL), block), SuddenDeath.Hit.NONE,
			"diagonal neighbour at its centre is untouched")


func test_push_out_to_the_free_side() -> void:
	var block := Vector2i(5, 5)
	var centre := ArenaGrid.cell_to_world(block)
	for offset: Vector2 in [Vector2(0.6, 0.0), Vector2(-0.7, 0.1), Vector2(0.0, 0.55), Vector2(0.1, -0.8),
			Vector2(0.62, 0.6), Vector2(-0.6, -0.65)]:
		var start := centre + offset * CELL
		var pushed := SuddenDeath.push_out(start, block, _no_solid())
		check(not Movement.overlapping_cells(pushed).has(block), "%s leaves the block" % offset)
		check_eq(ArenaGrid.world_to_cell(pushed), ArenaGrid.world_to_cell(start), "%s keeps its cell" % offset)
		check(pushed.distance_to(start) <= 0.4 * CELL, "%s moves only a little" % offset)
	var free := centre + Vector2(CELL, 0.0)
	check_eq(SuddenDeath.push_out(free, block, _no_solid()), free, "a player clear of the block stays")


func test_push_out_from_inside_never_into_a_wall() -> void:
	var block := Vector2i(5, 5)
	var open := Vector2i(5, 6)
	var only_below := func(cell: Vector2i) -> bool: return cell != open
	var pushed := SuddenDeath.push_out(ArenaGrid.cell_to_world(block) + Vector2(0.3, -0.1) * CELL, block,
			only_below)
	check_eq(ArenaGrid.world_to_cell(pushed), open, "moved to the only free side")
	check(not Movement.collides(pushed, only_below), "not inside any solid cell")
	var walled := func(_cell: Vector2i) -> bool: return true
	var stuck := ArenaGrid.cell_to_world(block)
	check_eq(SuddenDeath.push_out(stuck, block, walled), stuck, "no free side: left in place")


func test_showdown_speeds_up_evenly() -> void:
	check_near(SuddenDeath.showdown_speed(0.0), 1.0, "starts at normal speed")
	check_near(SuddenDeath.showdown_speed(Tuning.SHOWDOWN_RAMP / 2.0), (1.0 + Tuning.SHOWDOWN_SPEED) / 2.0, "halfway")
	check_near(SuddenDeath.showdown_speed(Tuning.SHOWDOWN_RAMP * 3.0), Tuning.SHOWDOWN_SPEED, "then full speed")
	check_near(SuddenDeath.showdown_time(0.0), 0.0, "no game time yet")
	# The clock is the sum of the speed: small steps add up to the same time.
	var summed := 0.0
	var step := 0.001
	for index: int in int(Tuning.SHOWDOWN_RAMP * 2.0 / step):
		summed += SuddenDeath.showdown_speed((index + 0.5) * step) * step
	check_near(SuddenDeath.showdown_time(Tuning.SHOWDOWN_RAMP * 2.0), summed, "clock matches the speed")
