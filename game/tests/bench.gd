extends SceneTree
## Micro benchmarks for the rules layer. Run: godot --headless -s tests/bench.gd
## Deterministic inputs; each bench runs RUNS times and the fastest run is kept (less noise).
## Compare numbers on the same machine only.

const FRAMES := 600
const BOTS := 3
const RUNS := 3

var _best: Dictionary[String, PackedInt64Array] = {}


func _initialize() -> void:
	for run: int in RUNS:
		_bench_bots()
		_bench_danger_map()
		_bench_movement()
		_bench_map_gen()
	for label: String in _best:
		_print(label, _best[label])
	quit()


func _free_cells(grid: ArenaGrid) -> Array[Vector2i]:
	var free: Array[Vector2i] = []
	for y: int in ArenaGrid.HEIGHT:
		for x: int in ArenaGrid.WIDTH:
			if grid.get_cell(Vector2i(x, y)) == ArenaGrid.Cell.FLOOR and not grid.is_water(Vector2i(x, y)):
				free.append(Vector2i(x, y))
	return free


func _open_grid() -> ArenaGrid:
	var rng := RandomNumberGenerator.new()
	rng.seed = 3
	var grid := MapGen.generate(MapGen.Kind.RIVER, rng)
	for y: int in ArenaGrid.HEIGHT:  # thin the bricks so blasts reach far
		for x: int in ArenaGrid.WIDTH:
			if grid.get_cell(Vector2i(x, y)) == ArenaGrid.Cell.BRICK and (x + y) % 3 == 0:
				grid.set_cell(Vector2i(x, y), ArenaGrid.Cell.FLOOR)
	return grid


func _bench_bots() -> void:
	var grid := _open_grid()
	var free := _free_cells(grid)
	var spawns := ArenaGrid.spawn_cells()
	var brains: Array[BotBrain] = []
	for i: int in BOTS:
		var brain := BotBrain.new(BotBrain.Level.HARD)
		brain.set_seed(i)
		brains.append(brain)
	var samples := PackedInt64Array()
	for frame: int in FRAMES:
		for i: int in BOTS:
			var snapshot := BotBrain.Snapshot.new()
			snapshot.grid = grid
			snapshot.me_id = -(i + 1)
			snapshot.position = ArenaGrid.cell_to_world(free[(i * 37 + frame / 20) % free.size()])
			snapshot.flame_range = 4
			snapshot.bombs_left = 3
			snapshot.can_push = true
			for k: int in 8:
				var cell := free[(k * 13 + i) % free.size()]
				snapshot.add_bomb(k, cell, 5, fmod(8.0 - frame / 60.0 + k * 0.5, 4.0), -9, 0.0)
			for j: int in BOTS:
				if j != i:
					snapshot.add_enemy(-(j + 1), ArenaGrid.cell_to_world(spawns[j]), Vector2i.DOWN)
			var start := Time.get_ticks_usec()
			brains[i].update(snapshot, 1.0 / 60.0)
			samples.append(Time.get_ticks_usec() - start)
	_report("bot update (Hard, 8 bombs)", samples)


func _bench_danger_map() -> void:
	var grid := _open_grid()
	var free := _free_cells(grid)
	var bombs: Dictionary[Vector2i, BotBrain.BombInfo] = {}
	for k: int in 8:
		var info := BotBrain.BombInfo.new()
		info.cell = free[(k * 11) % free.size()]
		info.flame_range = 5
		info.time_left = 1.0 + k * 0.3
		info.drift_left = 0.0
		bombs[info.cell] = info
	var samples := PackedInt64Array()
	for i: int in 1000:
		var start := Time.get_ticks_usec()
		BotBrain.danger_map(grid, bombs, {}, {}, {})
		samples.append(Time.get_ticks_usec() - start)
	_report("danger_map (8 bombs)", samples)


func _bench_movement() -> void:
	var grid := _open_grid()
	var is_solid := Movement.solid_check(grid, {})
	var free := _free_cells(grid)
	var directions: Array[Vector2i] = [Vector2i.RIGHT, Vector2i.DOWN, Vector2i.LEFT, Vector2i.UP]
	var samples := PackedInt64Array()
	for i: int in 5000:
		var position := ArenaGrid.cell_to_world(free[i % free.size()]) + Vector2(3.0, -2.0)
		var start := Time.get_ticks_usec()
		Movement.move(position, directions[i % 4], 4.0, is_solid)
		samples.append(Time.get_ticks_usec() - start)
	_report("Movement.move", samples)


func _bench_map_gen() -> void:
	var samples := PackedInt64Array()
	for i: int in 60:
		var rng := RandomNumberGenerator.new()
		rng.seed = i
		var start := Time.get_ticks_usec()
		MapGen.generate(i % MapGen.Kind.size() as MapGen.Kind, rng)
		samples.append(Time.get_ticks_usec() - start)
	_report("MapGen.generate", samples)


func _report(label: String, samples: PackedInt64Array) -> void:
	if not _best.has(label) or _average(samples) < _average(_best[label]):
		_best[label] = samples


func _average(samples: PackedInt64Array) -> float:
	var total := 0
	for value: int in samples:
		total += value
	return float(total) / samples.size()


func _print(label: String, samples: PackedInt64Array) -> void:
	var sorted := samples.duplicate()
	sorted.sort()
	print("BENCH %-28s avg %7.1f us   p99 %6d us   max %6d us" % [label,
			_average(sorted), sorted[int(sorted.size() * 0.99)], sorted[-1]])
