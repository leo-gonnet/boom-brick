class_name Crabs
extends RefCounted

const NOBODY := 0


## The next cell on the shortest way to a goal (which may itself be blocked, like a bomb), going straight
## on a tie. Stays on `from` when no goal is within `max_steps`.
static func step_towards(from: Vector2i, direction: Vector2i, goals: Dictionary[Vector2i, bool], max_steps: int,
		is_blocked: Callable) -> Vector2i:
	var first := _explore(from, direction, max_steps, is_blocked)
	for cell: Vector2i in first:
		if goals.has(cell) and cell != from:
			return first[cell]
	return from


## The next cell towards the target, or towards the reachable cell nearest to it when it is walled off.
static func approach(from: Vector2i, direction: Vector2i, target: Vector2i, is_blocked: Callable) -> Vector2i:
	var first := _explore(from, direction, ArenaGrid.WIDTH * ArenaGrid.HEIGHT, is_blocked)
	var best := from
	for cell: Vector2i in first:
		if _distance(cell, target) < _distance(best, target) and (cell == target or not is_blocked.call(cell)):
			best = cell
	return first[best]


## The rival nearest on foot, else the nearest as the crow flies; the bomb's owner is spared.
static func pick_target(from: Vector2i, owner_id: int, monkeys: Dictionary[int, Vector2i], is_blocked: Callable) -> int:
	var on_foot := _explore(from, Vector2i.ZERO, ArenaGrid.WIDTH * ArenaGrid.HEIGHT, is_blocked).keys()
	var best := NOBODY
	var best_cost := INF
	for peer_id: int in monkeys:
		var cell := monkeys[peer_id]
		var index := on_foot.find(cell)
		var cost := float(index) if index >= 0 else 1000.0 + _distance(from, cell)
		if peer_id != owner_id and cost < best_cost:
			best = peer_id
			best_cost = cost
	return best


## Mostly straight on; turns back only out of a dead end.
static func wander(from: Vector2i, direction: Vector2i, is_blocked: Callable, rng: RandomNumberGenerator) -> Vector2i:
	var turns: Array[Vector2i] = []
	for way: Vector2i in Explosion.DIRECTIONS:
		if way != direction and way != -direction and not is_blocked.call(from + way):
			turns.append(from + way)
	var ahead := from + direction
	var is_open_ahead: bool = direction != Vector2i.ZERO and not is_blocked.call(ahead)
	if is_open_ahead and (turns.is_empty() or rng.randf() >= Tuning.CRAB_TURN_CHANCE):
		return ahead
	if not turns.is_empty():
		return turns[rng.randi_range(0, turns.size() - 1)]
	return from if is_blocked.call(from - direction) else from - direction


static func carry_speed(fuse_left: float) -> float:
	var burnt := 1.0 - clampf(fuse_left / Tuning.CRAB_FUSE, 0.0, 1.0)
	return lerpf(Tuning.CRAB_CARRY_SPEED, Tuning.CRAB_CARRY_SPEED_MAX, pow(burnt, Tuning.CRAB_SPRINT_CURVE))


static func carried_range(flame_range: int) -> int:
	return maxi(flame_range, mini(flame_range + Tuning.CRAB_RANGE_BONUS, Tuning.CRAB_RANGE_MAX))


static func spawn_delay(crabs: int, rng: RandomNumberGenerator) -> float:
	var span := Tuning.CRAB_SPAWN_DELAY if crabs == 0 else Tuning.CRAB_SECOND_DELAY
	return rng.randf_range(span.x, span.y)


## Free cells with room to walk, a few steps away from every monkey.
static func spawn_cells(monkeys: Array[Vector2i], is_blocked: Callable) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for cell: Vector2i in MapGen.inner_cells():
		if not is_blocked.call(cell) \
				and Explosion.DIRECTIONS.any(func(way: Vector2i) -> bool: return not is_blocked.call(cell + way)) \
				and monkeys.all(func(at: Vector2i) -> bool: return _distance(at, cell) >= Tuning.CRAB_SPAWN_DISTANCE):
			result.append(cell)
	return result


## Every cell within reach, nearest first -> the first step on the way there. Blocked cells end the way.
static func _explore(from: Vector2i, direction: Vector2i, max_steps: int, is_blocked: Callable) \
		-> Dictionary[Vector2i, Vector2i]:
	var first: Dictionary[Vector2i, Vector2i] = {from: from}
	var edge: Array[Vector2i] = [from]
	var directions := _straight_first(direction)
	for step: int in max_steps:
		if edge.is_empty():
			break
		var next_edge: Array[Vector2i] = []
		for cell: Vector2i in edge:
			for way: Vector2i in directions:
				var next := cell + way
				if first.has(next):
					continue
				first[next] = next if cell == from else first[cell]
				if not is_blocked.call(next):
					next_edge.append(next)
		edge = next_edge
	return first


static func _distance(a: Vector2i, b: Vector2i) -> int:
	return absi(a.x - b.x) + absi(a.y - b.y)


static func _straight_first(direction: Vector2i) -> Array[Vector2i]:
	var result := Explosion.DIRECTIONS.duplicate()
	if result.has(direction):
		result.erase(direction)
		result.push_front(direction)
	return result
