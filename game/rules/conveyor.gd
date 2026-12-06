class_name Conveyor
extends RefCounted
## River current (water cells, see [method ArenaGrid.flow]). Pure logic, no nodes.
## Players drift with [method drift] on top of their own move. Bombs and power-ups
## drift cell to cell: from a cell centre, [method next_cell] says where they go next.

const SPEED := Tuning.CONVEYOR_SPEED
const SPEED_PIXELS := SPEED * ArenaGrid.CELL_SIZE


## Position of a player at [param position] after [param delta] seconds of current:
## pushed along the flow of the cell under its centre, with normal collisions. On a
## turn, the current first carries it on to the cell centre, then round the corner.
## Off water: unchanged.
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
			var moved := Movement.move(position, incoming, step, is_solid, ignored)
			if absf(moved[axis] - position[axis]) < step - Movement.EPSILON:
				return moved
			position = moved
			distance -= step
	return Movement.move(position, flow, distance, is_solid, ignored)


## Where an object resting on [param cell] drifts next: the cell downstream, or
## [param cell] itself when it is not water or [param is_taken] (func(cell) -> bool)
## says the next cell is taken.
static func next_cell(grid: ArenaGrid, cell: Vector2i, is_taken: Callable) -> Vector2i:
	var flow := grid.flow(cell)
	if flow == Vector2i.ZERO:
		return cell
	var next := cell + flow
	var taken: bool = is_taken.call(next)
	return cell if taken or grid.is_solid(next) else next


## Flow of the water cell that feeds [param cell] (ZERO if none).
static func _incoming(grid: ArenaGrid, cell: Vector2i) -> Vector2i:
	for direction: Vector2i in [Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]:
		if grid.flow(cell - direction) == direction:
			return direction
	return Vector2i.ZERO
