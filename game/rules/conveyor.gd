class_name Conveyor
extends RefCounted

const SPEED := Tuning.CONVEYOR_SPEED
const SPEED_PIXELS := SPEED * ArenaGrid.CELL_SIZE


static func drift(grid: ArenaGrid, position: Vector2, delta: float, is_solid: Callable,
		ignored: Array[Vector2i] = []) -> Vector2:
	var cell := ArenaGrid.world_to_cell(position)
	var flow := grid.flow(cell)
	if flow == Vector2i.ZERO:
		return position
	var distance := SPEED_PIXELS * delta
	var incoming := _incoming(grid, cell)
	if incoming != Vector2i.ZERO and incoming != flow:
		var axis := 0 if incoming.x != 0 else 1
		var to_centre := (ArenaGrid.cell_to_world(cell)[axis] - position[axis]) * incoming[axis]
		if to_centre > Movement.EPSILON:
			var step := minf(distance, to_centre)
			var moved := Movement.move(position, incoming, step, is_solid, ignored, false)
			if absf(moved[axis] - position[axis]) < step - Movement.EPSILON:
				return moved
			position = moved
			distance -= step
	# No recentring: the current must not pull back a player who walks out of it sideways.
	return Movement.move(position, flow, distance, is_solid, ignored, false)


static func next_cell(grid: ArenaGrid, cell: Vector2i, is_taken: Callable) -> Vector2i:
	var flow := grid.flow(cell)
	if flow == Vector2i.ZERO:
		return cell
	var next := cell + flow
	var taken: bool = is_taken.call(next)
	return cell if taken or grid.is_solid(next) else next


static func _incoming(grid: ArenaGrid, cell: Vector2i) -> Vector2i:
	for direction: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
		if grid.flow(cell - direction) == direction:
			return direction
	return Vector2i.ZERO
