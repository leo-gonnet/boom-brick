class_name Items
extends RefCounted
## Consumable item rules: banana peel flight, buried mines and hammer smashes.
## Pure logic, no nodes. Positions are world units (pixels).
## [br][br]
## Banana: the peel flies straight from the centre of the thrower's cell. It stops when
## its front enters a solid cell or a bomb cell (never the start cell), or when it
## reaches a player: their centre cell is the peel's cell, or their centre is within
## [constant PEEL_HIT_DISTANCE] and not behind the peel.[br]
## Mine: arms once its owner's centre is off its cell; armed, it explodes when any
## player's centre is on its cell. A flame on its cell also sets it off (the match
## feeds it to [method Explosion.compute] like a bomb).[br]
## Hammer: hits the cell in front of the user (see [enum Smash]) and kills every
## player whose centre cell is that cell.

## What a hammer does to the target cell. Bombs, floor and walls: nothing.
enum Smash { NOTHING, BREAK_BRICK, CLEAR_BLOCK }

const PEEL_SPEED_PIXELS := Tuning.PEEL_SPEED * ArenaGrid.CELL_SIZE
## Half the peel's length: its front is this far ahead of its centre.
const PEEL_RADIUS := 0.25 * ArenaGrid.CELL_SIZE
const PEEL_HIT_DISTANCE := 0.6 * ArenaGrid.CELL_SIZE
const PEEL_STEP := 4.0
## Safety bound on one trace (the border walls stop every peel well before).
const PEEL_MAX_DISTANCE := ArenaGrid.WIDTH * ArenaGrid.CELL_SIZE
## Owner cell value for a mine whose owner is dead or gone.
const NO_CELL := Vector2i(-1000, -1000)


## Outcome of [method trace_peel].
class PeelHit:
	extends RefCounted
	## Distance flown before the hit (or the whole distance when nothing was hit).
	var travelled := 0.0
	## Stopped by a solid cell or a bomb.
	var blocked := false
	## Player hit (0 = none; player ids are never 0).
	var victim := 0

	func is_over() -> bool:
		return blocked or victim != 0


## A buried mine (host only).
class Mine:
	extends RefCounted
	var id := 0
	var cell := Vector2i.ZERO
	var owner_id := 0
	var flame_range := 0
	var armed := false

	## One host tick. [param owner_cell] is the owner's centre cell ([constant NO_CELL]
	## when dead or gone); [param player_cells] the centre cells of living players.
	## Returns true when the mine must explode now.
	func update(owner_cell: Vector2i, player_cells: Array[Vector2i]) -> bool:
		if not armed:
			armed = owner_cell != cell
		return armed and player_cells.has(cell)


## Start point of a peel thrown by a player whose centre is in [param cell].
static func peel_start(cell: Vector2i) -> Vector2:
	return ArenaGrid.cell_to_world(cell)


## Flies a peel from [param from] in [param direction] for up to [param distance] and
## returns the first thing it meets. [param bombs] is any Dictionary keyed by bomb
## cells; [param players] maps the ids of the living players it may hit (never the
## thrower) to their positions; [param start_cell] never blocks it.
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


## True if a mine may be buried on [param cell]: plain floor (not water), no bomb, mine
## or flame there. The three Dictionaries are keyed by cell.
static func can_bury(grid: ArenaGrid, cell: Vector2i, bombs: Dictionary, mines: Dictionary,
		flames: Dictionary) -> bool:
	return not grid.is_solid(cell) and not grid.is_water(cell) and not bombs.has(cell) \
			and not mines.has(cell) and not flames.has(cell)


## Cell hit by a hammer swung by a player whose centre is in [param cell].
static func hammer_target(cell: Vector2i, facing: Vector2i) -> Vector2i:
	return cell + facing


static func hammer_smash(grid: ArenaGrid, target: Vector2i) -> Smash:
	match grid.get_cell(target):
		ArenaGrid.Cell.BRICK:
			return Smash.BREAK_BRICK
		ArenaGrid.Cell.ROCK, ArenaGrid.Cell.TREE, ArenaGrid.Cell.TREE_EMPTY:
			return Smash.CLEAR_BLOCK
	return Smash.NOTHING


## Ids of the [param players] (id -> position) whose centre cell is [param target].
static func hammer_victims(target: Vector2i, players: Dictionary[int, Vector2]) -> Array[int]:
	var result: Array[int] = []
	for peer_id: int in players:
		if ArenaGrid.world_to_cell(players[peer_id]) == target:
			result.append(peer_id)
	return result
