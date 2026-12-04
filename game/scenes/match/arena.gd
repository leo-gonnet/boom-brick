class_name Arena
extends Node2D
## Arena display: holds the round's [ArenaGrid] and draws it with two
## [TileMapLayer]s (checkered floor, then walls and bricks). The tile set is built
## in code from the cell sprites. [method destroy_brick] removes a brick with a
## small break effect.

enum Tile { FLOOR, FLOOR_ALT, BORDER, WALL, BRICK }

const TEXTURES: Dictionary[Tile, Texture2D] = {
	Tile.FLOOR: preload("res://assets/sprites/floor.png"),
	Tile.FLOOR_ALT: preload("res://assets/sprites/floor_alt.png"),
	Tile.BORDER: preload("res://assets/sprites/border.png"),
	Tile.WALL: preload("res://assets/sprites/wall.png"),
	Tile.BRICK: preload("res://assets/sprites/brick.png"),
}
const BRICK_DEBRIS_COLOR := Color(0.78, 0.47, 0.2)
## Size of the whole arena in world units.
const PIXEL_SIZE := Vector2(ArenaGrid.WIDTH, ArenaGrid.HEIGHT) * ArenaGrid.CELL_SIZE

## The current round's grid. Shared with the match rules (movement, explosions).
var grid := ArenaGrid.new()

var _floor := TileMapLayer.new()
var _blocks := TileMapLayer.new()
var _effects := Node2D.new()


func _ready() -> void:
	var tile_set := _make_tile_set()
	_floor.name = "Floor"
	_floor.tile_set = tile_set
	_blocks.name = "Blocks"
	_blocks.tile_set = tile_set
	_effects.name = "Effects"
	add_child(_floor)
	add_child(_blocks)
	add_child(_effects)


## Shows [param new_grid] (replaces the previous round's arena).
func build(new_grid: ArenaGrid) -> void:
	grid = new_grid
	_floor.clear()
	_blocks.clear()
	for child: Node in _effects.get_children():
		child.queue_free()
	for y: int in ArenaGrid.HEIGHT:
		for x: int in ArenaGrid.WIDTH:
			var cell := Vector2i(x, y)
			_floor.set_cell(cell, Tile.FLOOR if (x + y) % 2 == 0 else Tile.FLOOR_ALT, Vector2i.ZERO)
			match grid.get_cell(cell):
				ArenaGrid.Cell.WALL:
					_blocks.set_cell(cell, Tile.BORDER if _is_border(cell) else Tile.WALL, Vector2i.ZERO)
				ArenaGrid.Cell.BRICK:
					_blocks.set_cell(cell, Tile.BRICK, Vector2i.ZERO)


## Turns a brick into floor, with a short break effect.
func destroy_brick(cell: Vector2i) -> void:
	if grid.get_cell(cell) != ArenaGrid.Cell.BRICK:
		return
	grid.set_cell(cell, ArenaGrid.Cell.FLOOR)
	_blocks.erase_cell(cell)
	var centre := ArenaGrid.cell_to_world(cell)

	var shard := Sprite2D.new()
	shard.texture = TEXTURES[Tile.BRICK]
	shard.position = centre
	_effects.add_child(shard)
	var tween := shard.create_tween().set_parallel()
	tween.tween_property(shard, "scale", Vector2.ONE * 0.3, 0.3).set_ease(Tween.EASE_IN)
	tween.tween_property(shard, "rotation", randf_range(-0.6, 0.6), 0.3)
	tween.tween_property(shard, "modulate:a", 0.0, 0.3)
	tween.chain().tween_callback(shard.queue_free)

	var debris := CPUParticles2D.new()
	debris.position = centre
	debris.one_shot = true
	debris.explosiveness = 1.0
	debris.amount = 10
	debris.lifetime = 0.5
	debris.spread = 180.0
	debris.direction = Vector2.UP
	debris.initial_velocity_min = 90.0
	debris.initial_velocity_max = 220.0
	debris.gravity = Vector2(0.0, 500.0)
	debris.scale_amount_min = 4.0
	debris.scale_amount_max = 8.0
	debris.color = BRICK_DEBRIS_COLOR
	debris.emitting = true
	debris.finished.connect(debris.queue_free)
	_effects.add_child(debris)


static func _is_border(cell: Vector2i) -> bool:
	return cell.x == 0 or cell.y == 0 or cell.x == ArenaGrid.WIDTH - 1 or cell.y == ArenaGrid.HEIGHT - 1


static func _make_tile_set() -> TileSet:
	var tile_set := TileSet.new()
	var cell_size := int(ArenaGrid.CELL_SIZE)
	tile_set.tile_size = Vector2i(cell_size, cell_size)
	for tile: Tile in TEXTURES:
		var source := TileSetAtlasSource.new()
		source.texture = TEXTURES[tile]
		source.texture_region_size = Vector2i(cell_size, cell_size)
		source.create_tile(Vector2i.ZERO)
		tile_set.add_source(source, tile)
	return tile_set
