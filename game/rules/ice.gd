class_name Ice
extends RefCounted
## Christmas ponds. A player who walks onto ice slides straight on, deaf to input, until blocked
## (a solid cell or a bomb) or until their centre leaves the ice. A power-up popped onto ice
## slides away the same way, cell by cell, and stops on the first cell off the ice.

const SPEED := Tuning.ICE_SLIDE_SPEED
const SPEED_PIXELS := SPEED * ArenaGrid.CELL_SIZE


static func is_on_ice(grid: ArenaGrid, position: Vector2) -> bool:
	return grid.is_ice(ArenaGrid.world_to_cell(position))


## One step of a player's slide: back onto the lane centre first, then forward. The slide is
## over when the result is not `distance` further along `direction`, or is off the ice.
static func slide(position: Vector2, direction: Vector2i, distance: float, is_solid: Callable,
		ignored: Array[Vector2i] = []) -> Vector2:
	var side := 1 if direction.x != 0 else 0
	var offset := ArenaGrid.cell_to_world(ArenaGrid.world_to_cell(position))[side] - position[side]
	if absf(offset) > Movement.EPSILON:
		var towards := Vector2i.ZERO
		towards[side] = int(signf(offset))
		position = Movement.move(position, towards, minf(absf(offset), distance), is_solid, ignored)
	return Movement.move(position, direction, distance, is_solid, ignored)


## True when a slide step from `from` to `to` was cut short or ended off the ice.
static func slide_ended(grid: ArenaGrid, from: Vector2, to: Vector2, direction: Vector2i,
		distance: float) -> bool:
	var axis := 0 if direction.x != 0 else 1
	var advanced := (to[axis] - from[axis]) * direction[axis]
	return advanced < distance - Movement.EPSILON or not is_on_ice(grid, to)


## Next cell of a power-up sliding along `direction`, or `cell` when it stops here (off the ice,
## or the next cell is blocked).
static func next_cell(grid: ArenaGrid, cell: Vector2i, direction: Vector2i, is_taken: Callable) -> Vector2i:
	if direction == Vector2i.ZERO or not grid.is_ice(cell):
		return cell
	var next := cell + direction
	var taken: bool = is_taken.call(next)
	return cell if taken or grid.is_solid(next) else next
