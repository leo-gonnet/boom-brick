class_name Items
extends RefCounted

enum Smash { NOTHING, BREAK_BRICK, CLEAR_BLOCK, SHAKE_TREE }

const PEEL_SPEED_PIXELS := Tuning.PEEL_SPEED * ArenaGrid.CELL_SIZE
const PEEL_RADIUS := 0.25 * ArenaGrid.CELL_SIZE
const PEEL_HIT_DISTANCE := 0.6 * ArenaGrid.CELL_SIZE
const PEEL_STEP := 4.0
const PEEL_MAX_DISTANCE := ArenaGrid.WIDTH * ArenaGrid.CELL_SIZE
const NO_CELL := Vector2i(-1000, -1000)
const ARC_HEIGHT := 1.1 * ArenaGrid.CELL_SIZE
const HAND_HEIGHT := 0.4 * ArenaGrid.CELL_SIZE


class PeelHit:
	extends RefCounted
	var travelled := 0.0
	var blocked := false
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

	func update(owner_cell: Vector2i, player_cells: Array[Vector2i]) -> bool:
		if not armed:
			armed = owner_cell != cell
		return armed and player_cells.has(cell)


class Pineapple:
	extends RefCounted
	var id := 0
	var owner_id := 0
	var landing := Vector2i.ZERO
	var flame_range := 0
	var time_left := 0.0


static func peel_start(cell: Vector2i) -> Vector2:
	return ArenaGrid.cell_to_world(cell)


static func trace_peel(grid: ArenaGrid, from: Vector2, direction: Vector2i, distance: float,
		bombs: Dictionary, players: Dictionary[int, Vector2], start_cell: Vector2i) -> PeelHit:
	var hit := PeelHit.new()
	if absi(direction.x) + absi(direction.y) != 1:
		hit.blocked = true
		return hit
	var forward := Vector2(direction)
	var limit := minf(distance, PEEL_MAX_DISTANCE)
	var travelled := 0.0
	while true:
		var point := from + forward * travelled
		var front := ArenaGrid.world_to_cell(point + forward * PEEL_RADIUS)
		if front != start_cell and (grid.is_solid(front) or bombs.has(front)):
			hit.blocked = true
			break
		hit.victim = _peel_victim(point, forward, players)
		if hit.victim != 0 or travelled >= limit:
			break
		travelled = minf(travelled + PEEL_STEP, limit)
	hit.travelled = travelled
	return hit


static func _peel_victim(point: Vector2, forward: Vector2, players: Dictionary[int, Vector2]) -> int:
	var cell := ArenaGrid.world_to_cell(point)
	for peer_id: int in players:
		var position := players[peer_id]
		var near := position.distance_to(point) <= PEEL_HIT_DISTANCE \
				and (position - point).dot(forward) >= -PEEL_RADIUS
		if near or ArenaGrid.world_to_cell(position) == cell:
			return peer_id
	return 0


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


static func hammer_victims(target: Vector2i, players: Dictionary[int, Vector2]) -> Array[int]:
	var result: Array[int] = []
	for peer_id: int in players:
		if ArenaGrid.world_to_cell(players[peer_id]) == target:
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
