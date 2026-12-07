class_name ArenaGrid
extends RefCounted

enum Cell { FLOOR, WALL, BRICK, ROCK, TREE, TREE_EMPTY, STONE }

const FLOWS: Array[Vector2i] = [Vector2i.ZERO, Vector2i.UP, Vector2i.DOWN, Vector2i.LEFT, Vector2i.RIGHT]

const WIDTH := 13
const HEIGHT := 11
const CELL_SIZE := 64.0
const DEFAULT_BRICK_RATIO := 0.7

var _cells := PackedByteArray()
var _flows := PackedByteArray()


func _init() -> void:
	_cells.resize(WIDTH * HEIGHT)
	_cells.fill(Cell.FLOOR)
	_flows.resize(WIDTH * HEIGHT)
	_flows.fill(0)


static func generate(rng: RandomNumberGenerator, brick_ratio := DEFAULT_BRICK_RATIO) -> ArenaGrid:
	var grid := ArenaGrid.new()
	var safe := {}
	for cell: Vector2i in spawn_safe_cells():
		safe[cell] = true

	var candidates: Array[Vector2i] = []
	for y: int in HEIGHT:
		for x: int in WIDTH:
			var cell := Vector2i(x, y)
			if x == 0 or y == 0 or x == WIDTH - 1 or y == HEIGHT - 1:
				grid.set_cell(cell, Cell.WALL)
			elif x % 2 == 0 and y % 2 == 0:
				grid.set_cell(cell, Cell.WALL)
			elif not safe.has(cell):
				candidates.append(cell)

	for i: int in range(candidates.size() - 1, 0, -1):
		var j := rng.randi_range(0, i)
		var tmp := candidates[i]
		candidates[i] = candidates[j]
		candidates[j] = tmp
	var brick_count := roundi(clampf(brick_ratio, 0.0, 1.0) * candidates.size())
	for i: int in brick_count:
		grid.set_cell(candidates[i], Cell.BRICK)
	return grid


func duplicate() -> ArenaGrid:
	var copy := ArenaGrid.new()
	copy._cells = _cells.duplicate()
	copy._flows = _flows.duplicate()
	return copy


static func from_array(data: PackedByteArray) -> ArenaGrid:
	var size := WIDTH * HEIGHT
	if data.size() != 2 * size:
		return null
	var grid := ArenaGrid.new()
	grid._cells = data.slice(0, size)
	grid._flows = data.slice(size)
	for value: int in grid._cells:
		if value >= Cell.size():
			return null
	for value: int in grid._flows:
		if value >= FLOWS.size():
			return null
	return grid


static func spawn_cells() -> Array[Vector2i]:
	return [
		Vector2i(1, 1),
		Vector2i(WIDTH - 2, HEIGHT - 2),
		Vector2i(WIDTH - 2, 1),
		Vector2i(1, HEIGHT - 2),
	]


static func spawn_safe_cells() -> Array[Vector2i]:
	var result: Array[Vector2i] = []
	for spawn: Vector2i in spawn_cells():
		var step_x := 1 if spawn.x < WIDTH / 2.0 else -1
		var step_y := 1 if spawn.y < HEIGHT / 2.0 else -1
		result.append(spawn)
		result.append(spawn + Vector2i(step_x, 0))
		result.append(spawn + Vector2i(0, step_y))
	return result


static func cell_to_world(cell: Vector2i) -> Vector2:
	return (Vector2(cell) + Vector2(0.5, 0.5)) * CELL_SIZE


static func world_to_cell(position: Vector2) -> Vector2i:
	return Vector2i(floori(position.x / CELL_SIZE), floori(position.y / CELL_SIZE))


static func is_inside(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.x < WIDTH and cell.y < HEIGHT


func get_cell(cell: Vector2i) -> Cell:
	if not is_inside(cell):
		return Cell.WALL
	return _cells[cell.y * WIDTH + cell.x] as Cell


func set_cell(cell: Vector2i, value: Cell) -> void:
	if is_inside(cell):
		_cells[cell.y * WIDTH + cell.x] = value


func is_solid(cell: Vector2i) -> bool:
	return get_cell(cell) != Cell.FLOOR


func is_indestructible(cell: Vector2i) -> bool:
	var kind := get_cell(cell)
	return kind != Cell.FLOOR and kind != Cell.BRICK


func flow(cell: Vector2i) -> Vector2i:
	if not is_inside(cell):
		return Vector2i.ZERO
	return FLOWS[_flows[cell.y * WIDTH + cell.x]]


func set_flow(cell: Vector2i, direction: Vector2i) -> void:
	if is_inside(cell) and FLOWS.has(direction):
		_flows[cell.y * WIDTH + cell.x] = FLOWS.find(direction)


func is_water(cell: Vector2i) -> bool:
	return flow(cell) != Vector2i.ZERO


func count(kind: Cell) -> int:
	return _cells.count(kind)


func to_array() -> PackedByteArray:
	return _cells + _flows
