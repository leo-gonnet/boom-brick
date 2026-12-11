class_name Items
extends RefCounted

enum Smash { NOTHING, BREAK_BRICK, CLEAR_BLOCK, SHAKE_TREE }

const DART_SPEED_PIXELS := Tuning.DART_SPEED * ArenaGrid.CELL_SIZE
const DART_RADIUS := 0.25 * ArenaGrid.CELL_SIZE
const DART_HIT_DISTANCE := 0.6 * ArenaGrid.CELL_SIZE
const DART_STEP := 4.0
const DART_MAX_DISTANCE := ArenaGrid.WIDTH * ArenaGrid.CELL_SIZE
const NO_CELL := Vector2i(-1000, -1000)
const ARC_HEIGHT := 1.1 * ArenaGrid.CELL_SIZE
const HAND_HEIGHT := 0.4 * ArenaGrid.CELL_SIZE


class DartHit:
	extends RefCounted
	var travelled := 0.0
	var blocked := false
	var stop_cell := NO_CELL
	var victim := 0

	func is_over() -> bool:
		return blocked or victim != 0


class Mine:
	extends RefCounted
	var id := 0
	var cell := Vector2i.ZERO
	var owner_id := 0
	var flame_range := 0
	var armed := false
	## The host saw its owner on it: the owner's position the host knows can lag behind the burial.
	var owner_seen := false
	var age := 0.0

	func update(owner_cell: Vector2i, player_cells: Array[Vector2i], delta: float = 0.0) -> bool:
		age += delta
		if owner_cell == cell:
			owner_seen = true
		elif not armed:
			armed = owner_seen or owner_cell == NO_CELL or age >= Tuning.MINE_ARM_GRACE
		return armed and player_cells.has(cell)


class Pineapple:
	extends RefCounted
	var id := 0
	var owner_id := 0
	var landing := Vector2i.ZERO
	var flame_range := 0
	var time_left := 0.0


static func dart_speed(owner_id: int) -> float:
	return Keeper.DART_SPEED_PIXELS if owner_id == Keeper.OWNER_ID else DART_SPEED_PIXELS


static func dart_start(shooter: Vector2, direction: Vector2i) -> Vector2:
	var centre := ArenaGrid.cell_to_world(ArenaGrid.world_to_cell(shooter))
	return Vector2(shooter.x, centre.y) if direction.x != 0 else Vector2(centre.x, shooter.y)


static func trace_dart(grid: ArenaGrid, from: Vector2, direction: Vector2i, distance: float,
		bombs: Dictionary, players: Dictionary[int, Vector2], start_cell: Vector2i,
		from_keeper := false) -> DartHit:
	var hit := DartHit.new()
	if absi(direction.x) + absi(direction.y) != 1:
		hit.blocked = true
		return hit
	var forward := Vector2(direction)
	var limit := minf(distance, DART_MAX_DISTANCE)
	var travelled := 0.0
	while true:
		var point := from + forward * travelled
		var front := ArenaGrid.world_to_cell(point + forward * DART_RADIUS)
		# Players first: one standing on a bomb is hit before the bomb stops the dart.
		hit.victim = _dart_victim(point, front, forward, players)
		if hit.victim != 0:
			break
		var kind := grid.get_cell(front)
		var open := Keeper.lets_dart_through(kind) if from_keeper else ArenaGrid.lets_flame_through(kind)
		if front != start_cell and (not open or bombs.has(front)):
			hit.blocked = true
			hit.stop_cell = front
			break
		if travelled >= limit:
			break
		travelled = minf(travelled + DART_STEP, limit)
	hit.travelled = travelled
	return hit


static func _dart_victim(point: Vector2, front: Vector2i, forward: Vector2,
		players: Dictionary[int, Vector2]) -> int:
	var cell := ArenaGrid.world_to_cell(point)
	for peer_id: int in players:
		var position := players[peer_id]
		var near := position.distance_to(point) <= DART_HIT_DISTANCE \
				and (position - point).dot(forward) >= -DART_RADIUS
		var player_cell := ArenaGrid.world_to_cell(position)
		if near or player_cell == cell or player_cell == front:
			return peer_id
	return 0


## Where a dart shot from cell stops against blocks and bombs, players aside.
static func dart_end(grid: ArenaGrid, cell: Vector2i, direction: Vector2i, bombs: Dictionary) -> Vector2:
	var last := cell
	while ArenaGrid.is_inside(last + direction) and ArenaGrid.lets_flame_through(grid.get_cell(last + direction)) \
			and not bombs.has(last + direction):
		last += direction
	return ArenaGrid.cell_to_world(last) + Vector2(direction) * (0.5 * ArenaGrid.CELL_SIZE - DART_RADIUS)


## Where a dart knocks a power-up: counted from the victim, back along the dart's lane towards the shooter.
## Only open floor without a bomb (darts also fly over sea). Another power-up there: the next free cell of the way.
## None free: the nearest open cell, replacing the power-up there. No open cell: NO_CELL.
static func knock_cell(grid: ArenaGrid, victim_cell: Vector2i, dart_cell: Vector2i, start_cell: Vector2i,
		direction: Vector2i, bombs: Dictionary, power_ups: Dictionary) -> Vector2i:
	var lane := Vector2i(victim_cell.x, dart_cell.y) if direction.x != 0 else Vector2i(dart_cell.x, victim_cell.y)
	var gap := absi(lane.x - start_cell.x) + absi(lane.y - start_cell.y)
	var preferred := mini(gap, Tuning.DART_KNOCK_CELLS)
	var steps: Array[int] = [preferred]
	for step: int in range(1, gap + 1):
		if step != preferred:
			steps.append(step)
	var open: Array[Vector2i] = []
	for step: int in steps:
		var cell := lane - direction * step
		if step > 0 and not grid.is_solid(cell) and not bombs.has(cell):
			open.append(cell)
	for cell: Vector2i in open:
		if not power_ups.has(cell):
			return cell
	return open[0] if not open.is_empty() else NO_CELL


static func can_bury(grid: ArenaGrid, cell: Vector2i, bombs: Dictionary, mines: Dictionary,
		flames: Dictionary) -> bool:
	return not grid.is_solid(cell) and not grid.is_water(cell) and not bombs.has(cell) \
			and not mines.has(cell) and not flames.has(cell)


static func hammer_target(cell: Vector2i, facing: Vector2i) -> Vector2i:
	return cell + facing


static func hammer_smash(grid: ArenaGrid, target: Vector2i) -> Smash:
	match grid.get_cell(target):
		ArenaGrid.Cell.BRICK:
			return Smash.BREAK_BRICK
		ArenaGrid.Cell.ROCK:
			return Smash.CLEAR_BLOCK
		ArenaGrid.Cell.TREE:
			return Smash.SHAKE_TREE
	return Smash.NOTHING


static func hammer_reach(hammer_position: Vector2, facing: Vector2i) -> Vector2:
	return hammer_position + Vector2(facing) * ArenaGrid.CELL_SIZE


## Players are hit by a cell-sized square in front of the swinger's body, not by the grid cell.
static func hammer_victims(hammer_position: Vector2, facing: Vector2i,
		players: Dictionary[int, Vector2]) -> Array[int]:
	var centre := hammer_reach(hammer_position, facing)
	var half := 0.5 * ArenaGrid.CELL_SIZE
	var result: Array[int] = []
	for peer_id: int in players:
		var offset := players[peer_id] - centre
		if absf(offset.x) < half and absf(offset.y) < half:
			result.append(peer_id)
	return result


static func pineapple_landing(grid: ArenaGrid, from: Vector2i, facing: Vector2i) -> Vector2i:
	if absi(facing.x) + absi(facing.y) != 1:
		return from
	for distance: int in range(Tuning.PINEAPPLE_DISTANCE, 0, -1):
		var cell := from + facing * distance
		if ArenaGrid.is_inside(cell) and not grid.is_solid(cell):
			return cell
	return from


static func arc_height(progress: float) -> float:
	var t := clampf(progress, 0.0, 1.0)
	return 4.0 * ARC_HEIGHT * t * (1.0 - t) + HAND_HEIGHT * (1.0 - t)


static func arc_ground(from: Vector2, to: Vector2, progress: float) -> Vector2:
	return from.lerp(to, clampf(progress, 0.0, 1.0))
