class_name Arena
extends Node2D
## Arena display: holds the round's [ArenaGrid] and draws it with two
## [TileMapLayer]s (checkered floor, then blocks), with animated water between them.
## The tile set is built in code from the cell sprites. [method destroy_brick] removes
## a brick with a small break effect; [method set_tree] shows a tree shaken or regrown;
## [method clear_block] smashes a rock or tree (hammer).

enum Tile { FLOOR, FLOOR_ALT, BORDER, WALL, BRICK, ROCK, TREE, TREE_EMPTY }

const TEXTURES: Dictionary[Tile, Texture2D] = {
	Tile.FLOOR: preload("res://assets/sprites/floor.png"),
	Tile.FLOOR_ALT: preload("res://assets/sprites/floor_alt.png"),
	Tile.BORDER: preload("res://assets/sprites/border.png"),
	Tile.WALL: preload("res://assets/sprites/wall.png"),
	Tile.BRICK: preload("res://assets/sprites/brick.png"),
}
## Sprites still being drawn: loaded when present, else the fallback tile tinted.
const OPTIONAL_PATHS: Dictionary[Tile, String] = {
	Tile.ROCK: "res://assets/sprites/rock.png",
	Tile.TREE: "res://assets/sprites/banana_tree.png",
	Tile.TREE_EMPTY: "res://assets/sprites/banana_tree_empty.png",
}
const FALLBACK_TINTS: Dictionary[Tile, Color] = {
	Tile.ROCK: Color(0.75, 0.75, 0.8),
	Tile.TREE: Color(0.5, 1.0, 0.4),
	Tile.TREE_EMPTY: Color(0.35, 0.55, 0.3),
}
const CELL_TILES: Dictionary[ArenaGrid.Cell, Tile] = {
	ArenaGrid.Cell.BRICK: Tile.BRICK,
	ArenaGrid.Cell.ROCK: Tile.ROCK,
	ArenaGrid.Cell.TREE: Tile.TREE,
	ArenaGrid.Cell.TREE_EMPTY: Tile.TREE_EMPTY,
}
## Water sprites: 4-frame loops. Straight pieces flow right (h) and down (v); the
## corner turns from flowing right to flowing down.
const WATER_PATHS: Array[String] = [
	"res://assets/sprites/water_h.png",
	"res://assets/sprites/water_v.png",
	"res://assets/sprites/water_corner.png",
]
const WATER_FRAMES := 4
const WATER_FPS := 6.0
const WATER_FALLBACK_COLOR := Color(0.25, 0.6, 0.9, 0.8)
const BRICK_DEBRIS_COLOR := Color(0.78, 0.47, 0.2)
const BANANA_COLOR := Color(1.0, 0.87, 0.2)
const ROCK_DEBRIS_COLOR := Color(0.6, 0.6, 0.62)
const TREE_DEBRIS_COLOR := Color(0.3, 0.62, 0.2)
## Size of the whole arena in world units.
const PIXEL_SIZE := Vector2(ArenaGrid.WIDTH, ArenaGrid.HEIGHT) * ArenaGrid.CELL_SIZE

## The current round's grid. Shared with the match rules (movement, explosions).
var grid := ArenaGrid.new()

var _floor := TileMapLayer.new()
var _water := Node2D.new()
var _blocks := TileMapLayer.new()
var _effects := Node2D.new()
var _water_time := 0.0


func _ready() -> void:
	var tile_set := _make_tile_set()
	_floor.name = "Floor"
	_floor.tile_set = tile_set
	_blocks.name = "Blocks"
	_blocks.tile_set = tile_set
	_effects.name = "Effects"
	_water.name = "Water"
	add_child(_floor)
	add_child(_water)
	add_child(_blocks)
	add_child(_effects)


func _process(delta: float) -> void:
	_water_time += delta
	var frame := int(_water_time * WATER_FPS) % WATER_FRAMES
	for child: Node in _water.get_children():
		if child is Sprite2D:
			(child as Sprite2D).frame = frame


## Shows [param new_grid] (replaces the previous round's arena).
func build(new_grid: ArenaGrid) -> void:
	grid = new_grid
	_floor.clear()
	_blocks.clear()
	for layer: Node2D in [_effects, _water]:
		for child: Node in layer.get_children():
			child.queue_free()
	for y: int in ArenaGrid.HEIGHT:
		for x: int in ArenaGrid.WIDTH:
			var cell := Vector2i(x, y)
			_floor.set_cell(cell, Tile.FLOOR if (x + y) % 2 == 0 else Tile.FLOOR_ALT, Vector2i.ZERO)
			var kind := grid.get_cell(cell)
			if kind == ArenaGrid.Cell.WALL:
				_blocks.set_cell(cell, Tile.BORDER if _is_border(cell) else Tile.WALL, Vector2i.ZERO)
			elif CELL_TILES.has(kind):
				_blocks.set_cell(cell, CELL_TILES[kind], Vector2i.ZERO)
			if grid.is_water(cell):
				_water.add_child(_make_water(cell))


## Shows the banana tree on [param cell] with or without bananas. Losing them throws
## a few banana bits.
func set_tree(cell: Vector2i, has_bananas: bool) -> void:
	var kind := ArenaGrid.Cell.TREE if has_bananas else ArenaGrid.Cell.TREE_EMPTY
	if grid.get_cell(cell) != ArenaGrid.Cell.TREE and grid.get_cell(cell) != ArenaGrid.Cell.TREE_EMPTY:
		return
	grid.set_cell(cell, kind)
	_blocks.set_cell(cell, CELL_TILES[kind], Vector2i.ZERO)
	if not has_bananas:
		_burst(cell, BANANA_COLOR, 6)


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
	_burst(cell, BRICK_DEBRIS_COLOR, 10)


## Turns a rock or banana tree into floor, with debris.
func clear_block(cell: Vector2i) -> void:
	var kind := grid.get_cell(cell)
	if kind != ArenaGrid.Cell.ROCK and kind != ArenaGrid.Cell.TREE and kind != ArenaGrid.Cell.TREE_EMPTY:
		return
	grid.set_cell(cell, ArenaGrid.Cell.FLOOR)
	_blocks.erase_cell(cell)
	_burst(cell, ROCK_DEBRIS_COLOR if kind == ArenaGrid.Cell.ROCK else TREE_DEBRIS_COLOR, 12)


func _burst(cell: Vector2i, color: Color, amount: int) -> void:
	var debris := CPUParticles2D.new()
	debris.position = ArenaGrid.cell_to_world(cell)
	debris.one_shot = true
	debris.explosiveness = 1.0
	debris.amount = amount
	debris.lifetime = 0.5
	debris.spread = 180.0
	debris.direction = Vector2.UP
	debris.initial_velocity_min = 90.0
	debris.initial_velocity_max = 220.0
	debris.gravity = Vector2(0.0, 500.0)
	debris.scale_amount_min = 4.0
	debris.scale_amount_max = 8.0
	debris.color = color
	debris.emitting = true
	debris.finished.connect(debris.queue_free)
	_effects.add_child(debris)


static func _is_border(cell: Vector2i) -> bool:
	return cell.x == 0 or cell.y == 0 or cell.x == ArenaGrid.WIDTH - 1 or cell.y == ArenaGrid.HEIGHT - 1


## Water piece for [param cell], turned to match its flow.
func _make_water(cell: Vector2i) -> Node2D:
	var flow := grid.flow(cell)
	var incoming := flow
	for direction: Vector2i in ArenaGrid.FLOWS:
		if direction != Vector2i.ZERO and grid.flow(cell - direction) == direction:
			incoming = direction
	var piece := 0 if flow.x != 0 else 1
	if incoming != flow:
		piece = 2
	if not ResourceLoader.exists(WATER_PATHS[piece]):
		var rect := ColorRect.new()
		rect.color = WATER_FALLBACK_COLOR
		rect.size = Vector2.ONE * ArenaGrid.CELL_SIZE
		rect.position = Vector2(cell) * ArenaGrid.CELL_SIZE
		var holder := Node2D.new()
		holder.add_child(rect)
		return holder
	var sprite := Sprite2D.new()
	sprite.texture = load(WATER_PATHS[piece]) as Texture2D
	sprite.hframes = WATER_FRAMES
	sprite.position = ArenaGrid.cell_to_world(cell)
	if piece == 2:
		# Unrotated: in right, out down (a clockwise turn); a counter-clockwise one is mirrored.
		sprite.flip_v = Vector2(incoming).rotated(PI / 2.0).round() != Vector2(flow)
		sprite.rotation = Vector2(incoming).angle()
	else:
		sprite.flip_h = flow == Vector2i.LEFT
		sprite.flip_v = flow == Vector2i.UP
	return sprite


static func _make_tile_set() -> TileSet:
	var tile_set := TileSet.new()
	var cell_size := int(ArenaGrid.CELL_SIZE)
	tile_set.tile_size = Vector2i(cell_size, cell_size)
	var textures: Dictionary[Tile, Texture2D] = TEXTURES.duplicate()
	for tile: Tile in OPTIONAL_PATHS:
		var path := OPTIONAL_PATHS[tile]
		textures[tile] = load(path) as Texture2D if ResourceLoader.exists(path) else TEXTURES[Tile.WALL]
	for tile: Tile in textures:
		var source := TileSetAtlasSource.new()
		source.texture = textures[tile]
		source.texture_region_size = Vector2i(cell_size, cell_size)
		source.create_tile(Vector2i.ZERO)
		if FALLBACK_TINTS.has(tile) and not ResourceLoader.exists(OPTIONAL_PATHS[tile]):
			source.get_tile_data(Vector2i.ZERO, 0).modulate = FALLBACK_TINTS[tile]
		tile_set.add_source(source, tile)
	return tile_set
