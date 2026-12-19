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


## When a mad keeper shows up, picks his lane and starts to aim: he fires at visit_time.
static func aim_time(visit: int) -> float:
	return visit_time(visit) - Tuning.KEEPER_AIM


## The host sends a mad keeper's aim ahead of aim_time; every peer shows it only from aim_time.
static func aim_send_time(visit: int) -> float:
	return aim_time(visit) - Tuning.KEEPER_AIM_SEND_LEAD


static func land_time(visit: int) -> float:
	return visit_time(visit) + Tuning.KEEPER_THROW_FLIGHT


static func arrive_time(visit: int, mood: Mood) -> float:
	return plan_time(visit) if mood == Mood.FEED else aim_time(visit)


static func leave_time(visit: int, mood: Mood) -> float:
	if mood == Mood.FEED:
		return land_time(visit) + Tuning.KEEPER_FEED_LINGER
	return visit_time(visit) + Tuning.KEEPER_MAD_LINGER


## A random post whose dart reaches a player, with no player in its lane too close to the keeper.
## Without one, he still aims at a random player, from the farther wall. NO_POST without players.
static func aim_post(grid: ArenaGrid, players: Array[Vector2i], rng: RandomNumberGenerator,
		bombs: Dictionary = {}) -> Vector2i:
	var posts: Array[Vector2i] = []
	for y: int in range(1, ArenaGrid.HEIGHT - 1):
		for x: int in [0, ArenaGrid.WIDTH - 1]:
			var cells := lane(grid, Vector2i(x, y), bombs)
			var reaches := false
			var near := false
			for cell: Vector2i in players:
				if cells.has(cell):
					reaches = true
					near = near or absi(cell.x - x) < Tuning.KEEPER_MIN_DISTANCE
			if reaches and not near:
				posts.append(Vector2i(x, y))
	if not posts.is_empty():
		return posts[rng.randi_range(0, posts.size() - 1)]
	if players.is_empty():
		return NO_POST
	var target := players[rng.randi_range(0, players.size() - 1)]
	var far_x := 0 if target.x * 2 >= ArenaGrid.WIDTH - 1 else ArenaGrid.WIDTH - 1
	return Vector2i(far_x, clampi(target.y, 1, ArenaGrid.HEIGHT - 2))


## Seconds from his shot until the dart hits a player standing in cell: it leaves from the muzzle and hits
## as soon as its tip enters the player's cell.
static func dart_arrival(post: Vector2i, cell: Vector2i) -> float:
	var lead := Tuning.KEEPER_DART_MUZZLE + 0.5 + Items.DART_RADIUS / ArenaGrid.CELL_SIZE
	return maxf(absi(cell.x - post.x) - lead, 0.0) / Tuning.KEEPER_DART_SPEED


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
