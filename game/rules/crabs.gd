class_name Crabs
extends RefCounted

const START_CELLS := MapGen.REEF_CROSS_ENDS


## The next cell on the shortest way to a goal (which may itself be blocked, like a bomb), going straight
## on a tie. Stays on `from` when no goal is within `max_steps`.
static func step_towards(from: Vector2i, direction: Vector2i, goals: Dictionary[Vector2i, bool], max_steps: int,
		is_blocked: Callable) -> Vector2i:
	var first: Dictionary[Vector2i, Vector2i] = {from: from}
	var edge: Array[Vector2i] = [from]
	var directions := _straight_first(direction)
	for step: int in max_steps:
		var next_edge: Array[Vector2i] = []
		for cell: Vector2i in edge:
			for way: Vector2i in directions:
				var next := cell + way
				if first.has(next):
					continue
				first[next] = next if cell == from else first[cell]
				if goals.has(next):
					return first[next]
				if not is_blocked.call(next):
					next_edge.append(next)
		edge = next_edge
	return from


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
	return lerpf(Tuning.CRAB_CARRY_SPEED_MAX, Tuning.CRAB_CARRY_SPEED, clampf(fuse_left / Tuning.BOMB_FUSE, 0.0, 1.0))


static func _straight_first(direction: Vector2i) -> Array[Vector2i]:
	var result := Explosion.DIRECTIONS.duplicate()
	if result.has(direction):
		result.erase(direction)
		result.push_front(direction)
	return result
