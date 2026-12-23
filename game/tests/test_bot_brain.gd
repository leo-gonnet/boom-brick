extends "res://tests/test_case.gd"

const ArenaHelper := preload("res://tests/arena_helper.gd")

const DT := 1.0 / 30.0
const ME := -1


func _open_arena() -> ArenaGrid:
	var grid := ArenaGrid.new()
	for y: int in ArenaGrid.HEIGHT:
		for x: int in ArenaGrid.WIDTH:
			var border := x == 0 or y == 0 or x == ArenaGrid.WIDTH - 1 or y == ArenaGrid.HEIGHT - 1
			if border or (x % 2 == 0 and y % 2 == 0):
				grid.set_cell(Vector2i(x, y), ArenaGrid.Cell.WALL)
	return grid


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


class Sim:
	extends RefCounted
	var grid: ArenaGrid
	var brain: BotBrain
	var position := Vector2.ZERO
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
	var trees_hit := 0
	var wet_at_blast := false
	var burnt_visits: Array[Vector2i] = []
	var item := PowerUp.Kind.NONE
	var item_uses := 0
	var confused := false
	var enemies: Array[Vector2] = []
	var enemy_items: Array[PowerUp.Kind] = []
	var enemy_facings: Array[Vector2i] = []
	var mines: Dictionary[Vector2i, bool] = {}
	var facing := Vector2i.DOWN
	var frozen := 0.0
	var slide := Vector2i.ZERO
	var slid := false
	var action := PowerUp.Kind.NONE
	var uses := 0
	var unsafe_uses := 0
	var dart_hits := 0
	var smashes := 0
	var hammer_kills := 0
	var stepped_on_mine := false
	var bomb_while_holding := 0
	var water_moves := 0
	var water_turns := 0
	var pineapples: Array[Array] = []
	var pineapple_blasts := 0
	var self_blasts := 0
	var enemy_hits := 0
	var refill := false
	var reef := false
	var vent_armed := false
	var bubble := 0.0
	var rides := 0
	var sudden_death_at := INF
	var time := 0.0
	var closed := 0
	var crushed_at := -1
	var _order := SuddenDeath.closing_order(SuddenDeath.centre_area())
	var _last_direction := Vector2i.ZERO
	var _next_id := 1

	func give(kind: PowerUp.Kind) -> void:
		item = kind
		item_uses = PowerUp.ITEM_USES[kind]

	func add_enemy(cell: Vector2i, enemy_item := PowerUp.Kind.NONE, enemy_facing := Vector2i.DOWN) -> void:
		enemies.append(ArenaGrid.cell_to_world(cell))
		enemy_items.append(enemy_item)
		enemy_facings.append(enemy_facing)

	func add_bomb(cell: Vector2i, time_left: float, owner: int, bomb_range := 2) -> void:
		bombs[cell] = [bomb_range, time_left, owner, _next_id, 0.0]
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
		snap.item = item
		snap.item_uses = item_uses
		snap.confused = confused
		snap.speed = Tuning.CONFUSED_SPEED if confused else Tuning.BASE_SPEED
		snap.frozen_left = maxf(frozen, bubble)
		snap.vent_armed = vent_armed
		if reef:
			for vent: int in Tunnels.CELLS.size():
				var window := Tunnels.shown_window(vent, time, sudden_death_at)
				if window.x < INF:
					snap.tunnels[Tunnels.CELLS[vent]] = window
		snap.sliding = slide != Vector2i.ZERO
		for index: int in enemies.size():
			snap.add_enemy(index + 1, enemies[index], enemy_facings[index], enemy_items[index])
		for mine_cell: Vector2i in mines:
			snap.add_mine(mine_cell, flame_range, mines[mine_cell])
		for cell: Vector2i in bombs:
			var info: Array = bombs[cell]
			snap.add_bomb(int(info[3]), cell, int(info[0]), float(info[1]), int(info[2]), float(info[4]))
		for pineapple: Array in pineapples:
			snap.add_pineapple(pineapple[0], int(pineapple[1]), float(pineapple[2]))
		if time >= sudden_death_at - BotBrain.CLOSING_HORIZON:
			snap.hurry = time >= sudden_death_at
			for index: int in range(closed, _order.size()):
				snap.closing[_order[index]] = SuddenDeath.land_time(index, sudden_death_at) - time
		var intent := brain.update(snap, delta)
		if grid.is_water(ArenaGrid.world_to_cell(position)) and intent.direction != Vector2i.ZERO:
			water_moves += 1
			if _last_direction != Vector2i.ZERO and intent.direction != _last_direction:
				water_turns += 1
		_last_direction = intent.direction

		var walk := Vector2i.ZERO
		if bubble > 0.0:
			_ride(delta)
		elif frozen > 0.0:
			frozen -= delta
			if frozen <= 0.0:
				_finish_action()
		elif intent.use_item:
			_use_item(intent.face)
		elif slide != Vector2i.ZERO:
			var distance := Ice.SPEED_PIXELS * delta
			var before := position
			position = Movement.move(position, slide, distance, Movement.solid_check(grid, bombs), ignored)
			if Ice.slide_ended(grid, before, position, distance):
				slide = Vector2i.ZERO
			ignored = Movement.still_overlapping(position, ignored)
		elif intent.direction != Vector2i.ZERO:
			var distance := minf(snap.speed * ArenaGrid.CELL_SIZE * delta, intent.max_distance)
			var before := position
			position = Movement.move(position, intent.direction, distance,
					Movement.solid_check(grid, bombs), ignored)
			if position != before:
				walk = intent.direction
				if Ice.is_on_ice(grid, position):
					slide = intent.direction
					slid = true
			ignored = Movement.still_overlapping(position, ignored)
		position = Conveyor.drift(grid, position, delta, Movement.solid_check(grid, bombs), ignored,
				walk, snap.speed)
		ignored = Movement.still_overlapping(position, ignored)
		time += delta
		_close_cells()
		if reef and bubble <= 0.0:
			_enter_vent()
		var cell := ArenaGrid.world_to_cell(position)
		if intent.drop_bomb and item != PowerUp.Kind.NONE:
			bomb_while_holding += 1
		elif intent.drop_bomb and not bombs.has(cell) and own_bombs() < capacity:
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
			bombs[bomb_cell][4] = float(bombs[bomb_cell][4]) - delta
			if float(bombs[bomb_cell][1]) <= 0.0 and float(bombs[bomb_cell][4]) <= 0.0:
				expired.append(bomb_cell)
		var landed: Array[Array] = []
		for pineapple: Array in pineapples:
			pineapple[2] = float(pineapple[2]) - delta
			if float(pineapple[2]) <= 0.0:
				landed.append(pineapple)
		for pineapple: Array in landed:
			pineapples.erase(pineapple)
			expired.append(pineapple[0])
		if not expired.is_empty():
			var ranges: Dictionary[Vector2i, int] = {}
			for mine_cell: Vector2i in mines:
				ranges[mine_cell] = flame_range
			for bomb_cell: Vector2i in bombs:
				ranges[bomb_cell] = int(bombs[bomb_cell][0])
			for pineapple: Array in landed:
				ranges[pineapple[0]] = maxi(ranges.get(pineapple[0], 0), int(pineapple[1]))
			var result := Explosion.compute(grid, ranges, expired)
			if not landed.is_empty():
				pineapple_blasts += 1
				if result.has_flame(cell):
					self_blasts += 1
				for enemy: Vector2 in enemies:
					if result.has_flame(ArenaGrid.world_to_cell(enemy)):
						enemy_hits += 1
			for mine_cell: Vector2i in result.exploded_bombs:
				mines.erase(mine_cell)
			explosions += 1
			wet_at_blast = wet_at_blast or grid.is_water(cell)
			for bomb_cell: Vector2i in result.exploded_bombs:
				bombs.erase(bomb_cell)
			for brick: Vector2i in result.destroyed_bricks:
				grid.set_cell(brick, ArenaGrid.Cell.FLOOR)
				broken_bricks += 1
			for tree: Vector2i in result.hit_trees:
				grid.set_cell(tree, ArenaGrid.Cell.TREE_EMPTY)
				trees_hit += 1
			for flame_cell: Vector2i in result.flames:
				flames[flame_cell] = Tuning.FLAME_LIFETIME
				power_ups.erase(flame_cell)
		_drift_bombs()
		if flames.has(cell):
			alive = false
			if not burnt_visits.has(cell):
				burnt_visits.append(cell)
		if power_ups.has(cell):
			power_ups.erase(cell)
			picked += 1
		for mine_cell: Vector2i in mines:
			if mines[mine_cell] and mine_cell == cell:
				stepped_on_mine = true
				alive = false
			mines[mine_cell] = mines[mine_cell] or mine_cell != cell

	func _enter_vent() -> void:
		vent_armed = vent_armed or not Tunnels.is_vent(ArenaGrid.world_to_cell(position))
		if vent_armed and Tunnels.catches(position, time, sudden_death_at,
				func(cell: Vector2i) -> bool: return _corks(cell) or flames.has(cell)):
			bubble = Tuning.BUBBLE_TIME
			vent_armed = false
			position = ArenaGrid.cell_to_world(ArenaGrid.world_to_cell(position))

	func _ride(delta: float) -> void:
		bubble -= delta
		var exit := Tunnels.exit_of(ArenaGrid.world_to_cell(position))
		if bubble <= 0.0 and not _corks(exit):
			position = ArenaGrid.cell_to_world(exit)
			ignored.clear()
			rides += 1

	func _corks(cell: Vector2i) -> bool:
		return bombs.has(cell) or grid.is_solid(cell)

	func _close_cells() -> void:
		while closed < _order.size() and time >= SuddenDeath.land_time(closed, sudden_death_at):
			var block := _order[closed]
			closed += 1
			if SuddenDeath.hit(position, block) == SuddenDeath.Hit.KILL and alive:
				alive = false
				crushed_at = closed
			grid.set_cell(block, ArenaGrid.Cell.STONE)
			grid.set_flow(block, Vector2i.ZERO)
			if bombs.has(block):
				bombs[block][1] = 0.0
				bombs[block][4] = 0.0
			power_ups.erase(block)
			ignored.erase(block)
			position = SuddenDeath.push_out(position, block, Movement.solid_check(grid, bombs))

	func _use_item(face: Vector2i) -> void:
		if item == PowerUp.Kind.NONE:
			return
		if face != Vector2i.ZERO:
			facing = face
		var cell := ArenaGrid.world_to_cell(position)
		var infos: Dictionary[Vector2i, BotBrain.BombInfo] = {}
		for bomb_cell: Vector2i in bombs:
			var info := BotBrain.BombInfo.new()
			info.cell = bomb_cell
			info.flame_range = int(bombs[bomb_cell][0])
			info.time_left = float(bombs[bomb_cell][1])
			infos[bomb_cell] = info
		if BotBrain.danger_map(grid, infos, flames).has(cell):
			unsafe_uses += 1
		uses += 1
		action = item
		if item == PowerUp.Kind.MINE:
			if Items.can_bury(grid, cell, bombs, mines, flames):
				mines[cell] = false
		elif item == PowerUp.Kind.BLOWGUN:
			_shoot_dart(cell)
			frozen = Tuning.BLOW_TIME
		elif item == PowerUp.Kind.PINEAPPLE:
			pineapples.append([Items.pineapple_landing(grid, cell, facing), flame_range, Tuning.PINEAPPLE_FLIGHT])
			frozen = Tuning.THROW_TIME
			if refill:
				return
		else:
			frozen = Tuning.HAMMER_WINDUP
		item_uses -= 1
		if item_uses <= 0:
			item = PowerUp.Kind.NONE

	func _enemy_positions() -> Dictionary[int, Vector2]:
		var players: Dictionary[int, Vector2] = {}
		for index: int in enemies.size():
			players[index + 1] = enemies[index]
		return players

	func _shoot_dart(cell: Vector2i) -> void:
		var hit := Items.trace_dart(grid, Items.dart_start(position, facing), facing, 20.0 * ArenaGrid.CELL_SIZE,
				bombs, _enemy_positions(), cell)
		if hit.victim != 0:
			dart_hits += 1

	func _finish_action() -> void:
		var cell := ArenaGrid.world_to_cell(position)
		var players := _enemy_positions()
		if action == PowerUp.Kind.HAMMER:
			var target := Items.hammer_target(cell, facing)
			if Items.hammer_smash(grid, target) != Items.Smash.NOTHING:
				grid.set_cell(target, ArenaGrid.Cell.FLOOR)
				smashes += 1
			hammer_kills += Items.hammer_victims(position, facing, players).size()
		action = PowerUp.Kind.NONE

	func _drift_bombs() -> void:
		var is_bomb := func(target: Vector2i) -> bool: return bombs.has(target)
		for bomb_cell: Vector2i in bombs.keys():
			var info: Array = bombs[bomb_cell]
			if float(info[4]) > 0.0 or float(info[1]) <= 0.0:
				continue
			var next := Conveyor.next_cell(grid, bomb_cell, is_bomb)
			if next == bomb_cell:
				continue
			bombs.erase(bomb_cell)
			info[4] = 1.0 / Conveyor.SPEED
			bombs[next] = info
			ignored.erase(bomb_cell)
			if Movement.overlapping_cells(position).has(next):
				ignored.append(next)

	func run(seconds: float) -> void:
		var elapsed := 0.0
		while elapsed < seconds and alive:
			step(DT)
			elapsed += DT


func _river_arena() -> ArenaGrid:
	var grid := _closed_arena([])
	for y: int in range(1, ArenaGrid.HEIGHT - 1):
		for x: int in range(1, ArenaGrid.WIDTH - 1):
			grid.set_cell(Vector2i(x, y), ArenaGrid.Cell.FLOOR)
	var loop := MapGen.river_cells()
	for index: int in loop.size():
		grid.set_flow(loop[index], loop[(index + 1) % loop.size()] - loop[index])
	return grid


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
	check_near(danger[Vector2i(5, 1)][0].x, 1.0, "chained bomb explodes with the first one")
	check_near(danger[Vector2i(9, 9)][0].y, 0.3, "burning cell is dangerous until it ends")
	check(not danger.has(Vector2i(1, 5)), "cell out of reach is safe")


func test_danger_map_blind_to_chain() -> void:
	var first := BotBrain.BombInfo.new()
	first.cell = Vector2i(1, 1)
	first.flame_range = 2
	first.time_left = 1.0
	var second := BotBrain.BombInfo.new()
	second.cell = Vector2i(3, 1)
	second.flame_range = 2
	second.time_left = 3.0
	second.chains = false
	var bombs: Dictionary[Vector2i, BotBrain.BombInfo] = {first.cell: first, second.cell: second}
	var danger := BotBrain.danger_map(_open_arena(), bombs, {})
	check_near(danger[Vector2i(5, 1)][0].x, 3.0, "the unseen chain: second bomb at its own time")
	check_near(danger[Vector2i(2, 1)][0].x, 1.0, "first blast still seen")


func _seen_bombs(level: BotBrain.Level, owner: int, bomb_range := 3) -> Array[BotBrain.BombInfo]:
	var seen: Array[BotBrain.BombInfo] = []
	for seed_value: int in 40:
		var brain := BotBrain.new(level)
		brain.set_seed(seed_value)
		brain.reaction_min = 0.0
		brain.reaction_max = 0.0
		brain._profile.late_chance = 0.0
		brain._profile.late_max_chance = 0.0
		var snap := BotBrain.Snapshot.new()
		snap.grid = _open_arena()
		snap.me_id = ME
		snap.position = ArenaGrid.cell_to_world(Vector2i(1, 5))
		snap.add_bomb(1, Vector2i(5, 5), bomb_range, 3.0, owner)
		brain.update(snap, DT)
		seen.append(brain._bombs[Vector2i(5, 5)])
	return seen


func _keeper_notice_time(level: BotBrain.Level, seed_value: int) -> float:
	var brain := BotBrain.new(level)
	brain.set_seed(seed_value)
	var snap := BotBrain.Snapshot.new()
	snap.grid = _open_arena()
	snap.me_id = ME
	snap.position = ArenaGrid.cell_to_world(Vector2i(5, 5))
	snap.keeper_post = Vector2i(0, 5)
	var time := 0.0
	while brain._keeper_darts.is_empty() and time < 5.0:
		brain.update(snap, DT)
		time += DT
	return time


func test_bots_notice_the_keeper_row_by_level() -> void:
	for seed_value: int in 10:
		var easy := _keeper_notice_time(BotBrain.Level.EASY, seed_value)
		var hard := _keeper_notice_time(BotBrain.Level.HARD, seed_value)
		var easy_profile := BotProfile.for_level(BotBrain.Level.EASY)
		var hard_profile := BotProfile.for_level(BotBrain.Level.HARD)
		check(easy >= easy_profile.keeper_reaction_min - DT and easy <= easy_profile.keeper_reaction_max + 2.0 * DT,
				"seed %d: easy notices late (%.2f s)" % [seed_value, easy])
		check(hard <= hard_profile.keeper_reaction_max + 2.0 * DT, "seed %d: hard notices fast (%.2f s)" % [seed_value, hard])


func test_keeper_row_is_danger_past_blocks() -> void:
	var brain := _brain()
	brain._profile.keeper_reaction_min = 0.0
	brain._profile.keeper_reaction_max = 0.0
	var snap := BotBrain.Snapshot.new()
	snap.grid = _open_arena()
	snap.grid.set_cell(Vector2i(3, 5), ArenaGrid.Cell.ROCK)
	snap.me_id = ME
	snap.position = ArenaGrid.cell_to_world(Vector2i(5, 3))
	snap.keeper_post = Vector2i(0, 5)
	brain.update(snap, DT)
	var danger := BotBrain.danger_map(snap.grid, brain._bombs, snap.flames, {}, {}, brain._keeper_darts)
	check(danger.has(Vector2i(1, 5)), "in front of him")
	check(danger.has(Vector2i(8, 5)), "past the rock")
	check(not danger.has(Vector2i(8, 4)), "not another row")
	snap.keeper_post = Keeper.NO_POST
	brain.update(snap, DT)
	check(brain._keeper_darts.is_empty(), "forgotten once he leaves")


func _keeper_snap() -> BotBrain.Snapshot:
	var snap := BotBrain.Snapshot.new()
	snap.grid = _open_arena()
	snap.me_id = ME
	snap.position = ArenaGrid.cell_to_world(Vector2i(1, 1))
	snap.keeper_post = Vector2i(0, 5)
	snap.keeper_time_left = 0.5
	return snap


func _keeper_danger(snap: BotBrain.Snapshot) -> Dictionary[Vector2i, PackedVector2Array]:
	var brain := _brain()
	brain._profile.keeper_reaction_min = 0.0
	brain._profile.keeper_reaction_max = 0.0
	brain.update(snap, DT)
	return brain._danger


func _burns_at(danger: Dictionary[Vector2i, PackedVector2Array], cell: Vector2i, time: float) -> bool:
	for window: Vector2 in danger.get(cell, PackedVector2Array()):
		if window.x <= time and time <= window.y:
			return true
	return false


func test_keeper_dart_does_not_set_off_a_pineapple() -> void:
	var snap := _keeper_snap()
	snap.add_pineapple(Vector2i(5, 5), 2, 2.0)
	var danger := _keeper_danger(snap)
	check(_burns_at(danger, Vector2i(5, 3), 2.0), "pineapple blast on its own timer")
	check(not _burns_at(danger, Vector2i(5, 3), 1.3), "not when the dart passes")


func test_keeper_dart_still_comes_after_a_blast_crosses_its_row() -> void:
	var snap := _keeper_snap()
	snap.add_bomb(1, Vector2i(3, 3), 2, 0.1, 2)
	var danger := _keeper_danger(snap)
	check(_burns_at(danger, Vector2i(3, 5), 0.3), "the blast")
	check(_burns_at(danger, Vector2i(3, 5), 0.5 + 3.0 / Tuning.KEEPER_DART_SPEED), "the dart later")


func test_keeper_dart_leaves_a_mine_armed() -> void:
	var snap := _keeper_snap()
	snap.add_bomb(1, Vector2i(9, 5), 2, 3.0, 2)
	snap.add_mine(Vector2i(7, 5), 2, true)
	check(_burns_at(_keeper_danger(snap), Vector2i(7, 3), 3.1), "the bomb still sets off the mine")


func test_bots_misread_enemy_bombs_by_level() -> void:
	var limits := {BotBrain.Level.EASY: [-0.2, 0.8], BotBrain.Level.NORMAL: [-0.1, 0.3]}
	for level: BotBrain.Level in limits:
		var late := 0
		var blind := 0
		for bomb: BotBrain.BombInfo in _seen_bombs(level, 99):
			var error := bomb.time_left - 3.0
			check(error >= limits[level][0] - 0.001 and error <= limits[level][1] + 0.001,
					"level %d: fuse error %.2f in range" % [level, error])
			late += 1 if error > 0.05 else 0
			check_eq(bomb.flame_range, 4, "level %d: fears the blast 1 cell past its tip" % level)
			blind += 0 if bomb.chains else 1
		check(late >= 10, "level %d: often thinks it has more time (%d of 40)" % [level, late])
		check(blind >= 10, "level %d: misses chain reactions (%d of 40)" % [level, blind])
	for bomb: BotBrain.BombInfo in _seen_bombs(BotBrain.Level.HARD, 99):
		check_near(bomb.time_left, 3.0, "Hard: exact fuse")
		check_eq(bomb.flame_range, 3, "Hard: exact range")
		check(bomb.chains, "Hard: sees chains")


func test_one_cell_blast_read_right() -> void:
	for bomb: BotBrain.BombInfo in _seen_bombs(BotBrain.Level.EASY, 99, 1):
		check_eq(bomb.flame_range, 1, "a 1-cell blast is read right")


func _doubt_sim(grid: ArenaGrid, cell: Vector2i, level: BotBrain.Level, seed_value: int) -> Sim:
	var sim := _sim(grid, cell)
	sim.brain = BotBrain.new(level)
	sim.brain.set_seed(seed_value)
	sim.brain.reaction_min = 0.0
	sim.brain.reaction_max = 0.0
	for profile: BotProfile in [sim.brain._profile]:
		profile.late_chance = 0.0
		profile.late_max_chance = 0.0
		profile.fuse_error_min = 0.0
		profile.fuse_error_max = 0.0
		profile.chain_blind_chance = 0.0
		profile.bad_escape_chance = 0.0
	sim.capacity = 0
	return sim


func test_open_space_keeps_clear_of_doubtful_cells() -> void:
	for seed_value: int in 4:
		var sim := _doubt_sim(_open_arena(), Vector2i(5, 5), BotBrain.Level.NORMAL, seed_value)
		sim.add_bomb(Vector2i(5, 5), 2.0, 99)
		sim.step(DT)
		var goal := sim.brain._goal_cell
		var in_line := goal.x == 5 or goal.y == 5
		check(not in_line or (goal - Vector2i(5, 5)).length() > 3.0,
				"seed %d: stands past the feared blast (%s)" % [seed_value, goal])
		sim.run(3.0)
		check(sim.alive, "seed %d: alive" % seed_value)


func _dead_end() -> ArenaGrid:
	var cells: Array[Vector2i] = []
	for x: int in range(1, 5):
		cells.append(Vector2i(x, 1))
	return _closed_arena(cells)


func test_cornered_bot_guesses_inside_the_doubt() -> void:
	var outcomes := {true: 0, false: 0}
	for seed_value: int in 16:
		var sim := _doubt_sim(_dead_end(), Vector2i(2, 1), BotBrain.Level.NORMAL, seed_value)
		sim.add_bomb(Vector2i(1, 1), 1.5, 99)
		sim.step(DT)
		check(sim.brain._doubt_plan, "seed %d: has to stand in doubt" % seed_value)
		sim.run(2.5)
		outcomes[sim.alive] += 1
	check(outcomes[true] > 0 and outcomes[false] > 0,
			"sometimes the far end, sometimes the real tip (%d alive, %d dead)" % [outcomes[true], outcomes[false]])


func test_hard_bot_reads_the_dead_end_right() -> void:
	for seed_value: int in 4:
		var sim := _doubt_sim(_dead_end(), Vector2i(2, 1), BotBrain.Level.HARD, seed_value)
		sim.add_bomb(Vector2i(1, 1), 1.5, 99)
		sim.run(2.5)
		check(sim.alive, "seed %d: Hard goes to the far end" % seed_value)


func test_two_bombs_make_the_bot_take_a_risk() -> void:
	var cells: Array[Vector2i] = []
	for x: int in range(1, 9):
		cells.append(Vector2i(x, 1))
	var deaths := 0
	for seed_value: int in 16:
		var sim := _doubt_sim(_closed_arena(cells), Vector2i(4, 1), BotBrain.Level.NORMAL, seed_value)
		sim.add_bomb(Vector2i(1, 1), 1.5, 99)
		sim.add_bomb(Vector2i(8, 1), 1.5, 98)
		sim.run(2.5)
		deaths += 0 if sim.alive else 1
	check(deaths > 0 and deaths < 16, "between two feared blasts it sometimes guesses wrong (%d of 16 dead)" % deaths)


func test_own_bombs_read_right_except_easy_fuse() -> void:
	for bomb: BotBrain.BombInfo in _seen_bombs(BotBrain.Level.NORMAL, ME):
		check_near(bomb.time_left, 3.0, "Normal: exact own fuse")
		check_eq(bomb.flame_range, 3, "Normal: exact own range")
	for bomb: BotBrain.BombInfo in _seen_bombs(BotBrain.Level.EASY, ME):
		check(bomb.time_left >= 3.0 and bomb.time_left <= 3.301, "Easy: own fuse at most 0.3 s off")
		check_eq(bomb.flame_range, 3, "Easy: exact own range")


func test_bad_escape_still_safe() -> void:
	for seed_value: int in 8:
		var sim := _sim(_open_arena(), Vector2i(5, 5))
		sim.brain = BotBrain.new(BotBrain.Level.EASY)
		sim.brain.set_seed(seed_value)
		sim.brain._profile.bad_escape_chance = 1.0
		sim.brain._profile.fuse_error_min = 0.0
		sim.brain._profile.fuse_error_max = 0.0
		sim.brain._profile.late_chance = 0.0
		sim.brain._profile.late_max_chance = 0.0
		sim.capacity = 0
		sim.add_bomb(Vector2i(5, 5), 2.0, 99)
		sim.run(3.0)
		check(sim.alive, "seed %d: the worse escape cell is still safe" % seed_value)


func test_hopeless_escape_is_not_replanned_every_frame() -> void:
	for level: BotBrain.Level in [BotBrain.Level.EASY, BotBrain.Level.NORMAL]:
		var sim := _sim(_corridor(), Vector2i(2, 1))
		sim.brain = BotBrain.new(level)
		sim.brain.set_seed(3)
		sim.brain.reaction_min = 0.0
		sim.brain.reaction_max = 0.0
		sim.brain._profile.bad_escape_chance = 1.0
		sim.capacity = 0
		sim.add_bomb(Vector2i(1, 1), 1.5, 99, 9)
		var frames := 0
		var plans := 0
		while sim.alive:
			sim.step(DT)
			frames += 1
			if sim.brain._goal_age == 0.0:
				plans += 1
			check(sim.brain.goal() != BotBrain.Goal.WANDER, "level %d dodges, never wanders" % level)
		check(plans * 4 < frames, "level %d: %d plans in %d frames" % [level, plans, frames])


func test_danger_map_flames_run_past_exploded_bombs() -> void:
	var small := BotBrain.BombInfo.new()
	small.cell = Vector2i(5, 1)
	small.flame_range = 1
	small.time_left = 1.0
	var big := BotBrain.BombInfo.new()
	big.cell = Vector2i(6, 1)
	big.flame_range = 3
	big.time_left = 3.0
	var bombs: Dictionary[Vector2i, BotBrain.BombInfo] = {small.cell: small, big.cell: big}
	var danger := BotBrain.danger_map(_open_arena(), bombs, {})
	check(danger.has(Vector2i(3, 1)), "the chained big bomb reaches past the small one")
	check_near(danger[Vector2i(3, 1)][0].x, 1.0, "at the time the small one goes off")


func test_danger_map_closing_cells() -> void:
	var grid := _open_arena()
	var closing: Dictionary[Vector2i, float] = {Vector2i(1, 1): 0.5, Vector2i(3, 1): 1.9, Vector2i(5, 1): 2.5}
	var bomb := BotBrain.BombInfo.new()
	bomb.cell = Vector2i(1, 3)
	bomb.time_left = 3.0
	bomb.flame_range = 1
	closing[bomb.cell] = 1.0
	var bombs: Dictionary[Vector2i, BotBrain.BombInfo] = {bomb.cell: bomb}
	var danger := BotBrain.danger_map(grid, bombs, {}, {}, closing)
	check_near(danger[Vector2i(1, 1)][0].x, 0.5, "closing soon is deadly from its landing")
	check_eq(danger[Vector2i(3, 1)][0].y, INF, "and for good")
	check(not danger.has(Vector2i(5, 1)), "closing later than the horizon is not danger yet")
	check_near(danger[Vector2i(1, 4)][0].x, 1.0, "a block landing on a bomb sets it off early")


func test_escapes_own_bomb() -> void:
	var sim := _sim(_open_arena(), Vector2i(1, 1))
	sim.add_bomb(Vector2i(1, 1), Tuning.BOMB_FUSE, ME)
	sim.ignored.append(Vector2i(1, 1))
	sim.run(Tuning.BOMB_FUSE + 1.0)
	check(sim.explosions >= 1, "the bomb exploded")
	check(sim.alive, "the bot escaped its own bomb")


func test_danger_map_keeps_separate_windows() -> void:
	var bomb := BotBrain.BombInfo.new()
	bomb.cell = Vector2i(1, 1)
	bomb.flame_range = 1
	bomb.time_left = 2.0
	var bombs: Dictionary[Vector2i, BotBrain.BombInfo] = {bomb.cell: bomb}
	var flames: Dictionary[Vector2i, float] = {Vector2i(2, 1): 0.35}
	var danger := BotBrain.danger_map(_open_arena(), bombs, flames)
	var windows := danger[Vector2i(2, 1)]
	check_eq(windows.size(), 2, "a flame now and a blast later are two windows")
	var first := minf(windows[0].x, windows[1].x)
	var last := maxf(windows[0].x, windows[1].x)
	check_near(first, 0.0, "the flame burns from now")
	check_near(last, 2.0, "the blast comes at the fuse end")
	flames[Vector2i(2, 1)] = 2.2
	check_eq(BotBrain.danger_map(_open_arena(), bombs, flames)[Vector2i(2, 1)].size(), 1,
			"overlapping windows merge")


func test_waits_for_flame_ahead_to_burn_out() -> void:
	var sim := _sim(_corridor(), Vector2i(1, 1))
	sim.add_bomb(Vector2i(1, 1), 2.0, ME, 1)
	sim.ignored.append(Vector2i(1, 1))
	sim.flames[Vector2i(2, 1)] = 0.35
	sim.run(4.0)
	check(sim.burnt_visits.is_empty(), "never stepped into the burning cell")
	check(sim.alive, "waited for the flame, then ran from the bomb")
	check(sim.explosions >= 1, "the bomb exploded")


func test_escapes_enemy_bomb() -> void:
	var sim := _sim(_open_arena(), Vector2i(5, 3))
	sim.add_bomb(Vector2i(5, 1), 1.5, 2, 3)
	sim.run(2.5)
	check(sim.explosions >= 1, "the bomb exploded")
	check(sim.alive, "the bot left the blast line in time")


func test_never_walks_through_flames() -> void:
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


func test_kicks_adjacent_bomb_at_enemy() -> void:
	var brain := BotBrain.new(BotBrain.Level.HARD)
	brain.set_seed(7)
	brain.reaction_min = 0.0
	brain.reaction_max = 0.0
	brain.mistakes = false
	var snapshot := BotBrain.Snapshot.new()
	snapshot.grid = _open_arena()
	snapshot.me_id = ME
	snapshot.position = ArenaGrid.cell_to_world(Vector2i(1, 1))
	snapshot.can_push = true
	snapshot.add_bomb(1, Vector2i(2, 1), 2, 2.0, 9)
	snapshot.add_enemy(9, ArenaGrid.cell_to_world(Vector2i(4, 1)), Vector2i.LEFT)
	var pushed := Vector2i.ZERO
	for i: int in 3:
		var intent := brain.update(snapshot, DT)
		if intent.push_direction != Vector2i.ZERO:
			pushed = intent.push_direction
			break
	check_eq(pushed, Vector2i.RIGHT, "kicks the bomb beside it toward the enemy")


func test_no_bomb_without_escape() -> void:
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


# A sub-pixel offset on both axes is no move on either, but more than ARRIVE in sum:
# it used to freeze the bot next to the brick.
func test_bombs_adjacent_brick_when_slightly_offset() -> void:
	for seed_value: int in 3:
		var grid := _open_arena()
		grid.set_cell(Vector2i(3, 1), ArenaGrid.Cell.BRICK)
		var sim := _sim(grid, Vector2i(2, 1))
		sim.brain.set_seed(seed_value)
		sim.position += Vector2(0.21, -0.43)
		sim.run(1.0)
		check_eq(sim.drops, 1, "seed %d: bomb dropped next to the brick" % seed_value)


func test_bombs_enemy_in_line() -> void:
	var sim := _sim(_open_arena(), Vector2i(1, 1))
	var drops_seen := 0
	for attempt: int in 80:
		var snap := BotBrain.Snapshot.new()
		snap.grid = sim.grid
		snap.me_id = ME
		snap.position = sim.position
		snap.enemies = [ArenaGrid.cell_to_world(Vector2i(3, 1))]
		snap.flame_range = 2
		var intent := sim.brain.update(snap, 0.1)
		if intent.drop_bomb:
			drops_seen += 1
			break
	check_eq(drops_seen, 1, "bombs an enemy two cells away in line")


func test_traps_enemy_in_dead_end() -> void:
	var cells: Array[Vector2i] = [Vector2i(1, 1), Vector2i(2, 1), Vector2i(3, 1), Vector2i(4, 1),
			Vector2i(4, 2), Vector2i(4, 3)]
	var brain := _brain()
	var snap := BotBrain.Snapshot.new()
	snap.grid = _closed_arena(cells)
	snap.me_id = ME
	snap.position = ArenaGrid.cell_to_world(Vector2i(3, 1))
	snap.enemies = [ArenaGrid.cell_to_world(Vector2i(1, 1))]
	snap.flame_range = 2
	var dropped := false
	for attempt: int in 10:
		dropped = dropped or brain.update(snap, 0.1).drop_bomb
	check(dropped, "bombs an enemy stuck in a dead end")


func test_plays_a_brick_arena_without_dying() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	var sim := _sim(ArenaHelper.generate(rng), ArenaGrid.spawn_cells()[0])
	sim.capacity = 2
	sim.run(20.0)
	check(sim.alive, "alone on a full arena for 20 s without dying")
	check(sim.broken_bricks >= 4, "broke bricks (%d)" % sim.broken_bricks)


func test_mine_holder_keeps_fighting() -> void:
	# Holding a mine at the start must not make the bot bury it where it walls itself in.
	for seed_value: int in 3:
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_value
		var sim := _sim(MapGen.generate(seed_value as MapGen.Kind, rng), ArenaGrid.spawn_cells()[0])
		sim.capacity = 2
		sim.give(PowerUp.Kind.MINE)
		sim.run(30.0)
		check(sim.alive, "seed %d survived with its mine" % seed_value)
		check(not sim.stepped_on_mine, "seed %d never stepped on its mine" % seed_value)
		check_eq(sim.item, PowerUp.Kind.NONE, "seed %d buried its mine" % seed_value)
		check(sim.drops >= 2, "seed %d still bombs (%d bombs)" % [seed_value, sim.drops])


func _pond_arena() -> ArenaGrid:
	var grid := _closed_arena([])
	for y: int in range(1, ArenaGrid.HEIGHT - 1):
		for x: int in range(1, ArenaGrid.WIDTH - 1):
			grid.set_cell(Vector2i(x, y), ArenaGrid.Cell.FLOOR)
	for y: int in range(4, 7):
		for x: int in range(5, 8):
			grid.set_ice(Vector2i(x, y), true)
	return grid


func test_slides_across_ice() -> void:
	var sim := _sim(_pond_arena(), Vector2i(4, 5))
	sim.power_ups[Vector2i(8, 5)] = PowerUp.Kind.FLAME
	sim.run(2.5)
	check(sim.slid, "took the slide")
	check_eq(sim.picked, 1, "got the power-up past the pond")


func test_stops_on_ice_against_a_rock() -> void:
	var grid := _pond_arena()
	grid.set_cell(Vector2i(8, 5), ArenaGrid.Cell.ROCK)
	var sim := _sim(grid, Vector2i(4, 5))
	sim.power_ups[Vector2i(7, 5)] = PowerUp.Kind.FLAME
	sim.power_ups[Vector2i(7, 3)] = PowerUp.Kind.FLAME
	sim.run(4.0)
	check_eq(sim.picked, 2, "slid to the rock, then walked on from the ice")


func test_no_slide_onto_a_mine() -> void:
	var sim := _sim(_pond_arena(), Vector2i(4, 5))
	sim.mines[Vector2i(8, 5)] = true
	sim.power_ups[Vector2i(7, 5)] = PowerUp.Kind.FLAME
	sim.run(3.0)
	check(not sim.stepped_on_mine, "a mine does not stop a slide: the bot keeps off that slide")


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


func _escape_offset_bomb(offset: float) -> void:
	var cells: Array[Vector2i] = [Vector2i(2, 2)]
	for x: int in range(1, 8):
		cells.append(Vector2i(x, 1))
	var sim := _sim(_closed_arena(cells), Vector2i(3, 1))
	sim.position.x += offset
	sim.add_bomb(Vector2i(3, 1), Tuning.BOMB_FUSE, ME)
	sim.ignored.append(Vector2i(3, 1))
	var safe_after := INF
	var elapsed := 0.0
	while elapsed < Tuning.BOMB_FUSE + 1.0 and sim.alive:
		sim.step(DT)
		elapsed += DT
		var cell := ArenaGrid.world_to_cell(sim.position)
		if safe_after == INF and (cell.x >= 6 or cell.y == 2):
			safe_after = elapsed
	check(sim.explosions >= 1, "offset %.1f: the bomb exploded" % offset)
	check(sim.alive, "offset %.1f: the bot escaped" % offset)
	check(safe_after < 2.5, "offset %.1f: out of the blast in %.2f s" % [offset, safe_after])


func test_escapes_own_bomb_when_offset() -> void:
	_escape_offset_bomb(10.0)
	_escape_offset_bomb(0.3)


func test_danger_map_follows_drifting_bomb() -> void:
	var bomb := BotBrain.BombInfo.new()
	bomb.cell = Vector2i(4, 3)
	bomb.flame_range = 2
	bomb.time_left = 3.5
	var bombs: Dictionary[Vector2i, BotBrain.BombInfo] = {bomb.cell: bomb}
	var danger := BotBrain.danger_map(_river_arena(), bombs, {})
	check(danger.has(Vector2i(8, 1)), "blast where the current takes the bomb")
	check_near(danger[Vector2i(8, 1)][0].x, 4.0, "on the centre after the fuse")
	check(not danger.has(Vector2i(4, 2)), "no blast where the bomb was dropped")


func test_survives_bomb_drifting_toward_it() -> void:
	var sim := _sim(_river_arena(), Vector2i(8, 1))
	sim.add_bomb(Vector2i(4, 3), 3.5, 2)
	var fled := false
	for frame: int in 15:
		sim.step(DT)
		fled = fled or sim.brain.goal() == BotBrain.Goal.ESCAPE
	check(fled, "saw the danger coming down the river")
	sim.run(4.5)
	check(sim.explosions >= 1, "the bomb exploded")
	check(sim.alive, "the bot left the drifting bomb's blast")


func test_leaves_water_ahead_of_drifting_bomb() -> void:
	var sim := _sim(_river_arena(), Vector2i(6, 3))
	sim.add_bomb(Vector2i(4, 3), 3.0, 2, 3)
	sim.run(1.5)
	check(not sim.grid.is_water(ArenaGrid.world_to_cell(sim.position)), "off the water")
	sim.run(2.5)
	check(sim.explosions >= 1, "the bomb exploded")
	check(sim.alive, "still alive")
	check(not sim.wet_at_blast, "not on the water when the bomb blew")


func test_rides_the_current_out_of_a_blast_without_stutter() -> void:
	# A bomb on the bank: the bot lets the river carry it out of the blast,
	# instead of walking back against the current every other frame.
	var sim := _sim(_river_arena(), Vector2i(6, 3))
	sim.add_bomb(Vector2i(6, 2), 2.5, 2, 2)
	var backward := 0
	for frame: int in 40:
		sim.step(DT)
		if sim._last_direction == Vector2i.LEFT:
			backward += 1
	check_eq(backward, 0, "never walked upstream")
	check(sim.alive, "still alive")


func test_holds_still_on_water_before_a_flame() -> void:
	var grid := _river_arena()
	for x: int in range(4, 10):
		grid.set_cell(Vector2i(x, 2), ArenaGrid.Cell.ROCK)
	for x: int in range(5, 8):
		grid.set_cell(Vector2i(x, 4), ArenaGrid.Cell.ROCK)
	var sim := _sim(grid, Vector2i(5, 3))
	sim.power_ups[Vector2i(9, 3)] = 0
	sim.flames[Vector2i(7, 3)] = 1.0
	var holds := 0
	var drift := 0.0
	for frame: int in 90:
		var before := sim.position.x
		var was_holding := sim.brain._holding
		sim.step(DT)
		if was_holding and sim.brain._holding:
			holds += 1
			drift += sim.position.x - before
	check(holds >= 5, "waited for the flame")
	check(absf(drift) < 1.0, "the current did not carry it (%.1f px)" % drift)
	check(sim.alive, "still alive")
	check_eq(sim.picked, 1, "went on to the power-up")


func test_waits_for_a_blast_that_would_catch_it_mid_cell() -> void:
	# The only way out crosses (4, 1), which burns before the bot could get through it.
	var cells: Array[Vector2i] = [Vector2i(1, 1), Vector2i(2, 1), Vector2i(3, 1), Vector2i(4, 1),
			Vector2i(5, 1), Vector2i(6, 1), Vector2i(4, 2), Vector2i(4, 3)]
	var sim := _sim(_closed_arena(cells), Vector2i(3, 1))
	sim.add_bomb(Vector2i(1, 1), 2.0, 2, 2)
	sim.add_bomb(Vector2i(4, 3), 0.6, 2, 2)
	sim.run(3.0)
	check(sim.alive, "waited, then crossed")


func test_bombs_banana_tree() -> void:
	var grid := _open_arena()
	grid.set_cell(Vector2i(5, 1), ArenaGrid.Cell.TREE)
	var sim := _sim(grid, Vector2i(1, 1))
	sim.run(10.0)
	check(sim.drops >= 1, "dropped a bomb")
	check_eq(sim.trees_hit, 1, "shook the banana tree")
	check(sim.alive, "still alive")


func test_river_maps_without_dying() -> void:
	for seed_value: int in [1, 2, 3]:
		var rng := RandomNumberGenerator.new()
		rng.seed = seed_value
		var sim := _sim(MapGen.generate(MapGen.Kind.RIVER, rng), ArenaGrid.spawn_cells()[0])
		if seed_value == 3:
			sim.brain = BotBrain.new(BotBrain.Level.HARD)
			sim.brain.set_seed(seed_value)
		sim.capacity = 2
		sim.run(15.0)
		check(sim.alive, "River map %d: alone for 15 s without dying" % seed_value)
		check(sim.drops >= 2, "River map %d: played (%d bombs)" % [seed_value, sim.drops])


func test_steady_steering_on_water() -> void:
	var moves := 0
	var turns := 0
	for corner: int in 4:
		var grid := _river_arena()
		for tree: Vector2i in [Vector2i(6, 4), Vector2i(6, 6)]:
			grid.set_cell(tree, ArenaGrid.Cell.TREE)
		var sim := _sim(grid, ArenaGrid.spawn_cells()[corner])
		sim.brain.set_seed(corner)
		sim.run(20.0)
		check_eq(sim.trees_hit, 2, "crossed the river to shake the trees of the island")
		moves += sim.water_moves
		turns += sim.water_turns
	check(moves > 200, "walked on water (%d frames)" % moves)
	check(turns * 8 < moves, "few turns on water (%d turns in %d frames)" % [turns, moves])


func test_replans_when_blocked_by_unnoticed_bomb() -> void:
	var cells: Array[Vector2i] = []
	for x: int in range(1, 8):
		cells.append(Vector2i(x, 1))
	cells.append(Vector2i(1, 2))
	cells.append(Vector2i(1, 3))
	var sim := _sim(_closed_arena(cells), Vector2i(1, 1))
	sim.brain.reaction_min = 30.0
	sim.brain.reaction_max = 30.0
	sim.add_bomb(Vector2i(4, 1), 30.0, 2)
	sim.power_ups[Vector2i(7, 1)] = PowerUp.Kind.BOMB
	var still := 0.0
	var longest := 0.0
	var last := sim.position
	for frame: int in 180:
		sim.step(DT)
		still = still + DT if sim.position.distance_to(last) < 0.5 else 0.0
		longest = maxf(longest, still)
		last = sim.position
	check(longest < 1.5, "never stands still against the bomb for long (%.1f s)" % longest)


func test_danger_map_chains_own_mine() -> void:
	var bomb := BotBrain.BombInfo.new()
	bomb.cell = Vector2i(1, 1)
	bomb.flame_range = 2
	bomb.time_left = 1.0
	var bombs: Dictionary[Vector2i, BotBrain.BombInfo] = {bomb.cell: bomb}
	var mines: Dictionary[Vector2i, int] = {Vector2i(3, 1): 2}
	var danger := BotBrain.danger_map(_open_arena(), bombs, {}, mines)
	check_near(danger[Vector2i(5, 1)][0].x, 1.0, "the mine goes off with the bomb")
	check(not BotBrain.danger_map(_open_arena(), {}, {}, mines).has(Vector2i(3, 1)),
			"a mine alone is no danger")


func _corridor() -> ArenaGrid:
	var cells: Array[Vector2i] = []
	for x: int in range(1, 8):
		cells.append(Vector2i(x, 1))
	return _closed_arena(cells)


func test_shoots_dart_at_enemy_in_line() -> void:
	var sim := _sim(_corridor(), Vector2i(1, 1))
	sim.give(PowerUp.Kind.BLOWGUN)
	sim.add_enemy(Vector2i(5, 1))
	sim.run(1.5)
	check_eq(sim.uses, 1, "shot the blowgun")
	check_eq(sim.dart_hits, 1, "the dart hit the enemy")
	check_eq(sim.drops, 0, "no bomb")


func test_no_dart_when_blocked() -> void:
	var grid := _corridor()
	grid.set_cell(Vector2i(3, 1), ArenaGrid.Cell.BRICK)
	var sim := _sim(grid, Vector2i(1, 1))
	sim.give(PowerUp.Kind.BLOWGUN)
	sim.add_enemy(Vector2i(5, 1))
	sim.run(3.0)
	check_eq(sim.uses, 0, "no throw into a brick")
	check_eq(sim.bomb_while_holding, 0, "no bomb asked for while holding the blowgun")


func test_hammers_adjacent_brick() -> void:
	var grid := _open_arena()
	grid.set_cell(Vector2i(2, 1), ArenaGrid.Cell.BRICK)
	var sim := _sim(grid, Vector2i(1, 1))
	sim.give(PowerUp.Kind.HAMMER)
	sim.run(2.0)
	check(sim.smashes >= 1, "smashed the brick")
	check_eq(grid.get_cell(Vector2i(2, 1)), ArenaGrid.Cell.FLOOR, "brick gone")
	check_eq(sim.drops, 0, "no bomb")


func test_hammers_adjacent_enemy() -> void:
	# Using the item is a dice roll per think: most seeds hit at once.
	var hits := 0
	for seed_value: int in 10:
		var sim := _sim(_open_arena(), Vector2i(1, 1))
		sim.brain.set_seed(seed_value)
		sim.give(PowerUp.Kind.HAMMER)
		sim.add_enemy(Vector2i(2, 1))
		sim.run(1.5)
		hits += 1 if sim.hammer_kills >= 1 else 0
	check(hits >= 6, "hit the enemy in front (%d of 10 seeds)" % hits)


func test_waits_before_using_a_fresh_item() -> void:
	for level: BotBrain.Level in [BotBrain.Level.NORMAL, BotBrain.Level.EASY]:
		var delay := BotProfile.for_level(level).item_delay
		var early := 0
		var hits := 0
		for seed_value: int in 5:
			var sim := _sim(_open_arena(), Vector2i(1, 1))
			sim.brain = BotBrain.new(level)
			sim.brain.set_seed(seed_value)
			sim.brain.mistakes = false
			sim.give(PowerUp.Kind.HAMMER)
			sim.add_enemy(Vector2i(2, 1))
			sim.run(delay - 0.05)
			early += sim.uses
			sim.run(1.0)
			hits += sim.hammer_kills
		check_eq(early, 0, "no use before the delay (level %d)" % level)
		if level == BotBrain.Level.NORMAL:
			check(hits >= 3, "hit the enemy soon after the delay (%d of 5 seeds)" % hits)


func test_no_hammer_in_danger() -> void:
	var grid := _open_arena()
	grid.set_cell(Vector2i(4, 1), ArenaGrid.Cell.BRICK)
	var sim := _sim(grid, Vector2i(3, 1))
	sim.give(PowerUp.Kind.HAMMER)
	sim.add_bomb(Vector2i(3, 3), 1.5, 2)
	sim.run(8.0)
	check(sim.alive, "still alive")
	check_eq(sim.unsafe_uses, 0, "never wound up inside a blast zone")
	check(sim.uses >= 1, "smashed once safe")


func _mine_chain_drops(mine_range: int) -> int:
	var cells: Array[Vector2i] = [Vector2i(3, 3), Vector2i(4, 3), Vector2i(3, 4)]
	for y: int in range(4, 7):
		cells.append(Vector2i(4, y))
	var brain := _brain()
	var drops := 0
	for frame: int in 90:
		var snap := BotBrain.Snapshot.new()
		snap.grid = _closed_arena(cells)
		snap.me_id = ME
		snap.position = ArenaGrid.cell_to_world(Vector2i(3, 3))
		snap.flame_range = 1
		snap.add_enemy(1, ArenaGrid.cell_to_world(Vector2i(3, 4)), Vector2i.UP)
		if mine_range > 0:
			snap.add_mine(Vector2i(4, 3), mine_range, true)
		if brain.update(snap, DT).drop_bomb:
			drops += 1
			break
	return drops


func test_no_bomb_whose_escape_is_in_the_chained_mine_blast() -> void:
	check_eq(_mine_chain_drops(0), 1, "without a mine the bot bombs the enemy next to it")
	check_eq(_mine_chain_drops(5), 0, "the bomb would set off the big mine over every escape")


func test_dumped_hammer_spares_own_mine() -> void:
	var sim := _sim(_closed_arena([Vector2i(1, 1), Vector2i(1, 2)] as Array[Vector2i]), Vector2i(1, 2))
	sim.give(PowerUp.Kind.HAMMER)
	sim.mines[Vector2i(1, 1)] = true
	sim.run(20.0)
	check(sim.uses >= 1, "dumped the hammer")
	check(sim.facing != Vector2i.UP, "never smashed its own mine")


func test_never_steps_on_own_mine() -> void:
	var sim := _sim(_open_arena(), Vector2i(1, 1))
	sim.mines[Vector2i(2, 1)] = true
	sim.power_ups[Vector2i(3, 1)] = PowerUp.Kind.FLAME
	sim.run(6.0)
	check(not sim.stepped_on_mine, "walked around its armed mine")
	check_eq(sim.picked, 1, "still took the power-up behind it")


func test_buries_mine_and_walks_away() -> void:
	var sim := _sim(_open_arena(), Vector2i(5, 5))
	sim.give(PowerUp.Kind.MINE)
	sim.add_enemy(Vector2i(11, 9))
	sim.run(4.0)
	check_eq(sim.mines.size(), 1, "buried the mine")
	check(not sim.stepped_on_mine, "never stepped back on it")
	var mine: Vector2i = sim.mines.keys()[0]
	var blast := Explosion.compute(sim.grid, {mine: sim.flame_range}, [mine])
	check(not blast.has_flame(ArenaGrid.world_to_cell(sim.position)), "out of its blast")


func test_confused_bot_does_not_bomb() -> void:
	var grid := _open_arena()
	grid.set_cell(Vector2i(2, 1), ArenaGrid.Cell.BRICK)
	var sim := _sim(grid, Vector2i(1, 1))
	sim.confused = true
	sim.run(3.0)
	check_eq(sim.drops, 0, "no bomb at 0.5 cells/s")
	check(sim.alive, "still alive")


func test_escapes_while_confused() -> void:
	var sim := _sim(_open_arena(), Vector2i(3, 1))
	sim.confused = true
	sim.add_bomb(Vector2i(1, 1), 3.0, 2)
	sim.run(3.5)
	check(sim.explosions >= 1, "the bomb exploded")
	check(sim.alive, "escaped at the confused speed")


func test_no_bomb_while_holding_item() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 42
	var sim := _sim(ArenaHelper.generate(rng), ArenaGrid.spawn_cells()[0])
	sim.give(PowerUp.Kind.BLOWGUN)
	sim.run(4.0)
	check_eq(sim.drops, 0, "no bomb while holding the blowgun")
	check_eq(sim.bomb_while_holding, 0, "never asked for one")


func test_steps_out_of_dart_line() -> void:
	var sim := _sim(_open_arena(), Vector2i(1, 3))
	sim.add_enemy(Vector2i(7, 3), PowerUp.Kind.BLOWGUN, Vector2i.LEFT)
	sim.run(0.6)
	check(ArenaGrid.world_to_cell(sim.position).y != 3, "left the enemy's line")


func _pineapple_sim(grid: ArenaGrid, cell: Vector2i, bot_level: BotBrain.Level, seed_value := 7) -> Sim:
	var sim := _sim(grid, cell)
	sim.brain = BotBrain.new(bot_level)
	sim.brain.set_seed(seed_value)
	sim.brain.mistakes = false
	sim.give(PowerUp.Kind.PINEAPPLE)
	return sim


func test_throws_pineapple_at_enemy() -> void:
	var sim := _pineapple_sim(_open_arena(), Vector2i(1, 1), BotBrain.Level.NORMAL)
	sim.add_enemy(Vector2i(4, 1))
	sim.run(2.0)
	check_eq(sim.uses, 1, "threw the pineapple")
	check(sim.enemy_hits >= 1, "the blast reached the enemy")
	check_eq(sim.self_blasts, 0, "not in its own blast")
	check(sim.alive, "still alive")


func test_easy_never_throws_pineapple_at_enemy() -> void:
	for seed_value: int in 3:
		var sim := _pineapple_sim(_open_arena(), Vector2i(1, 1), BotBrain.Level.EASY, seed_value)
		sim.refill = true
		sim.add_enemy(Vector2i(4, 1))
		sim.run(15.0)
		check_eq(sim.enemy_hits, 0, "seed %d: no pineapple blast on the enemy" % seed_value)


func test_throws_pineapple_to_break_bricks() -> void:
	var grid := _open_arena()
	grid.set_cell(Vector2i(3, 1), ArenaGrid.Cell.BRICK)
	grid.set_cell(Vector2i(5, 1), ArenaGrid.Cell.BRICK)
	var sim := _pineapple_sim(grid, Vector2i(1, 1), BotBrain.Level.HARD)
	sim.run(2.0)
	check_eq(sim.uses, 1, "threw over the brick")
	check_eq(sim.broken_bricks, 2, "both bricks broken")
	check(sim.alive, "still alive")


func test_pineapple_throw_waits_for_the_level_windup() -> void:
	var windups := {BotBrain.Level.EASY: 0.6, BotBrain.Level.NORMAL: 0.3, BotBrain.Level.HARD: 0.0}
	for bot_level: BotBrain.Level in windups:
		var grid := _open_arena()
		grid.set_cell(Vector2i(3, 1), ArenaGrid.Cell.BRICK)
		grid.set_cell(Vector2i(5, 1), ArenaGrid.Cell.BRICK)
		var sim := _pineapple_sim(grid, Vector2i(1, 1), bot_level)
		var held := 0.0
		var held_at := Vector2.INF
		while sim.uses == 0 and sim.time < 10.0:
			sim.step(DT)
			if sim.uses == 0 and sim.brain._windup_face != Vector2i.ZERO:
				held_at = sim.position if held == 0.0 else held_at
				check_eq(sim.position, held_at, "level %d: stands still while winding up" % bot_level)
				held += DT
			elif sim.uses == 0:
				held = 0.0
		check_eq(sim.uses, 1, "level %d: threw the pineapple" % bot_level)
		check(absf(held - windups[bot_level]) <= DT + 0.001,
				"level %d: should wind up %.2f s, wound up %.2f s" % [bot_level, windups[bot_level], held])


func test_no_pineapple_into_own_blast() -> void:
	var cells: Array[Vector2i] = [Vector2i(1, 1), Vector2i(2, 1), Vector2i(3, 1)]
	for bot_level: BotBrain.Level in [BotBrain.Level.EASY, BotBrain.Level.NORMAL, BotBrain.Level.HARD]:
		var sim := _pineapple_sim(_closed_arena(cells), Vector2i(1, 1), bot_level)
		sim.add_enemy(Vector2i(3, 1))
		sim.run(15.0)
		check_eq(sim.uses, 0, "level %d: every landing burns its own cell" % bot_level)
		check(sim.alive, "level %d: still alive" % bot_level)


func test_pineapple_never_self_kills() -> void:
	for bot_level: BotBrain.Level in [BotBrain.Level.EASY, BotBrain.Level.NORMAL, BotBrain.Level.HARD]:
		var throws := 0
		for seed_value: int in 4:
			var rng := RandomNumberGenerator.new()
			rng.seed = 100 + seed_value
			var grid := MapGen.generate(seed_value % 2 as MapGen.Kind, rng)
			var sim := _pineapple_sim(grid, ArenaGrid.spawn_cells()[seed_value % 4], bot_level, seed_value)
			sim.refill = true
			sim.flame_range = 1 + seed_value % 3
			sim.add_enemy(ArenaGrid.spawn_cells()[(seed_value + 1) % 4])
			sim.run(20.0)
			throws += sim.uses
			check_eq(sim.self_blasts, 0, "level %d seed %d: never in its own blast" % [bot_level, seed_value])
			check(sim.alive, "level %d seed %d: still alive" % [bot_level, seed_value])
		check(throws > 0, "level %d: threw pineapples" % bot_level)


func test_runs_from_flying_pineapple() -> void:
	for bot_level: BotBrain.Level in [BotBrain.Level.EASY, BotBrain.Level.NORMAL, BotBrain.Level.HARD]:
		var sim := _sim(_open_arena(), Vector2i(5, 3))
		sim.brain = BotBrain.new(bot_level)
		sim.brain.set_seed(3)
		sim.pineapples.append([Vector2i(5, 3), 2, 1.5])
		sim.run(2.5)
		check_eq(sim.pineapple_blasts, 1, "level %d: the pineapple exploded" % bot_level)
		check(sim.alive, "level %d: left the landing blast in time" % bot_level)


func test_enemy_pineapple_is_noticed_after_the_level_reaction() -> void:
	var noticed_after := {BotBrain.Level.EASY: INF, BotBrain.Level.NORMAL: 0.2, BotBrain.Level.HARD: 0.0}
	for bot_level: BotBrain.Level in noticed_after:
		var brain := BotBrain.new(bot_level)
		brain.set_seed(7)
		var snapshot := BotBrain.Snapshot.new()
		snapshot.grid = _open_arena()
		snapshot.me_id = ME
		snapshot.position = ArenaGrid.cell_to_world(Vector2i(1, 1))
		snapshot.add_pineapple(Vector2i(5, 5), 2, Tuning.PINEAPPLE_FLIGHT, 4, 9)
		snapshot.add_pineapple(Vector2i(9, 9), 2, Tuning.PINEAPPLE_FLIGHT, 5, ME)
		brain.update(snapshot, DT)
		var seen_at := INF
		var time := 0.0
		while time < Tuning.PINEAPPLE_FLIGHT - DT:
			check(brain._danger.has(Vector2i(9, 9)), "level %d: its own pineapple is seen at once" % bot_level)
			if seen_at == INF and brain._danger.has(Vector2i(5, 5)):
				seen_at = time
			_step(brain, snapshot)
			time += DT
		check(absf(seen_at - noticed_after[bot_level]) < DT + 0.001 or seen_at == noticed_after[bot_level],
				"level %d: enemy pineapple noticed after %.2f s, not %.2f s" % [bot_level, noticed_after[bot_level], seen_at])


func test_sudden_death_shelters_in_the_final_area() -> void:
	for area: Rect2i in [SuddenDeath.centre_area(), Rect2i(6, 2, 3, 3), Rect2i(2, 6, 3, 3)]:
		var sim := _sim(_open_arena(), Vector2i(1, 1))
		sim.capacity = 0
		sim._order = SuddenDeath.closing_order(area, SuddenDeath.Corner.BOTTOM_RIGHT, false)
		sim.sudden_death_at = 0.5
		sim.run(50.0)
		check(sim.alive, "%s: survived (crushed at %d)" % [area, sim.crushed_at])
		check(area.has_point(ArenaGrid.world_to_cell(sim.position)), "%s: inside the final area" % area)


func test_sudden_death_digs_through_bricks() -> void:
	var grid := _open_arena()
	for y: int in range(2, ArenaGrid.HEIGHT - 2):
		for x: int in range(2, ArenaGrid.WIDTH - 2):
			var ring := x == 2 or y == 2 or x == ArenaGrid.WIDTH - 3 or y == ArenaGrid.HEIGHT - 3
			if ring and not grid.is_solid(Vector2i(x, y)):
				grid.set_cell(Vector2i(x, y), ArenaGrid.Cell.BRICK)
	var sim := _sim(grid, Vector2i(1, 1))
	sim.sudden_death_at = 2.0
	sim.run(50.0)
	check(sim.alive, "dug inward and lasted (crushed at %d)" % sim.crushed_at)


func test_never_paths_under_a_falling_block() -> void:
	var sim := _sim(_open_arena(), Vector2i(3, 3))
	sim.capacity = 0
	sim.sudden_death_at = 0.0
	var visited: Dictionary[Vector2i, bool] = {}
	while sim.alive and sim.closed < 60:
		sim.step(DT)
		var cell := ArenaGrid.world_to_cell(sim.position)
		var index := sim._order.find(cell)
		if index >= 0 and SuddenDeath.land_time(index, 0.0) - sim.time < 0.3:
			visited[cell] = true
	check(sim.alive, "survived the first 60 blocks")
	check(visited.is_empty(), "never stood on a cell about to close (%s)" % [visited.keys()])


func test_danger_map_is_kept_while_inputs_only_age() -> void:
	var brain := _brain()
	var snapshot := BotBrain.Snapshot.new()
	snapshot.grid = _open_arena()
	snapshot.me_id = ME
	snapshot.position = ArenaGrid.cell_to_world(Vector2i(1, 1))
	snapshot.add_bomb(1, Vector2i(5, 5), 3, 2.0, 9, 0.0)
	snapshot.flames[Vector2i(7, 3)] = 0.4
	brain.update(snapshot, DT)
	check(brain._shift == 0.0, "first update builds the map")
	var built := brain._danger
	snapshot.bombs[0].time_left = 2.0 - DT
	snapshot.flames[Vector2i(7, 3)] = 0.4 - DT
	brain.update(snapshot, DT)
	check(brain._danger == built and brain._shift > 0.0, "ageing inputs keep the map")
	var fresh := BotBrain.danger_map(snapshot.grid, brain._bombs, snapshot.flames)
	for cell: Vector2i in fresh:
		var kept: PackedVector2Array = built[cell]
		var now: PackedVector2Array = fresh[cell]
		check(kept.size() == now.size() and absf(maxf(kept[0].x - brain._shift, 0.0) - now[0].x) < 0.001
				and absf(kept[0].y - brain._shift - now[0].y) < 0.001,
				"kept windows match a rebuild at %s" % [cell])
	snapshot.bombs[0].time_left = 1.0
	brain.update(snapshot, DT)
	check(brain._shift == 0.0, "a bomb off its schedule rebuilds the map")
	snapshot.bombs[0].time_left = 1.0 - DT
	snapshot.flames.clear()
	brain.update(snapshot, DT)
	check(brain._shift == 0.0, "a flame going out rebuilds the map")


func _kept_snapshot(brain: BotBrain) -> BotBrain.Snapshot:
	var snapshot := BotBrain.Snapshot.new()
	snapshot.grid = _open_arena()
	snapshot.me_id = ME
	snapshot.position = ArenaGrid.cell_to_world(Vector2i(1, 1))
	snapshot.add_bomb(1, Vector2i(5, 5), 3, 2.0, 9, 0.0)
	brain.update(snapshot, DT)
	check(brain._shift == 0.0, "first update builds the map")
	_step(brain, snapshot)
	check(brain._shift > 0.0, "an unchanged snapshot keeps the map")
	return snapshot


func _step(brain: BotBrain, snapshot: BotBrain.Snapshot) -> void:
	for bomb: BotBrain.BombInfo in snapshot.bombs:
		bomb.time_left -= DT
	for pineapple: BotBrain.BombInfo in snapshot.pineapples:
		pineapple.time_left -= DT
	brain.update(snapshot, DT)


func test_danger_map_rebuilds_on_grid_change() -> void:
	var brain := _brain()
	var snapshot := _kept_snapshot(brain)
	snapshot.grid.set_cell(Vector2i(3, 1), ArenaGrid.Cell.BRICK)
	_step(brain, snapshot)
	check(brain._shift == 0.0, "a changed cell rebuilds the map")
	_step(brain, snapshot)
	check(brain._shift > 0.0, "and it is kept again afterwards")
	snapshot.grid = snapshot.grid.duplicate()
	_step(brain, snapshot)
	check(brain._shift == 0.0, "a new grid object rebuilds the map")


func test_danger_map_rebuilds_on_mine_change() -> void:
	var brain := _brain()
	var snapshot := _kept_snapshot(brain)
	snapshot.add_mine(Vector2i(7, 1), 2, true)
	_step(brain, snapshot)
	check(brain._shift == 0.0, "a new mine rebuilds the map")
	_step(brain, snapshot)
	check(brain._shift > 0.0, "the same mine keeps it")
	snapshot.mines.clear()
	_step(brain, snapshot)
	check(brain._shift == 0.0, "a removed mine rebuilds the map")


func test_danger_map_rebuilds_when_a_closing_cell_enters_the_horizon() -> void:
	var brain := _brain()
	var snapshot := BotBrain.Snapshot.new()
	snapshot.grid = _open_arena()
	snapshot.me_id = ME
	snapshot.position = ArenaGrid.cell_to_world(Vector2i(1, 1))
	var far := BotDanger.CLOSING_HORIZON + 0.5
	snapshot.closing[Vector2i(9, 7)] = far
	brain.update(snapshot, DT)
	check(brain._shift == 0.0, "first update builds the map")
	snapshot.closing[Vector2i(9, 7)] = far - DT
	brain.update(snapshot, DT)
	check(brain._shift > 0.0, "a closing cell beyond the horizon keeps the map")
	snapshot.closing[Vector2i(9, 7)] = far - 0.6
	brain.update(snapshot, 0.6 - DT)
	check(brain._shift == 0.0, "the cell entering the horizon rebuilds the map")
	check(brain._danger.has(Vector2i(9, 7)), "and the rebuilt map shows it")


func test_danger_map_rebuilds_when_a_pineapple_appears() -> void:
	var brain := _brain()
	var snapshot := _kept_snapshot(brain)
	snapshot.add_pineapple(Vector2i(3, 1), 2, 1.0)
	_step(brain, snapshot)
	check(brain._shift == 0.0, "a flying pineapple rebuilds the map")
	check(brain._danger.has(Vector2i(3, 1)), "and its cell is dangerous")
	snapshot.pineapples.clear()
	_step(brain, snapshot)
	check(brain._shift == 0.0, "a landed pineapple rebuilds the map")


func test_danger_map_rebuilds_for_bombs_on_water_and_drifting() -> void:
	var brain := _brain()
	var snapshot := BotBrain.Snapshot.new()
	snapshot.grid = _open_arena()
	snapshot.grid.set_flow(Vector2i(5, 5), Vector2i.RIGHT)
	snapshot.me_id = ME
	snapshot.position = ArenaGrid.cell_to_world(Vector2i(1, 1))
	snapshot.add_bomb(1, Vector2i(5, 5), 3, 2.0, 9, 0.0)
	brain.update(snapshot, DT)
	snapshot.bombs[0].time_left = 2.0 - DT
	brain.update(snapshot, DT)
	check(brain._shift == 0.0, "a bomb on water rebuilds the map every update")
	var drifting := _brain()
	snapshot = BotBrain.Snapshot.new()
	snapshot.grid = _open_arena()
	snapshot.me_id = ME
	snapshot.position = ArenaGrid.cell_to_world(Vector2i(1, 1))
	snapshot.add_bomb(1, Vector2i(5, 5), 3, 2.0, 9, 0.5)
	drifting.update(snapshot, DT)
	snapshot.bombs[0].time_left = 2.0 - DT
	snapshot.bombs[0].drift_left = 0.5 - DT
	drifting.update(snapshot, DT)
	check(drifting._shift > 0.0, "a drift running on schedule keeps the map")
	snapshot.bombs[0].time_left = 2.0 - 2.0 * DT
	snapshot.bombs[0].drift_left = 0.5
	drifting.update(snapshot, DT)
	check(drifting._shift == 0.0, "a drift off its schedule rebuilds the map")


func _burial_snap(enemy_cell: Vector2i, enemy_item: PowerUp.Kind) -> BotBrain.Snapshot:
	var snap := BotBrain.Snapshot.new()
	snap.grid = _open_arena()
	snap.me_id = ME
	snap.position = ArenaGrid.cell_to_world(Vector2i(1, 1))
	snap.add_enemy(2, ArenaGrid.cell_to_world(enemy_cell), Vector2i.DOWN, enemy_item)
	return snap


func _burials_seen(level: BotBrain.Level, enemy_cell: Vector2i) -> int:
	var seen := 0
	for seed_value: int in 40:
		var brain := BotBrain.new(level)
		brain.set_seed(seed_value)
		brain.update(_burial_snap(enemy_cell, PowerUp.Kind.MINE), DT)
		brain.update(_burial_snap(enemy_cell, PowerUp.Kind.NONE), DT)
		if brain._mine_cells.has(enemy_cell):
			seen += 1
	return seen


func test_bots_notice_enemy_mines_by_level_and_distance() -> void:
	var near := Vector2i(3, 1)
	var far := Vector2i(13, 11)
	check_eq(_burials_seen(BotBrain.Level.EASY, near), 0, "Easy never notices")
	check(_burials_seen(BotBrain.Level.NORMAL, near) in range(15, 40), "Normal notices near most times")
	check_eq(_burials_seen(BotBrain.Level.NORMAL, far), 0, "Normal misses far burials")
	check(_burials_seen(BotBrain.Level.HARD, near) >= 35, "Hard notices near almost always")
	check(_burials_seen(BotBrain.Level.HARD, far) in range(1, 30), "Hard sometimes notices far burials")


func test_bots_forget_enemy_mines() -> void:
	var cell := Vector2i(3, 1)
	var brain := BotBrain.new(BotBrain.Level.HARD)
	brain._profile.mine_notice_chance = 1.0
	brain.update(_burial_snap(cell, PowerUp.Kind.MINE), DT)
	brain.update(_burial_snap(cell, PowerUp.Kind.NONE), DT)
	check(brain._mine_cells.has(cell), "seen go in")
	var blast := _burial_snap(cell, PowerUp.Kind.NONE)
	blast.flames[cell] = 0.3
	brain.update(blast, DT)
	brain.update(_burial_snap(cell, PowerUp.Kind.NONE), DT)
	check(not brain._mine_cells.has(cell), "forgotten once it went off")
	brain.update(_burial_snap(cell, PowerUp.Kind.MINE), DT)
	brain.update(_burial_snap(cell, PowerUp.Kind.NONE), DT)
	brain.update(_burial_snap(cell, PowerUp.Kind.NONE), brain._profile.mine_memory_max)
	check(not brain._mine_cells.has(cell), "forgotten after a while")


func test_mine_swapped_for_an_item_is_not_buried() -> void:
	var cell := Vector2i(3, 1)
	var brain := BotBrain.new(BotBrain.Level.HARD)
	brain._profile.mine_notice_chance = 1.0
	brain.update(_burial_snap(cell, PowerUp.Kind.MINE), DT)
	brain.update(_burial_snap(cell, PowerUp.Kind.BLOWGUN), DT)
	check(not brain._mine_cells.has(cell), "a pickup replaced the mine: nothing buried")


func test_walks_around_a_seen_enemy_mine() -> void:
	var cells: Array[Vector2i] = []
	for x: int in range(1, 8):
		cells.append(Vector2i(x, 1))
	var sim := _sim(_closed_arena(cells), Vector2i(1, 1))
	sim.brain._profile.mine_notice_chance = 1.0
	sim.add_enemy(Vector2i(4, 1), PowerUp.Kind.MINE)
	sim.step(DT)
	sim.enemy_items[0] = PowerUp.Kind.NONE
	sim.step(DT)
	sim.enemies[0] = ArenaGrid.cell_to_world(Vector2i(7, 1))
	sim.power_ups[Vector2i(6, 1)] = PowerUp.Kind.FLAME
	sim.run(3.0)
	check_eq(sim.picked, 0, "did not walk over the mine for a power-up")
	check(ArenaGrid.world_to_cell(sim.position).x < 4, "stayed on its side")
