extends "res://tests/test_case.gd"
## BotBrain: danger, escapes and goals, checked in a tiny headless simulation.

const DT := 1.0 / 30.0
const ME := -1


## Arena with border walls and the classic pillars, no bricks.
func _open_arena() -> ArenaGrid:
	var grid := ArenaGrid.new()
	for y: int in ArenaGrid.HEIGHT:
		for x: int in ArenaGrid.WIDTH:
			var border := x == 0 or y == 0 or x == ArenaGrid.WIDTH - 1 or y == ArenaGrid.HEIGHT - 1
			if border or (x % 2 == 0 and y % 2 == 0):
				grid.set_cell(Vector2i(x, y), ArenaGrid.Cell.WALL)
	return grid


## Arena made only of walls, with the given cells set to floor.
func _closed_arena(floor_cells: Array[Vector2i]) -> ArenaGrid:
	var grid := ArenaGrid.new()
	for y: int in ArenaGrid.HEIGHT:
		for x: int in ArenaGrid.WIDTH:
			grid.set_cell(Vector2i(x, y), ArenaGrid.Cell.WALL)
	for cell: Vector2i in floor_cells:
		grid.set_cell(cell, ArenaGrid.Cell.FLOOR)
	return grid


func _brain() -> BotBrain:
	var brain := BotBrain.new()
	brain.set_seed(7)
	brain.reaction_min = 0.0
	brain.reaction_max = 0.0
	brain.mistakes = false
	return brain


## Minimal match: one bot, bombs, flames, power-ups, using the real rules.
class Sim:
	extends RefCounted
	var grid: ArenaGrid
	var brain: BotBrain
	var position := Vector2.ZERO
	## cell -> [range, time left, owner, id]
	var bombs: Dictionary[Vector2i, Array] = {}
	var flames: Dictionary[Vector2i, float] = {}
	var power_ups: Dictionary[Vector2i, int] = {}
	var ignored: Array[Vector2i] = []
	var capacity := 1
	var flame_range := 2
	var alive := true
	var drops := 0
	var picked := 0
	var explosions := 0
	var broken_bricks := 0
	## Cells the bot's centre was in while they burned.
	var burnt_visits: Array[Vector2i] = []
	var _next_id := 1

	func add_bomb(cell: Vector2i, time_left: float, owner: int, bomb_range := 2) -> void:
		bombs[cell] = [bomb_range, time_left, owner, _next_id]
		_next_id += 1

	func own_bombs() -> int:
		var count := 0
		for cell: Vector2i in bombs:
			if int(bombs[cell][2]) == ME:
				count += 1
		return count

	func step(delta: float) -> void:
		var snap := BotBrain.Snapshot.new()
		snap.grid = grid
		snap.me_id = ME
		snap.position = position
		snap.bombs_left = capacity - own_bombs()
		snap.flame_range = flame_range
		snap.flames = flames.duplicate()
		snap.power_ups = power_ups.duplicate()
		for cell: Vector2i in bombs:
			var info: Array = bombs[cell]
			snap.add_bomb(int(info[3]), cell, int(info[0]), float(info[1]), int(info[2]))
		var intent := brain.update(snap, delta)

		if intent.direction != Vector2i.ZERO:
			var distance := minf(snap.speed * ArenaGrid.CELL_SIZE * delta, intent.max_distance)
			position = Movement.move(position, intent.direction, distance,
					Movement.solid_check(grid, bombs), ignored)
			ignored = Movement.still_overlapping(position, ignored)
		var cell := ArenaGrid.world_to_cell(position)
		if intent.drop_bomb and not bombs.has(cell) and own_bombs() < capacity:
			add_bomb(cell, Tuning.BOMB_FUSE, ME, flame_range)
			ignored.append(cell)
			drops += 1

		for flame_cell: Vector2i in flames.keys():
			flames[flame_cell] -= delta
			if flames[flame_cell] <= 0.0:
				flames.erase(flame_cell)
		var expired: Array[Vector2i] = []
		for bomb_cell: Vector2i in bombs:
			bombs[bomb_cell][1] = float(bombs[bomb_cell][1]) - delta
			if float(bombs[bomb_cell][1]) <= 0.0:
				expired.append(bomb_cell)
		if not expired.is_empty():
			var ranges: Dictionary[Vector2i, int] = {}
			for bomb_cell: Vector2i in bombs:
				ranges[bomb_cell] = int(bombs[bomb_cell][0])
			var result := Explosion.compute(grid, ranges, expired)
			explosions += 1
			for bomb_cell: Vector2i in result.exploded_bombs:
				bombs.erase(bomb_cell)
			for brick: Vector2i in result.destroyed_bricks:
				grid.set_cell(brick, ArenaGrid.Cell.FLOOR)
				broken_bricks += 1
			for flame_cell: Vector2i in result.flames:
				flames[flame_cell] = Tuning.FLAME_LIFETIME
				power_ups.erase(flame_cell)
		if flames.has(cell):
			alive = false
			if not burnt_visits.has(cell):
				burnt_visits.append(cell)
		if power_ups.has(cell):
			power_ups.erase(cell)
			picked += 1

	func run(seconds: float) -> void:
		var elapsed := 0.0
		while elapsed < seconds and alive:
			step(DT)
			elapsed += DT


func _sim(grid: ArenaGrid, cell: Vector2i) -> Sim:
	var sim := Sim.new()
	sim.grid = grid
	sim.brain = _brain()
	sim.position = ArenaGrid.cell_to_world(cell)
	return sim


func test_danger_map_chain_and_flames() -> void:
	var grid := _open_arena()
	var first := BotBrain.BombInfo.new()
	first.cell = Vector2i(1, 1)
	first.flame_range = 2
	first.time_left = 1.0
	var second := BotBrain.BombInfo.new()
	second.cell = Vector2i(3, 1)
	second.flame_range = 2
	second.time_left = 3.0
	var bombs: Dictionary[Vector2i, BotBrain.BombInfo] = {first.cell: first, second.cell: second}
	var flames: Dictionary[Vector2i, float] = {Vector2i(9, 9): 0.3}
	var danger := BotBrain.danger_map(grid, bombs, flames)
	check_near(danger[Vector2i(5, 1)].x, 1.0, "chained bomb explodes with the first one")
	check_near(danger[Vector2i(9, 9)].y, 0.3, "burning cell is dangerous until it ends")
	check(not danger.has(Vector2i(1, 5)), "cell out of reach is safe")


func test_escapes_own_bomb() -> void:
	var sim := _sim(_open_arena(), Vector2i(1, 1))
	sim.add_bomb(Vector2i(1, 1), Tuning.BOMB_FUSE, ME)
	sim.ignored.append(Vector2i(1, 1))
	sim.run(Tuning.BOMB_FUSE + 1.0)
	check(sim.explosions >= 1, "the bomb exploded")
	check(sim.alive, "the bot escaped its own bomb")


func test_escapes_enemy_bomb() -> void:
	var sim := _sim(_open_arena(), Vector2i(5, 3))
	sim.add_bomb(Vector2i(5, 1), 1.5, 2, 3)
	sim.run(2.5)
	check(sim.explosions >= 1, "the bomb exploded")
	check(sim.alive, "the bot left the blast line in time")


func test_never_walks_through_flames() -> void:
	# Corridor y = 1 from x = 1 to 7; the power-up is behind a burning cell.
	var cells: Array[Vector2i] = []
	for x: int in range(1, 8):
		cells.append(Vector2i(x, 1))
	var sim := _sim(_closed_arena(cells), Vector2i(1, 1))
	sim.flames[Vector2i(3, 1)] = 0.6
	sim.power_ups[Vector2i(5, 1)] = PowerUp.Kind.BOMB
	sim.run(4.0)
	check(sim.burnt_visits.is_empty(), "never inside a burning cell")
	check(sim.alive, "still alive")
	check_eq(sim.picked, 1, "took the power-up once the flame was out")


func test_no_bomb_without_escape() -> void:
	# Dead end: two free cells and a brick, all within the blast.
	var cells: Array[Vector2i] = [Vector2i(1, 1), Vector2i(2, 1)]
	var grid := _closed_arena(cells)
	grid.set_cell(Vector2i(3, 1), ArenaGrid.Cell.BRICK)
	var sim := _sim(grid, Vector2i(1, 1))
	sim.run(3.0)
	check_eq(sim.drops, 0, "no bomb in a dead end")
	check(sim.alive, "still alive")


func test_picks_up_adjacent_power_up() -> void:
	var sim := _sim(_open_arena(), Vector2i(1, 1))
	sim.power_ups[Vector2i(2, 1)] = PowerUp.Kind.FLAME
	sim.run(1.5)
	check_eq(sim.picked, 1, "power-up taken")


func test_bombs_adjacent_brick_when_safe() -> void:
	var grid := _open_arena()
	grid.set_cell(Vector2i(2, 1), ArenaGrid.Cell.BRICK)
	var sim := _sim(grid, Vector2i(1, 1))
	sim.run(1.0)
	check_eq(sim.drops, 1, "bomb dropped next to the brick")
	sim.run(Tuning.BOMB_FUSE + 0.5)
	check_eq(sim.broken_bricks, 1, "brick broken")
	check(sim.alive, "the bot survived its bomb")


func test_bombs_enemy_in_line() -> void:
	var sim := _sim(_open_arena(), Vector2i(1, 1))
	var drops_seen := 0
	for attempt: int in 20:
		var snap := BotBrain.Snapshot.new()
		snap.grid = sim.grid
		snap.me_id = ME
		snap.position = sim.position
		snap.enemies = [ArenaGrid.cell_to_world(Vector2i(3, 1))]
		var intent := sim.brain.update(snap, 0.1)
		if intent.drop_bomb:
			drops_seen += 1
			break
	check_eq(drops_seen, 1, "bombs an enemy two cells away in line")


func test_traps_enemy_in_dead_end() -> void:
	# Corridor y = 1, x = 1..4, closed on the left: the enemy at (1, 1) cannot get out.
	var cells: Array[Vector2i] = [Vector2i(1, 1), Vector2i(2, 1), Vector2i(3, 1), Vector2i(4, 1),
			Vector2i(4, 2), Vector2i(4, 3)]
	var brain := _brain()
	var snap := BotBrain.Snapshot.new()
	snap.grid = _closed_arena(cells)
	snap.me_id = ME
	snap.position = ArenaGrid.cell_to_world(Vector2i(3, 1))
	snap.enemies = [ArenaGrid.cell_to_world(Vector2i(1, 1))]
	var dropped := false
	for attempt: int in 10:
		dropped = dropped or brain.update(snap, 0.1).drop_bomb
	check(dropped, "bombs an enemy stuck in a dead end")


func test_plays_a_brick_arena_without_dying() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	var sim := _sim(ArenaGrid.generate(rng), ArenaGrid.spawn_cells()[0])
	sim.capacity = 2
	sim.run(20.0)
	check(sim.alive, "alone on a full arena for 20 s without dying")
	check(sim.broken_bricks >= 4, "broke bricks (%d)" % sim.broken_bricks)


func test_every_level_constructs() -> void:
	for level: int in [BotBrain.Level.EASY, BotBrain.Level.NORMAL, BotBrain.Level.HARD]:
		var brain := BotBrain.new(level)
		check_eq(brain.level, level, "level %d kept" % level)
	check_eq(BotBrain.new().level, BotBrain.Level.NORMAL, "Normal by default")


func test_hard_never_bombs_without_escape() -> void:
	var cells: Array[Vector2i] = [Vector2i(1, 1), Vector2i(2, 1)]
	var grid := _closed_arena(cells)
	grid.set_cell(Vector2i(3, 1), ArenaGrid.Cell.BRICK)
	var sim := _sim(grid, Vector2i(1, 1))
	sim.brain = BotBrain.new(BotBrain.Level.HARD)
	sim.brain.set_seed(3)
	sim.run(5.0)
	check_eq(sim.drops, 0, "Hard: no bomb in a dead end")
	check(sim.alive, "Hard: still alive")


## Seconds until a bot, standing by an enemy bomb, starts to flee.
func _reaction_time(level: BotBrain.Level, seed_value: int) -> float:
	var grid := _open_arena()
	var brain := BotBrain.new(level)
	brain.set_seed(seed_value)
	var elapsed := 0.0
	while elapsed < 5.0:
		var snap := BotBrain.Snapshot.new()
		snap.grid = grid
		snap.me_id = ME
		snap.position = ArenaGrid.cell_to_world(Vector2i(1, 1))
		snap.add_bomb(1, Vector2i(2, 1), 2, Tuning.BOMB_FUSE - elapsed, 99)
		brain.update(snap, DT)
		if brain.goal() == BotBrain.Goal.ESCAPE:
			return elapsed
		elapsed += DT
	return elapsed


func test_easy_reacts_slower_than_hard() -> void:
	var easy := 0.0
	var hard := 0.0
	for seed_value: int in range(1, 21):
		easy += _reaction_time(BotBrain.Level.EASY, seed_value)
		hard += _reaction_time(BotBrain.Level.HARD, seed_value)
	check(easy > hard * 2.0, "Easy %.2f s vs Hard %.2f s (sum of 20)" % [easy, hard])
