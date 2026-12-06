class_name BombSlide
extends RefCounted
## Bomb pushing (Glove power-up). Pure logic, no nodes.
##
## A pushed bomb slides cell by cell in the push direction and stops on the last
## free cell before a blocker (wall, brick, other bomb, alive player's centre cell,
## power-up). A bomb only ever explodes centred on a cell: the match checks the
## fuse and chain reactions each time a sliding bomb reaches a cell centre.

## Slide speed in cells per second.
const SPEED := Tuning.BOMB_SLIDE_SPEED
## Slide speed in world units (pixels) per second.
const SPEED_PIXELS := SPEED * ArenaGrid.CELL_SIZE
## Longest possible slide, in cells (safety bound).
const MAX_CELLS := maxi(ArenaGrid.WIDTH, ArenaGrid.HEIGHT)
## How close (world units) a player's edge must be to the bomb's edge to push it.
const CONTACT_SLACK := 2.0


## The cell where a bomb pushed from [param from] in [param direction] stops.
## [param is_blocked] is [code]func(cell: Vector2i) -> bool[/code]. Returns
## [param from] when the first cell is already blocked (no slide).
static func end_cell(from: Vector2i, direction: Vector2i, is_blocked: Callable) -> Vector2i:
	if absi(direction.x) + absi(direction.y) != 1:
		return from
	var cell := from
	for step: int in MAX_CELLS:
		var blocked: bool = is_blocked.call(cell + direction)
		if blocked:
			break
		cell += direction
	return cell


## Every cell the bomb passes through after [param from], up to [param end] included.
static func path(from: Vector2i, end: Vector2i) -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	var offset := end - from
	if offset == Vector2i.ZERO or (offset.x != 0 and offset.y != 0):
		return result
	var step := offset.sign()
	var cell := from
	while cell != end:
		cell += step
		result.append(cell)
	return result


## True if a player at [param player_position] moving in [param direction] presses
## against a bomb on [param bomb_cell]: the bomb is the next cell in that direction
## from the player's centre cell, and the player touches it.
static func is_pressing(player_position: Vector2, direction: Vector2i, bomb_cell: Vector2i) -> bool:
	if absi(direction.x) + absi(direction.y) != 1:
		return false
	if ArenaGrid.world_to_cell(player_position) + direction != bomb_cell:
		return false
	var axis := 0 if direction.x != 0 else 1
	var gap := absf(ArenaGrid.cell_to_world(bomb_cell)[axis] - player_position[axis])
	return gap <= Movement.RADIUS + ArenaGrid.CELL_SIZE / 2.0 + CONTACT_SLACK


## Host check of a push request: the player's last known cell is next to the bomb,
## on the side opposite to [param direction]. A pressing player stands still, so its
## reported position is reliable.
static func is_valid_push(player_cell: Vector2i, bomb_cell: Vector2i, direction: Vector2i) -> bool:
	if absi(direction.x) + absi(direction.y) != 1:
		return false
	return player_cell + direction == bomb_cell
