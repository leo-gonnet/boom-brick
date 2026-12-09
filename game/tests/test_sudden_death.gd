extends "res://tests/test_case.gd"

const CELL := ArenaGrid.CELL_SIZE


func _no_solid() -> Callable:
	return func(_cell: Vector2i) -> bool: return false


func _playable_cells() -> int:
	return (ArenaGrid.WIDTH - 2) * (ArenaGrid.HEIGHT - 2)


func _valid_areas() -> Array[Rect2i]:
	var areas: Array[Rect2i] = []
	for y: int in range(1, ArenaGrid.HEIGHT - Tuning.FINAL_AREA):
		for x: int in range(1, ArenaGrid.WIDTH - Tuning.FINAL_AREA):
			var area := Rect2i(x, y, Tuning.FINAL_AREA, Tuning.FINAL_AREA)
			if SuddenDeath.is_valid_area(area):
				areas.append(area)
	return areas


func test_every_layout_is_one_unbroken_chain() -> void:
	var areas := _valid_areas()
	check(areas.size() > 15, "many final areas (%d)" % areas.size())
	var started := Time.get_ticks_usec()
	for area: Rect2i in areas:
		for corner: int in SuddenDeath.Corner.size():
			for clockwise: bool in [true, false]:
				var label := "%s corner %d clockwise %s" % [area, corner, clockwise]
				var order := SuddenDeath.closing_order(area, corner, clockwise)
				var seen: Dictionary[Vector2i, bool] = {}
				var broken := -1
				for index: int in order.size():
					var cell := order[index]
					seen[cell] = cell.x >= 1 and cell.y >= 1 and cell.x <= ArenaGrid.WIDTH - 2 and cell.y <= ArenaGrid.HEIGHT - 2
					var step := cell - order[maxi(index - 1, 0)]
					if index > 0 and absi(step.x) + absi(step.y) != 1 and broken < 0:
						broken = index
				check_eq(order.size(), _playable_cells(), "%s: every playable cell" % label)
				check_eq(seen.size(), _playable_cells(), "%s: each cell once" % label)
				check(not seen.values().has(false), "%s: only playable cells" % label)
				check_eq(broken, -1, "%s: each block next to the one before" % label)
				var last := order.slice(SuddenDeath.final_area_index())
				check(last.all(func(cell: Vector2i) -> bool: return area.has_point(cell)), "%s: final area last" % label)
	var per_order := float(Time.get_ticks_usec() - started) / (areas.size() * 8)
	check(per_order < 20000.0, "built fast enough (%.0f us each)" % per_order)


func test_start_corner_and_direction() -> void:
	var area := SuddenDeath.centre_area()
	var right := ArenaGrid.WIDTH - 2
	var bottom := ArenaGrid.HEIGHT - 2
	var cases: Array[Array] = [
		[SuddenDeath.Corner.TOP_LEFT, true, Vector2i(1, 1), Vector2i(2, 1)],
		[SuddenDeath.Corner.TOP_LEFT, false, Vector2i(1, 1), Vector2i(1, 2)],
		[SuddenDeath.Corner.TOP_RIGHT, true, Vector2i(right, 1), Vector2i(right, 2)],
		[SuddenDeath.Corner.TOP_RIGHT, false, Vector2i(right, 1), Vector2i(right - 1, 1)],
		[SuddenDeath.Corner.BOTTOM_RIGHT, true, Vector2i(right, bottom), Vector2i(right - 1, bottom)],
		[SuddenDeath.Corner.BOTTOM_RIGHT, false, Vector2i(right, bottom), Vector2i(right, bottom - 1)],
		[SuddenDeath.Corner.BOTTOM_LEFT, true, Vector2i(1, bottom), Vector2i(1, bottom - 1)],
		[SuddenDeath.Corner.BOTTOM_LEFT, false, Vector2i(1, bottom), Vector2i(2, bottom)],
	]
	for case: Array in cases:
		var order := SuddenDeath.closing_order(area, case[0], case[1])
		check_eq(order[0], case[2], "corner %d clockwise %s starts there" % [case[0], case[1]])
		check_eq(order[1], case[3], "corner %d clockwise %s turns that way" % [case[0], case[1]])
	# The outer ring closes first, in full, like a spiral (unless the final area leaves a dead-end
	# strip one cell wide by the border: that strip must close last).
	var ring := 2 * (right - 1) + 2 * (bottom - 1)
	for case: Array in cases:
		var order := SuddenDeath.closing_order(Rect2i(4, 2, 3, 3), case[0], case[1])
		for index: int in ring:
			var cell := order[index]
			check(cell.x == 1 or cell.y == 1 or cell.x == right or cell.y == bottom,
					"corner %d clockwise %s: %s is on the outer ring" % [case[0], case[1], cell])


func test_pick_final_area() -> void:
	var grid := ArenaGrid.new()
	for y: int in ArenaGrid.HEIGHT:
		for x: int in ArenaGrid.WIDTH:
			grid.set_cell(Vector2i(x, y), ArenaGrid.Cell.ROCK)
	for y: int in range(4, 7):
		for x: int in range(6, 9):
			grid.set_cell(Vector2i(x, y), ArenaGrid.Cell.BRICK if x == 7 else ArenaGrid.Cell.FLOOR)
	var rng := RandomNumberGenerator.new()
	rng.seed = 7
	check_eq(SuddenDeath.pick_final_area(grid, rng), Rect2i(6, 4, 3, 3), "the only open square")
	var seen: Dictionary[Rect2i, bool] = {}
	for index: int in 200:
		var area := SuddenDeath.pick_final_area(ArenaGrid.new(), rng)
		seen[area] = true
		check(SuddenDeath.is_valid_area(area) and area.position.x >= 2 and area.position.y >= 2
				and area.end.x <= ArenaGrid.WIDTH - 2 and area.end.y <= ArenaGrid.HEIGHT - 2,
				"%s keeps off the outer ring" % area)
	check(seen.size() > 10, "random placement (%d places seen)" % seen.size())
	check(SuddenDeath.is_valid_area(SuddenDeath.centre_area()), "the centre area is valid")
	check(not SuddenDeath.is_valid_area(Rect2i(1, 3, 3, 3)), "not on the outer ring")
	check(not SuddenDeath.is_valid_area(Rect2i(2, 2, 2, 3)), "wrong size")
	check(not SuddenDeath.is_valid_area(Rect2i(3, 2, 3, 3)), "a square no chain can end in")


func test_final_area_has_the_least_ice() -> void:
	var rng := RandomNumberGenerator.new()
	for seed: int in 40:
		rng.seed = seed
		var grid := MapGen.generate(MapGen.Kind.CHRISTMAS, rng)
		var least := Tuning.FINAL_AREA * Tuning.FINAL_AREA
		for y: int in ArenaGrid.HEIGHT:
			for x: int in ArenaGrid.WIDTH:
				var candidate := Rect2i(x, y, Tuning.FINAL_AREA, Tuning.FINAL_AREA)
				if SuddenDeath.is_valid_area(candidate):
					least = mini(least, _ice_in(grid, candidate))
		var area := SuddenDeath.pick_final_area(grid, rng)
		check_eq(_ice_in(grid, area), least, "seed %d: final area %s has the least ice" % [seed, area])


func _ice_in(grid: ArenaGrid, area: Rect2i) -> int:
	var ice := 0
	for y: int in range(area.position.y, area.end.y):
		for x: int in range(area.position.x, area.end.x):
			if grid.is_ice(Vector2i(x, y)):
				ice += 1
	return ice


func test_schedule() -> void:
	check_near(SuddenDeath.land_time(0, 90.0), 90.0 + Tuning.CLOSE_WARNING, "first block after the warning")
	check_near(SuddenDeath.land_time(10, 90.0), 90.0 + Tuning.CLOSE_WARNING + 10 * Tuning.CLOSE_INTERVAL,
			"one block per interval")
	var slow := Tuning.CLOSE_SLOW_AFTER
	check_near(SuddenDeath.land_time(slow + 2, 0.0) - SuddenDeath.land_time(slow + 1, 0.0), Tuning.CLOSE_SLOW_INTERVAL,
			"slower after the first blocks")
	var final := SuddenDeath.final_area_index()
	check_near(SuddenDeath.land_time(final, 0.0) - SuddenDeath.land_time(final - 1, 0.0),
			Tuning.CLOSE_SLOW_INTERVAL + Tuning.FINAL_AREA_TIME, "a pause before the final area")
	check_near(SuddenDeath.land_time(final + 1, 0.0) - SuddenDeath.land_time(final, 0.0), Tuning.CLOSE_SLOW_INTERVAL,
			"then the final area closes at the slow pace")
	var total := _playable_cells()
	for index: int in total:
		var at := SuddenDeath.land_time(index, 90.0)
		check_eq(SuddenDeath.landed_by(at - 0.01, 90.0, total), index, "block %d not yet" % index)
		check_eq(SuddenDeath.landed_by(at, 90.0, total), index + 1, "block %d on time" % index)
	check_eq(SuddenDeath.landed_by(89.0, 90.0, total), 0, "nothing before sudden death")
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
