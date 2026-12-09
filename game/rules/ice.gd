class_name Ice
extends RefCounted

const SPEED := Tuning.ICE_SLIDE_SPEED
const SPEED_PIXELS := SPEED * ArenaGrid.CELL_SIZE


static func is_on_ice(grid: ArenaGrid, position: Vector2) -> bool:
	return grid.is_ice(ArenaGrid.world_to_cell(position))


## A slide is over when its step was cut short or ends off the ice.
static func slide_ended(grid: ArenaGrid, from: Vector2, to: Vector2, distance: float) -> bool:
	var travel := absf(to.x - from.x) + absf(to.y - from.y)
	return travel < distance - Movement.EPSILON or not is_on_ice(grid, to)


static func next_cell(grid: ArenaGrid, cell: Vector2i, direction: Vector2i, is_taken: Callable) -> Vector2i:
	if direction == Vector2i.ZERO or not grid.is_ice(cell):
		return cell
	var next := cell + direction
	var taken: bool = is_taken.call(next)
	return cell if taken or grid.is_solid(next) else next
