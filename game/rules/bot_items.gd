class_name BotItems
extends RefCounted
## Item play for BotBrain: where to stand and when to use blowgun, hammer, mine and
## pineapple, dodging enemy items, dumping a useless one. A friend of the brain: it
## reads and writes the brain's private state, and is only bound to it during update().

const ITEM_WAIT := 0.5
const MINE_ROOM := 8
const DODGE_WAIT := 0.5
const PINEAPPLE_MIN_VALUE := 6.0
const PINEAPPLE_ENEMY_VALUE := 6.0
const PINEAPPLE_REACH := 8

var brain: BotBrain

var _free_area: Dictionary[Vector2i, Vector2i] = {}


func begin_update() -> void:
	_free_area.clear()


func _free_cells() -> Dictionary[Vector2i, Vector2i]:
	if _free_area.is_empty():
		_free_area = brain._search_free()
	return _free_area


func use_item_now(intent: BotBrain.Intent) -> bool:
	match brain._snap.item:
		PowerUp.Kind.BLOWGUN:
			return try_blowgun(intent)
		PowerUp.Kind.HAMMER:
			return _try_hammer(intent)
		PowerUp.Kind.PINEAPPLE:
			return _try_pineapple(intent)
	return false


func use_item_at_spot(intent: BotBrain.Intent) -> bool:
	if brain._snap.item == PowerUp.Kind.MINE:
		return _try_mine(intent)
	return use_item_now(intent)


func think_item(intent: BotBrain.Intent, reachable: Array[Vector2i], reach: BotBrain.Reach) -> void:
	var spot := BotBrain.NO_CELL
	match brain._snap.item:
		PowerUp.Kind.BLOWGUN:
			spot = _blowgun_spot(reachable, reach.depths)
		PowerUp.Kind.HAMMER:
			spot = _hammer_spot(reachable, reach.depths)
		PowerUp.Kind.MINE:
			spot = _mine_spot(reachable, reach.depths)
		PowerUp.Kind.PINEAPPLE:
			spot = _pineapple_spot(reachable, reach.depths)
	if spot != BotBrain.NO_CELL:
		var follows := brain._goal_follows_enemy
		brain._set_goal(BotBrain.Goal.ITEM, BotBrain._path_to(reach.parents, spot))
		brain._goal_follows_enemy = follows
		return
	if (brain._item_held >= brain._profile.item_patience or brain._air.is_walled_in()) and dump_item(intent):
		return
	brain._wander(reachable, reach)


func item_ready() -> bool:
	return brain._item_held >= brain._profile.item_delay


func _may_use(sure: bool) -> bool:
	return brain._item_wait <= 0.0 and item_ready() and (sure or brain._rng.randf() < brain._profile.item_use_chance)


func _use(intent: BotBrain.Intent, direction: Vector2i, sure := false) -> bool:
	if not _may_use(sure):
		return false
	intent.use_item = true
	intent.face = direction
	intent.direction = Vector2i.ZERO
	intent.max_distance = 0.0
	brain._drop_goal()
	brain._item_wait = ITEM_WAIT
	return true


func _safe_to_freeze() -> bool:
	return not brain._snap.grid.is_water(brain._cell) and not brain._danger.has(brain._cell) and brain._can_stay(brain._cell, 0.0)


func _enemy_cells() -> Array[Vector2i]:
	var cells: Array[Vector2i] = []
	for position: Vector2 in brain._snap.enemies:
		cells.append(ArenaGrid.world_to_cell(position))
	return cells


func try_blowgun(intent: BotBrain.Intent) -> bool:
	if brain._snap.item != PowerUp.Kind.BLOWGUN or not _safe_to_freeze():
		return false
	var direction := _dart_direction()
	if direction == Vector2i.ZERO and brain._rng.randf() < brain._profile.dart_miss_chance:
		direction = _near_miss_direction()
	return direction != Vector2i.ZERO and _use(intent, direction)


func _dart_direction() -> Vector2i:
	var players: Dictionary[int, Vector2] = {}
	for index: int in brain._snap.enemies.size():
		players[index + 1] = brain._snap.enemies[index]
	var reach := brain._profile.dart_range * ArenaGrid.CELL_SIZE
	for direction: Vector2i in BotBrain.DIRECTIONS:
		var start := Items.dart_start(brain._snap.position, direction)
		var roughly_ahead := false
		for position: Vector2 in brain._snap.enemies:
			var offset := position - start
			var along := offset.dot(Vector2(direction))
			var across := absf(offset.dot(Vector2(direction.y, direction.x)))
			roughly_ahead = roughly_ahead or (along >= 0.0 and along <= reach + ArenaGrid.CELL_SIZE \
					and across < ArenaGrid.CELL_SIZE)
		if roughly_ahead and Items.trace_dart(brain._snap.grid, start, direction, reach, brain._solid_bombs,
				players, brain._cell).victim != 0:
			return direction
	return Vector2i.ZERO


func _near_miss_direction() -> Vector2i:
	for enemy: Vector2i in _enemy_cells():
		var offset := enemy - brain._cell
		if absi(offset.y) == 1 and absi(offset.x) >= 1 and absi(offset.x) <= brain._profile.dart_range:
			return Vector2i(signi(offset.x), 0)
		if absi(offset.x) == 1 and absi(offset.y) >= 1 and absi(offset.y) <= brain._profile.dart_range:
			return Vector2i(0, signi(offset.y))
	return Vector2i.ZERO


func line_shot(from: Vector2i) -> bool:
	for enemy: Vector2i in _enemy_cells():
		var offset := enemy - from
		if (offset.x != 0 and offset.y != 0) or offset == Vector2i.ZERO:
			continue
		var distance := absi(offset.x) + absi(offset.y)
		if distance > brain._profile.dart_range:
			continue
		var direction := offset / distance
		var clear := true
		for step: int in range(1, distance):
			var cell := from + direction * step
			if not ArenaGrid.lets_flame_through(brain._snap.grid.get_cell(cell)) or brain._solid_bombs.has(cell):
				clear = false
				break
		if clear:
			return true
	return false


func _blowgun_spot(reachable: Array[Vector2i], depths: Dictionary[Vector2i, int]) -> Vector2i:
	var best := BotBrain.NO_CELL
	for cell: Vector2i in reachable:
		if depths[cell] > brain._profile.hunt_reach or brain._bad_spots.has(cell) or brain._snap.grid.is_water(cell) \
				or brain._danger.has(cell) or not line_shot(cell):
			continue
		if best == BotBrain.NO_CELL or depths[cell] < depths[best]:
			best = cell
	brain._goal_follows_enemy = true
	return best


func _try_hammer(intent: BotBrain.Intent) -> bool:
	if brain._snap.item != PowerUp.Kind.HAMMER or not _safe_to_freeze():
		return false
	var enemies := _enemy_cells()
	for direction: Vector2i in BotBrain.DIRECTIONS:
		if enemies.has(Items.hammer_target(brain._cell, direction)) \
				and not brain._solid_bombs.has(Items.hammer_target(brain._cell, direction)):
			return _use(intent, direction)
	for direction: Vector2i in BotBrain.DIRECTIONS:
		if _smash_worth(Items.hammer_target(brain._cell, direction), direction):
			return _use(intent, direction)
	return false


func _smash_worth(target: Vector2i, direction: Vector2i) -> bool:
	if brain._solid_bombs.has(target):
		return false
	match brain._snap.grid.get_cell(target):
		ArenaGrid.Cell.BRICK:
			return true
		ArenaGrid.Cell.TREE:
			return true
		ArenaGrid.Cell.ROCK:
			var behind := target + direction
			if brain._snap.power_ups.has(behind) or brain._snap.grid.get_cell(behind) == ArenaGrid.Cell.TREE:
				return true
			return ArenaGrid.is_inside(behind) and brain._snap.grid.get_cell(behind) == ArenaGrid.Cell.FLOOR \
					and not _free_cells().has(behind)
	return false


func _hammer_spot(reachable: Array[Vector2i], depths: Dictionary[Vector2i, int]) -> Vector2i:
	var enemies := _enemy_cells()
	var best := BotBrain.NO_CELL
	var best_score := -INF
	var best_follows := false
	for cell: Vector2i in reachable:
		if depths[cell] > BotBrain.BRICK_REACH or brain._bad_spots.has(cell) or brain._snap.grid.is_water(cell) \
				or brain._danger.has(cell):
			continue
		var value := 0.0
		var follows := false
		for direction: Vector2i in BotBrain.DIRECTIONS:
			var target := cell + direction
			if brain._profile.hammer_hunt and enemies.has(target) and not brain._solid_bombs.has(target) and depths[cell] <= brain._profile.hunt_reach:
				value = 6.0
				follows = true
			elif _smash_worth(target, direction):
				var worth := BotBrain.BRICK_VALUE if brain._snap.grid.get_cell(target) == ArenaGrid.Cell.BRICK else 2.0
				value = maxf(value, worth)
		if value <= 0.0:
			continue
		var score := value - depths[cell] * 0.7 + brain._rng.randf_range(0.0, 1.5)
		if score > best_score:
			best_score = score
			best = cell
			best_follows = follows
	brain._goal_follows_enemy = best_follows
	return best


func _try_mine(intent: BotBrain.Intent) -> bool:
	if brain._snap.item != PowerUp.Kind.MINE or not _can_bury(brain._cell) or not _leaves_room(brain._cell):
		return false
	return _use(intent, Vector2i.ZERO, true)


func _can_bury(cell: Vector2i) -> bool:
	var mines: Dictionary[Vector2i, bool] = {}
	for mine: BotBrain.MineInfo in brain._snap.mines:
		mines[mine.cell] = true
	return Items.can_bury(brain._snap.grid, cell, brain._solid_bombs, mines, brain._snap.flames)


# After the burial the mine blocks its cell, so the bot is stuck on whichever side it steps
# to. Some neighbour must lead to plenty of free cells, or to a pocket where a bomb still has
# an escape that its flames and the chained mine do not reach.
func _leaves_room(cell: Vector2i) -> bool:
	for direction: Vector2i in BotBrain.DIRECTIONS:
		var first := cell + direction
		if brain._is_blocked(first) or brain._mine_zone.has(first):
			continue
		var seen: Dictionary[Vector2i, bool] = {cell: true, first: true}
		var queue: Array[Vector2i] = [first]
		var head := 0
		while head < queue.size() and queue.size() < MINE_ROOM:
			var current := queue[head]
			head += 1
			for next_direction: Vector2i in BotBrain.DIRECTIONS:
				var next := current + next_direction
				if seen.has(next) or brain._is_blocked(next) or brain._mine_zone.has(next):
					continue
				seen[next] = true
				queue.append(next)
		if queue.size() >= MINE_ROOM or _pocket_has_escape(cell, queue):
			return true
	return false


func _pocket_has_escape(mine: Vector2i, pocket: Array[Vector2i]) -> bool:
	var flame_range := brain._snap.flame_range
	for drop: Vector2i in pocket:
		var blast := Explosion.compute(brain._snap.grid, {drop: flame_range, mine: flame_range}, [drop], [], false)
		for safe: Vector2i in pocket:
			if not blast.has_flame(safe):
				return true
	return false


func _mine_spot(reachable: Array[Vector2i], depths: Dictionary[Vector2i, int]) -> Vector2i:
	var enemies := _enemy_cells()
	var best := BotBrain.NO_CELL
	var best_score := -INF
	for cell: Vector2i in reachable:
		if depths[cell] > brain._profile.mine_reach or brain._bad_spots.has(cell) or brain._mine_zone.has(cell) \
				or brain._danger.has(cell) or not _can_bury(cell):
			continue
		var score := brain._rng.randf_range(0.0, 1.0) - depths[cell] * 0.3
		if brain._profile.careful_mines:
			score += _mine_value(cell, enemies)
		if score > best_score and _leaves_room(cell):
			best_score = score
			best = cell
	return best


func _mine_value(cell: Vector2i, enemies: Array[Vector2i]) -> float:
	var value := 0.0
	var open: Array[Vector2i] = []
	for direction: Vector2i in BotBrain.DIRECTIONS:
		if not brain._snap.grid.is_solid(cell + direction):
			open.append(direction)
		if brain._snap.power_ups.has(cell + direction):
			value += 2.5
	if open.size() == 2 and open[0] == -open[1]:
		value += 2.0
	if brain._snap.power_ups.has(cell):
		value += 3.0
	for enemy: Vector2i in enemies:
		var distance := absi(enemy.x - cell.x) + absi(enemy.y - cell.y)
		value += maxf(6 - distance, 0) * 0.4
	return value


func dump_item(intent: BotBrain.Intent) -> bool:
	match brain._snap.item:
		PowerUp.Kind.MINE:
			return _can_bury(brain._cell) and _leaves_room(brain._cell) and _use(intent, Vector2i.ZERO, true)
		PowerUp.Kind.PINEAPPLE:
			return _try_pineapple(intent, true)
		PowerUp.Kind.BLOWGUN, PowerUp.Kind.HAMMER:
			if not _safe_to_freeze():
				return false
			var best := Vector2i.ZERO
			var best_room := -1
			for direction: Vector2i in BotBrain.DIRECTIONS:
				var front := brain._cell + direction
				if brain._snap.item == PowerUp.Kind.HAMMER and (brain._solid_bombs.has(front) or brain._mine_cells.has(front)):
					continue
				var room := 0
				while room < ArenaGrid.WIDTH and not brain._is_blocked(brain._cell + direction * (room + 1)):
					room += 1
				if brain._snap.item == PowerUp.Kind.HAMMER and _smash_worth(brain._cell + direction, direction):
					room = ArenaGrid.WIDTH + 1
				if room > best_room:
					best_room = room
					best = direction
			return best != Vector2i.ZERO and _use(intent, best, true)
	return false


func _try_pineapple(intent: BotBrain.Intent, dump := false) -> bool:
	if brain._snap.item != PowerUp.Kind.PINEAPPLE or not _safe_to_freeze():
		return false
	var best := Vector2i.ZERO
	var best_value := PINEAPPLE_MIN_VALUE - 0.01
	var enemies := _enemy_cells()
	var safe := _pineapple_directions(enemies)
	for direction: Vector2i in safe:
		var value := _pineapple_value(Items.pineapple_landing(brain._snap.grid, brain._cell, direction), enemies)
		if value > best_value:
			best_value = value
			best = direction
	if best != Vector2i.ZERO:
		return _wind_up(intent, best, dump)
	var at_random := dump or brain._rng.randf() < brain._profile.random_throw_chance
	if safe.is_empty() or not at_random:
		return false
	return _wind_up(intent, safe[brain._rng.randi_range(0, safe.size() - 1)], true)


func _pineapple_directions(enemies: Array[Vector2i]) -> Array[Vector2i]:
	var safe: Array[Vector2i] = []
	for direction: Vector2i in BotBrain.DIRECTIONS:
		var landing := Items.pineapple_landing(brain._snap.grid, brain._cell, direction)
		if _pineapple_safe(landing) and _pineapple_allowed(landing, enemies):
			safe.append(direction)
	return safe


func _wind_up(intent: BotBrain.Intent, direction: Vector2i, sure: bool) -> bool:
	if brain._profile.pineapple_windup <= 0.0:
		return _use(intent, direction, sure)
	if not _may_use(sure):
		return false
	brain._drop_goal()
	brain._windup_face = direction
	brain._windup_left = brain._profile.pineapple_windup
	intent.face = direction
	return true


## Standing still, facing the throw: throws once the wind-up ends, if still safe.
func continue_windup(intent: BotBrain.Intent) -> void:
	var direction := brain._windup_face
	intent.face = direction
	brain._windup_left -= brain._delta
	if brain._windup_left > 0.0:
		return
	brain._windup_face = Vector2i.ZERO
	if brain._snap.item == PowerUp.Kind.PINEAPPLE and _safe_to_freeze() \
			and _pineapple_directions(_enemy_cells()).has(direction):
		_use(intent, direction, true)


func _pineapple_safe(landing: Vector2i) -> bool:
	var throw := BotDanger.pineapple_info(landing, brain._snap.flame_range, Tuning.PINEAPPLE_FLIGHT)
	var danger := BotDanger.danger_map(brain._snap.grid, brain._with_pineapples(brain._bombs, throw), brain._snap.flames, brain._mine_ranges,
			brain._snap.closing, brain._keeper_darts)
	return not danger.has(brain._cell)


func _pineapple_allowed(landing: Vector2i, enemies: Array[Vector2i]) -> bool:
	if brain._profile.pineapple_hunts:
		return true
	var ranges: Dictionary[Vector2i, int] = {landing: brain._snap.flame_range}
	var blast := Explosion.compute(brain._snap.grid, ranges, [landing], [], false)
	for enemy: Vector2i in enemies:
		if blast.has_flame(enemy):
			return false
	return true


func _pineapple_value(landing: Vector2i, enemies: Array[Vector2i]) -> float:
	var ranges: Dictionary[Vector2i, int] = {landing: brain._snap.flame_range}
	var blast := Explosion.compute(brain._snap.grid, ranges, [landing], [], false)
	var value := BotBrain.BRICK_VALUE * blast.destroyed_bricks.size() + brain._profile.tree_value * blast.hit_trees.size()
	for enemy: Vector2i in enemies:
		if blast.has_flame(enemy):
			value += PINEAPPLE_ENEMY_VALUE
	for cell: Vector2i in brain._snap.power_ups:
		if blast.has_flame(cell):
			value -= 1.0
	return value


func _pineapple_spot(reachable: Array[Vector2i], depths: Dictionary[Vector2i, int]) -> Vector2i:
	var enemies: Array[Vector2i] = []
	if brain._profile.pineapple_hunts:
		enemies = _enemy_cells()
	var best := BotBrain.NO_CELL
	var best_score := -INF
	var best_follows := false
	for cell: Vector2i in reachable:
		if depths[cell] > PINEAPPLE_REACH or brain._bad_spots.has(cell) or brain._snap.grid.is_water(cell) \
				or brain._danger.has(cell):
			continue
		var value := 0.0
		var follows := false
		for direction: Vector2i in BotBrain.DIRECTIONS:
			var landing := Items.pineapple_landing(brain._snap.grid, cell, direction)
			var ranges: Dictionary[Vector2i, int] = {landing: brain._snap.flame_range}
			if Explosion.compute(brain._snap.grid, ranges, [landing], [], false).has_flame(cell):
				continue
			var with_enemies := _pineapple_value(landing, enemies)
			if with_enemies > value:
				value = with_enemies
				follows = with_enemies > _pineapple_value(landing, [] as Array[Vector2i])
		if value < PINEAPPLE_MIN_VALUE:
			continue
		var score := value - depths[cell] * 0.7 + brain._rng.randf_range(0.0, 1.5)
		if score > best_score:
			best_score = score
			best = cell
			best_follows = follows
	brain._goal_follows_enemy = best_follows
	return best


func leave_mine_zone(reachable: Array[Vector2i], reach: BotBrain.Reach) -> bool:
	var best := BotBrain.NO_CELL
	for cell: Vector2i in reachable:
		if brain._mine_zone.has(cell):
			continue
		if best == BotBrain.NO_CELL or reach.enters[cell] < reach.enters[best]:
			best = cell
	if best == BotBrain.NO_CELL:
		return false
	brain._set_goal(BotBrain.Goal.WANDER, BotBrain._path_to(reach.parents, best))
	return true


func item_threats() -> Dictionary[Vector2i, bool]:
	var cells: Dictionary[Vector2i, bool] = {}
	for enemy: BotBrain.EnemyInfo in brain._snap.enemy_details:
		var from := ArenaGrid.world_to_cell(enemy.position)
		if enemy.item == PowerUp.Kind.HAMMER:
			cells[ArenaGrid.world_to_cell(Items.hammer_reach(enemy.position, enemy.facing))] = true
		elif enemy.item == PowerUp.Kind.BLOWGUN:
			for step: int in range(1, ArenaGrid.WIDTH):
				var cell := from + enemy.facing * step
				if not ArenaGrid.lets_flame_through(brain._snap.grid.get_cell(cell)) or brain._solid_bombs.has(cell):
					break
				cells[cell] = true
	return cells


func plan_dodge() -> void:
	var threats := item_threats()
	var reach := brain._search(false)
	var best := BotBrain.NO_CELL
	for cell: Vector2i in reach.parents:
		if threats.has(cell) or not brain._can_stay(cell, reach.enters[cell]):
			continue
		if best == BotBrain.NO_CELL or reach.enters[cell] < reach.enters[best]:
			best = cell
	if best == BotBrain.NO_CELL:
		brain._dodge_wait = DODGE_WAIT
		return
	brain._set_goal(BotBrain.Goal.DODGE, BotBrain._path_to(reach.parents, best))
