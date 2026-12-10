class_name Keeper
extends RefCounted

enum Mood { FEED, MAD }

## Dart owner id of the keeper's darts (no player has id 0).
const OWNER_ID := 0
const NO_POST := Vector2i(-1, -1)
const RANGE := ArenaGrid.WIDTH - 2
const DART_SPEED_PIXELS := Tuning.KEEPER_DART_SPEED * ArenaGrid.CELL_SIZE


static func visit_time(visit: int) -> float:
	return Tuning.KEEPER_FIRST + visit * Tuning.KEEPER_INTERVAL


static func plan_time(visit: int) -> float:
	return visit_time(visit) - Tuning.KEEPER_WARNING


static func planned_by(time: float) -> int:
	if time < plan_time(0):
		return 0
	return floori((time - plan_time(0)) / Tuning.KEEPER_INTERVAL + 0.000001) + 1


static func forced_shot_time(visit: int) -> float:
	return visit_time(visit) + Tuning.KEEPER_MAX_AIM


static func land_time(visit: int) -> float:
	return visit_time(visit) + Tuning.KEEPER_THROW_FLIGHT


## shot_at is the round time of his dart, or negative while he has not fired.
static func leave_time(visit: int, mood: Mood, shot_at: float) -> float:
	if mood == Mood.FEED:
		return land_time(visit) + Tuning.KEEPER_FEED_LINGER
	return (shot_at if shot_at >= 0.0 else forced_shot_time(visit)) + Tuning.KEEPER_MAD_LINGER


static func fires(time: float, visit: int, still_time: float) -> bool:
	return time >= visit_time(visit) and (still_time >= Tuning.KEEPER_STILL_TIME or time >= forced_shot_time(visit))


## His post in the target's row: on his own wall if his dart reaches the target from there and not too close,
## else on the other wall if it reaches from there.
static func track_post(grid: ArenaGrid, post: Vector2i, target: Vector2i, bombs: Dictionary = {}) -> Vector2i:
	var row := clampi(target.y, 1, ArenaGrid.HEIGHT - 2)
	var here := Vector2i(post.x, row)
	var there := Vector2i(ArenaGrid.WIDTH - 1 - post.x, row)
	var near := absi(target.x - here.x) < Tuning.KEEPER_MIN_DISTANCE
	if lane(grid, here, bombs).has(target) and not near:
		return here
	if lane(grid, there, bombs).has(target):
		return there
	return here


static func direction(post: Vector2i) -> Vector2i:
	return Vector2i.RIGHT if post.x == 0 else Vector2i.LEFT


static func is_valid_post(post: Vector2i) -> bool:
	return (post.x == 0 or post.x == ArenaGrid.WIDTH - 1) and post.y >= 1 and post.y <= ArenaGrid.HEIGHT - 2


static func pick_mood(rng: RandomNumberGenerator) -> Mood:
	return Mood.FEED if rng.randf() < Tuning.KEEPER_FEED_CHANCE else Mood.MAD


static func lets_dart_through(kind: ArenaGrid.Cell) -> bool:
	return kind != ArenaGrid.Cell.WALL


static func pick_post(grid: ArenaGrid, rng: RandomNumberGenerator) -> Vector2i:
	var posts: Array[Vector2i] = []
	for y: int in range(1, ArenaGrid.HEIGHT - 1):
		for x: int in [0, ArenaGrid.WIDTH - 1]:
			var post := Vector2i(x, y)
			if not lane(grid, post).is_empty():
				posts.append(post)
	if posts.is_empty():
		return Vector2i(0, rng.randi_range(1, ArenaGrid.HEIGHT - 2))
	return posts[rng.randi_range(0, posts.size() - 1)]


## Where a dart leaves the keeper's blowgun: still in his wall cell, so a block right in front stops it.
static func dart_start(post: Vector2i) -> Vector2:
	return ArenaGrid.cell_to_world(post) + Vector2(direction(post)) * ArenaGrid.CELL_SIZE * Tuning.KEEPER_DART_MUZZLE


static func can_land(grid: ArenaGrid, cell: Vector2i, bombs: Dictionary, power_ups: Dictionary) -> bool:
	return ArenaGrid.is_inside(cell) and grid.get_cell(cell) == ArenaGrid.Cell.FLOOR and not grid.is_water(cell) \
			and not bombs.has(cell) and not power_ups.has(cell)


static func pick_feed_cells(grid: ArenaGrid, bombs: Dictionary, power_ups: Dictionary,
		rng: RandomNumberGenerator) -> Array[Vector2i]:
	var candidates: Array[Vector2i] = []
	for y: int in range(1, ArenaGrid.HEIGHT - 1):
		for x: int in range(1, ArenaGrid.WIDTH - 1):
			if can_land(grid, Vector2i(x, y), bombs, power_ups):
				candidates.append(Vector2i(x, y))
	var count := mini(rng.randi_range(Tuning.KEEPER_FEED_MIN, Tuning.KEEPER_FEED_MAX), candidates.size())
	var result: Array[Vector2i] = []
	for index: int in count:
		var pick := rng.randi_range(index, candidates.size() - 1)
		var cell := candidates[pick]
		candidates[pick] = candidates[index]
		candidates[index] = cell
		result.append(cell)
	return result


static func lane(grid: ArenaGrid, post: Vector2i, bombs: Dictionary = {}) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var at := post + direction(post)
	for index: int in RANGE:
		var kind := grid.get_cell(at)
		if not lets_dart_through(kind) or bombs.has(at):
			break
		if ArenaGrid.lets_flame_through(kind):
			result.append(at)
		at += direction(post)
	return result
