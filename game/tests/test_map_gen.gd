extends "res://tests/test_case.gd"

const SEEDS := 20


## Read-only maps shared by the seed loops: each test runs on a new instance, so the cache is static.
static var _shared: Dictionary[Vector2i, ArenaGrid] = {}


func _make(kind: MapGen.Kind, seed_value: int) -> ArenaGrid:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_value
	return MapGen.generate(kind, rng)


## Same map as _make, generated once per kind and seed. Never change the returned grid.
func _shared_map(kind: MapGen.Kind, seed_value: int) -> ArenaGrid:
	var key := Vector2i(kind, seed_value)
	if not _shared.has(key):
		_shared[key] = _make(kind, seed_value)
	return _shared[key]


func test_every_map_follows_the_rules() -> void:
	for kind: MapGen.Kind in MapGen.Kind.values():
		for seed_value: int in SEEDS:
			var grid := _shared_map(kind, seed_value)
			var label := "%s seed %d" % [MapGen.NAMES[kind], seed_value]
			check(MapGen.fits(grid), "%s: layout rules" % label)
			check(not MapGen.has_solid_square(grid), "%s: no 2x2 rocks" % label)
			check(MapGen.is_all_connected(grid), "%s: connected" % label)
			for spawn: Vector2i in ArenaGrid.spawn_cells():
				check(MapGen.spawn_exits(grid, spawn) >= 2, "%s: exits of %s" % [label, spawn])
			for cell: Vector2i in MapGen.rock_free_cells():
				check(not grid.is_indestructible(cell), "%s: %s free of rocks" % [label, cell])
			for cell: Vector2i in ArenaGrid.spawn_safe_cells():
				check(grid.get_cell(cell) == ArenaGrid.Cell.FLOOR, "%s: spawn %s free" % [label, cell])


func test_counts() -> void:
	for kind: MapGen.Kind in MapGen.Kind.values():
		var expected := Tuning.ROCK_COUNT
		if kind == MapGen.Kind.RIVER:
			expected = Tuning.RIVER_ROCK_COUNT
		elif kind == MapGen.Kind.JUNGLE:
			expected = Tuning.JUNGLE_ROCK_COUNT
		elif kind == MapGen.Kind.PIRATE:
			expected = Tuning.PIRATE_ROCK_COUNT
		elif kind == MapGen.Kind.REEF:
			expected = Tuning.REEF_ROCK_COUNT
		var no_bricks := {}
		for cell: Vector2i in ArenaGrid.spawn_safe_cells():
			no_bricks[cell] = true
		var ratio := Tuning.BRICK_RATIO
		if kind == MapGen.Kind.REEF:
			ratio = Tuning.REEF_BRICK_RATIO
			for cell: Vector2i in MapGen.reef_open_cells():
				no_bricks[cell] = true
		var rocks := 0
		var trees := 0
		for seed_value: int in SEEDS:
			var grid := _shared_map(kind, seed_value)
			var label := "%s seed %d" % [MapGen.NAMES[kind], seed_value]
			var seed_rocks := grid.count(ArenaGrid.Cell.ROCK)
			check(seed_rocks <= expected, "%s: at most %d rocks (%d)" % [label, expected, seed_rocks])
			rocks += seed_rocks
			var seed_trees := grid.count(ArenaGrid.Cell.TREE)
			check(seed_trees <= Tuning.MAX_BANANA_TREES, "%s: at most %d trees" % [label, Tuning.MAX_BANANA_TREES])
			trees += seed_trees
			var free := 0
			for y: int in ArenaGrid.HEIGHT:
				for x: int in ArenaGrid.WIDTH:
					var cell := Vector2i(x, y)
					if grid.get_cell(cell) == ArenaGrid.Cell.FLOOR and not grid.is_water(cell) and not grid.is_ice(cell) \
							and not no_bricks.has(cell):
						free += 1
			var bricks := grid.count(ArenaGrid.Cell.BRICK)
			check_near(float(bricks) / (free + bricks), ratio, "%s: brick ratio" % label, 0.04)
		check(rocks >= (expected - 2) * SEEDS, "%s: about %d rocks per map (%d)" % [MapGen.NAMES[kind], expected, rocks])
		check(trees > 0 and trees < Tuning.MAX_BANANA_TREES * SEEDS,
				"%s: some maps with trees, not all full" % MapGen.NAMES[kind])


func test_river_loop() -> void:
	var loop := MapGen.river_cells()
	check_eq(loop.size(), 16, "5 x 5 ring")
	for seed_value: int in SEEDS:
		var grid := _shared_map(MapGen.Kind.RIVER, seed_value)
		for index: int in loop.size():
			var cell := loop[index]
			check(grid.get_cell(cell) == ArenaGrid.Cell.FLOOR, "water is bare floor %s" % cell)
			check_eq(cell + grid.flow(cell), loop[(index + 1) % loop.size()], "flow goes to the next cell")
		var water := 0
		var exits := 0
		for y: int in ArenaGrid.HEIGHT:
			for x: int in ArenaGrid.WIDTH:
				if grid.is_water(Vector2i(x, y)):
					water += 1
		for cell: Vector2i in loop:
			for direction: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
				var next := cell + direction
				if not grid.is_water(next) and not grid.is_indestructible(next):
					exits += 1
		check_eq(water, loop.size(), "only the loop is water")
		check(exits >= 2, "loop opens on the rest of the map")
	var size := ArenaGrid.WIDTH * ArenaGrid.HEIGHT
	check_eq(_shared_map(MapGen.Kind.JUNGLE, 1).to_array().slice(size, 2 * size).count(0),
			ArenaGrid.WIDTH * ArenaGrid.HEIGHT, "no water in the jungle")


func test_jungle_keeps_open_lanes() -> void:
	for seed_value: int in SEEDS:
		var lanes := MapGen.open_lanes(_shared_map(MapGen.Kind.JUNGLE, seed_value))
		check(lanes.x >= Tuning.JUNGLE_MIN_OPEN_LANES and lanes.y >= Tuning.JUNGLE_MIN_OPEN_LANES,
				"jungle seed %d: open rows and columns (%s)" % [seed_value, lanes])


func test_open_lanes_counts_full_rows_and_columns() -> void:
	var grid := ArenaGrid.new()
	check_eq(MapGen.open_lanes(grid), Vector2i(ArenaGrid.HEIGHT - 2, ArenaGrid.WIDTH - 2), "empty map: all lanes open")
	grid.set_cell(Vector2i(3, 4), ArenaGrid.Cell.ROCK)
	grid.set_cell(Vector2i(5, 6), ArenaGrid.Cell.BRICK)
	check_eq(MapGen.open_lanes(grid), Vector2i(ArenaGrid.HEIGHT - 3, ArenaGrid.WIDTH - 3), "a rock closes its row and column, a brick does not")


func test_pirate_ships_sea_and_bridges() -> void:
	var doubles := 0
	for seed_value: int in SEEDS:
		var grid := _shared_map(MapGen.Kind.PIRATE, seed_value)
		var label := "pirate seed %d" % seed_value
		for x: int in range(1, ArenaGrid.WIDTH - 1):
			var cell := Vector2i(x, MapGen.SEA_ROW)
			if MapGen.BRIDGE_COLUMNS.has(x):
				check(not grid.is_indestructible(cell), "%s: bridge %s open" % [label, cell])
			else:
				check_eq(grid.get_cell(cell), ArenaGrid.Cell.SEA, "%s: sea at %s" % [label, cell])
		check_eq(grid.count(ArenaGrid.Cell.SEA), ArenaGrid.WIDTH - 2 - MapGen.BRIDGE_COLUMNS.size(), "%s: sea only in the middle row" % label)
		for cell: Vector2i in MapGen.pirate_open_cells():
			check(not grid.is_indestructible(cell), "%s: %s (bridge or in front of a cannon) open" % [label, cell])
		check(not grid.is_water(Vector2i(6, MapGen.SEA_ROW - 1)), "%s: the sea does not flow" % label)
		var chests := grid.count(ArenaGrid.Cell.TREE)
		check(chests == 1 or chests == 2, "%s: 1 or 2 chests (%d)" % [label, chests])
		if chests == 2:
			doubles += 1
	check(doubles > 0 and doubles < SEEDS / 2, "pirate: a second chest only sometimes (%d of %d)" % [doubles, SEEDS])
	for kind: MapGen.Kind in [MapGen.Kind.JUNGLE, MapGen.Kind.RIVER, MapGen.Kind.CHRISTMAS, MapGen.Kind.REEF]:
		check_eq(_shared_map(kind, 0).count(ArenaGrid.Cell.SEA), 0, "%s: no sea" % MapGen.NAMES[kind])


func test_christmas_is_symmetric() -> void:
	for seed_value: int in SEEDS:
		var grid := _shared_map(MapGen.Kind.CHRISTMAS, seed_value)
		check(grid.count(ArenaGrid.Cell.TREE) <= Tuning.MAX_BANANA_TREES, "christmas: at most %d trees" % Tuning.MAX_BANANA_TREES)
		check(grid.count(ArenaGrid.Cell.ROCK) >= Tuning.ROCK_COUNT - 4, "christmas: about as many rocks as the jungle")
		for y: int in ArenaGrid.HEIGHT:
			for x: int in ArenaGrid.WIDTH:
				var cell := Vector2i(x, y)
				check_eq(grid.get_cell(cell), grid.get_cell(MapGen.mirror_cell(cell)), "christmas seed %d: %s mirrored" % [seed_value, cell])
				check(not grid.is_water(cell), "christmas: no water")


func test_christmas_ponds() -> void:
	check(not MapGen.pond_spots().is_empty(), "some pond spots")
	var pond_cells := 2 * Tuning.POND_SIZE * Tuning.POND_SIZE
	var banned := {}
	for cell: Vector2i in MapGen.rock_free_cells() + ArenaGrid.spawn_safe_cells():
		banned[cell] = true
	for seed_value: int in SEEDS:
		var grid := _shared_map(MapGen.Kind.CHRISTMAS, seed_value)
		var label := "christmas seed %d" % seed_value
		var ice := 0
		for y: int in ArenaGrid.HEIGHT:
			for x: int in ArenaGrid.WIDTH:
				var cell := Vector2i(x, y)
				if not grid.is_ice(cell):
					continue
				ice += 1
				check(grid.is_ice(MapGen.mirror_cell(cell)), "%s: %s ice mirrored" % [label, cell])
				check_eq(grid.get_cell(cell), ArenaGrid.Cell.FLOOR, "%s: %s ice is open" % [label, cell])
				check(not banned.has(cell), "%s: %s ice off the spawn zones" % [label, cell])
				for direction: Vector2i in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
					check(not banned.has(cell + direction), "%s: %s ice a cell from the spawn zones" % [label, cell])
				check(x > 1 and y > 1 and x < ArenaGrid.WIDTH - 2 and y < ArenaGrid.HEIGHT - 2,
						"%s: %s ice a cell from the walls" % [label, cell])
		check_eq(ice, pond_cells, "%s: two ponds" % label)
	for kind: MapGen.Kind in [MapGen.Kind.JUNGLE, MapGen.Kind.RIVER, MapGen.Kind.PIRATE, MapGen.Kind.ZOO,
			MapGen.Kind.REEF]:
		check(not _shared_map(kind, 0).has_ice(), "%s: no ice" % MapGen.NAMES[kind])


func test_reef_keeps_vents_and_the_ring_open() -> void:
	for seed_value: int in SEEDS:
		var grid := _shared_map(MapGen.Kind.REEF, seed_value)
		var label := "reef seed %d" % seed_value
		for cell: Vector2i in MapGen.reef_open_cells():
			check_eq(grid.get_cell(cell), ArenaGrid.Cell.FLOOR, "%s: %s sand" % [label, cell])
		for y: int in range(1, ArenaGrid.HEIGHT - 1):
			for x: int in range(1, ArenaGrid.WIDTH - 1):
				if MapGen.is_reef_ring(Vector2i(x, y)):
					check_eq(grid.get_cell(Vector2i(x, y)), ArenaGrid.Cell.FLOOR, "%s: ring %d, %d" % [label, x, y])
		var sand := _sand_reach(grid, ArenaGrid.spawn_cells()[0])
		for spawn: Vector2i in ArenaGrid.spawn_cells():
			check(sand.has(spawn), "%s: %s on the open sand" % [label, spawn])
		for vent: Vector2i in Oxygen.CELLS:
			check(sand.has(vent), "%s: vent %s a walk from every spawn" % [label, vent])
		for y: int in ArenaGrid.HEIGHT:
			for x: int in ArenaGrid.WIDTH:
				var cell := Vector2i(x, y)
				check_eq(grid.get_cell(cell), grid.get_cell(MapGen.mirror_cell(cell)), "%s: %s mirrored" % [label, cell])
				check(not grid.is_water(cell) and not grid.is_ice(cell), "%s: no flow, no ice" % label)
		check_eq(grid.count(ArenaGrid.Cell.SEA), 0, "%s: no sea" % label)


func _sand_reach(grid: ArenaGrid, start: Vector2i) -> Dictionary[Vector2i, bool]:
	var seen: Dictionary[Vector2i, bool] = {start: true}
	var queue: Array[Vector2i] = [start]
	var head := 0
	while head < queue.size():
		var cell := queue[head]
		head += 1
		for direction: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
			var next := cell + direction
			if not seen.has(next) and grid.get_cell(next) == ArenaGrid.Cell.FLOOR:
				seen[next] = true
				queue.append(next)
	return seen


func test_connected_means_without_crossing_ice() -> void:
	var grid := ArenaGrid.new()
	for y: int in ArenaGrid.HEIGHT:
		for x: int in ArenaGrid.WIDTH:
			if x == 0 or y == 0 or x == ArenaGrid.WIDTH - 1 or y == ArenaGrid.HEIGHT - 1:
				grid.set_cell(Vector2i(x, y), ArenaGrid.Cell.WALL)
	check(MapGen.is_all_connected(grid), "open arena connected")
	for y: int in range(1, ArenaGrid.HEIGHT - 1):
		grid.set_ice(Vector2i(6, y), true)
	check(not MapGen.is_all_connected(grid), "a column of ice cuts the arena")


func test_same_seed_same_map() -> void:
	for kind: MapGen.Kind in MapGen.Kind.values():
		check_eq(_make(kind, 5).to_array(), _make(kind, 5).to_array(), "same seed")
		check(_make(kind, 5).to_array() != _make(kind, 6).to_array(), "different seeds differ")


func test_pick_kind_never_repeats() -> void:
	var rng := RandomNumberGenerator.new()
	var previous := -1
	for round_index: int in 20:
		var kind := MapGen.pick_kind(rng, previous)
		check(kind != previous, "new map each round")
		previous = kind


func test_pick_kind_only_allowed_maps() -> void:
	var rng := RandomNumberGenerator.new()
	var allowed: Array[int] = [MapGen.Kind.RIVER, MapGen.Kind.PIRATE]
	var previous := -1
	for round_index: int in 20:
		var kind := MapGen.pick_kind(rng, previous, allowed)
		check(allowed.has(kind), "only maps the host left on")
		check(kind != previous, "still a new map each round")
		previous = kind


func test_pick_kind_single_map_repeats() -> void:
	var rng := RandomNumberGenerator.new()
	var allowed: Array[int] = [MapGen.Kind.CHRISTMAS]
	check_eq(MapGen.pick_kind(rng, -1, allowed), MapGen.Kind.CHRISTMAS, "first round")
	check_eq(MapGen.pick_kind(rng, MapGen.Kind.CHRISTMAS, allowed), MapGen.Kind.CHRISTMAS,
			"the only map plays again")


func test_toggle_kind_keeps_one_map() -> void:
	var allowed := MapGen.toggle_kind(MapGen.all_kinds(), MapGen.Kind.JUNGLE)
	check(not allowed.has(MapGen.Kind.JUNGLE), "a tap turns a map off")
	check_eq(MapGen.toggle_kind(allowed, MapGen.Kind.JUNGLE), MapGen.all_kinds(), "a second tap turns it back on")
	var single: Array[int] = [MapGen.Kind.ZOO]
	check_eq(MapGen.toggle_kind(single, MapGen.Kind.ZOO), single, "the last map stays on")
	check_eq(MapGen.toggle_kind(single, 99), single, "an unknown map is ignored")


func test_rules_detect_bad_maps() -> void:
	var grid := _make(MapGen.Kind.JUNGLE, 3)
	for y: int in range(1, ArenaGrid.HEIGHT - 1):
		for x: int in range(1, ArenaGrid.WIDTH - 1):
			if grid.get_cell(Vector2i(x, y)) == ArenaGrid.Cell.ROCK:
				grid.set_cell(Vector2i(x, y), ArenaGrid.Cell.FLOOR)
	var square := grid.to_array()
	grid.set_cell(Vector2i(5, 4), ArenaGrid.Cell.ROCK)
	grid.set_cell(Vector2i(6, 4), ArenaGrid.Cell.ROCK)
	grid.set_cell(Vector2i(5, 5), ArenaGrid.Cell.ROCK)
	grid.set_cell(Vector2i(6, 5), ArenaGrid.Cell.ROCK)
	check(MapGen.has_solid_square(grid) and not MapGen.fits(grid), "2x2 rocks detected")
	grid = ArenaGrid.from_array(square)
	for x: int in range(1, ArenaGrid.WIDTH - 1):
		grid.set_cell(Vector2i(x, 5), ArenaGrid.Cell.ROCK)
	check(not MapGen.is_all_connected(grid), "cut map detected")
	grid = ArenaGrid.from_array(square)
	grid.set_cell(Vector2i(4, 1), ArenaGrid.Cell.ROCK)
	grid.set_cell(Vector2i(3, 2), ArenaGrid.Cell.ROCK)
	grid.set_cell(Vector2i(2, 3), ArenaGrid.Cell.ROCK)
	check_eq(MapGen.spawn_exits(grid, Vector2i(1, 1)), 1, "one exit left")
	check(not MapGen.fits(grid), "corner with one exit refused")


func test_no_long_rock_lines() -> void:
	var grid := _make(MapGen.Kind.JUNGLE, 3)
	check(MapGen.fits(grid), "generated map fits")
	for y: int in range(1, ArenaGrid.HEIGHT - 1):
		for x: int in range(1, ArenaGrid.WIDTH - 1):
			if grid.get_cell(Vector2i(x, y)) == ArenaGrid.Cell.ROCK:
				grid.set_cell(Vector2i(x, y), ArenaGrid.Cell.FLOOR)
	for x: int in range(5, 8):
		grid.set_cell(Vector2i(x, 5), ArenaGrid.Cell.ROCK)
	check(not MapGen.fits(grid), "3 rocks in a row refused")
