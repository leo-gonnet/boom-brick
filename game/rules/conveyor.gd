class_name Conveyor
extends RefCounted

const SPEED := Tuning.CONVEYOR_SPEED
const SPEED_PIXELS := SPEED * ArenaGrid.CELL_SIZE


static func drift(grid: ArenaGrid, position: Vector2, delta: float, is_solid: Callable,
		ignored: Array[Vector2i] = [], walk := Vector2i.ZERO, walk_speed := 0.0) -> Vector2:
	var cell := ArenaGrid.world_to_cell(position)
	var flow := grid.flow(cell)
	if flow == Vector2i.ZERO:
		return position
	var distance := SPEED_PIXELS * delta
	if walk != Vector2i.ZERO and walk != flow and walk != -flow:
		distance = side_push(walk_speed) * ArenaGrid.CELL_SIZE * delta
	var incoming := _incoming(grid, cell)
	if incoming != Vector2i.ZERO and incoming != flow:
		var axis := 0 if incoming.x != 0 else 1
		var to_centre := (ArenaGrid.cell_to_world(cell)[axis] - position[axis]) * incoming[axis]
		if to_centre > Movement.EPSILON:
			var step := minf(distance, to_centre)
			var moved := _carry(position, incoming, step, is_solid, ignored)
			if absf(moved[axis] - position[axis]) < step - Movement.EPSILON:
				return moved
			position = moved
			distance -= step
	return _carry(position, flow, distance, is_solid, ignored)


# Walking sideways first takes back what the current pushed, so a push as fast as the walk
# would keep a confused player on the water.
static func side_push(walk_speed: float) -> float:
	return minf(SPEED, walk_speed * Tuning.CONVEYOR_SIDE_PUSH)


static func next_cell(grid: ArenaGrid, cell: Vector2i, is_taken: Callable) -> Vector2i:
	var flow := grid.flow(cell)
	if flow == Vector2i.ZERO:
		return cell
	var next := cell + flow
	var taken: bool = is_taken.call(next)
	return cell if taken or grid.is_solid(next) else next


# No recentring, so the current never pulls back a player who walks out of it sideways.
# But when a side block (a bomb's corner) stops the push, slide back onto the lane like a
# walking player does, instead of sticking to the corner.
static func _carry(position: Vector2, direction: Vector2i, distance: float, is_solid: Callable,
		ignored: Array[Vector2i]) -> Vector2:
	var moved := Movement.move(position, direction, distance, is_solid, ignored, false)
	var left := distance - moved.distance_to(position)
	if left <= Movement.EPSILON:
		return moved
	return Movement.move(moved, direction, left, is_solid, ignored, true)


static func _incoming(grid: ArenaGrid, cell: Vector2i) -> Vector2i:
	for direction: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
		if grid.flow(cell - direction) == direction:
			return direction
	return Vector2i.ZERO
