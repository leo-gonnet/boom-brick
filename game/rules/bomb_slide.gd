class_name BombSlide
extends RefCounted

const SPEED := Tuning.BOMB_SLIDE_SPEED
const SPEED_PIXELS := SPEED * ArenaGrid.CELL_SIZE
const MAX_CELLS := maxi(ArenaGrid.WIDTH, ArenaGrid.HEIGHT)
const CONTACT_SLACK := 2.0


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


static func time_to(position: Vector2, cell: Vector2i) -> float:
	return position.distance_to(ArenaGrid.cell_to_world(cell)) / SPEED_PIXELS


static func is_pressing(player_position: Vector2, direction: Vector2i, bomb_cell: Vector2i) -> bool:
	if absi(direction.x) + absi(direction.y) != 1:
		return false
	if ArenaGrid.world_to_cell(player_position) + direction != bomb_cell:
		return false
	var axis := 0 if direction.x != 0 else 1
	var gap := absf(ArenaGrid.cell_to_world(bomb_cell)[axis] - player_position[axis])
	return gap <= ArenaGrid.CELL_SIZE + CONTACT_SLACK


static func is_valid_push(player_cell: Vector2i, bomb_cell: Vector2i, direction: Vector2i) -> bool:
	if absi(direction.x) + absi(direction.y) != 1:
		return false
	return player_cell + direction == bomb_cell
