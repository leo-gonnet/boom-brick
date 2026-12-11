class_name IntroStage
extends Node2D

const BOMB_SCENE := preload("res://scenes/match/bomb.tscn")
const FLAME_SCENE := preload("res://scenes/match/flame.tscn")
const POWER_UP_SCENE := preload("res://scenes/match/power_up.tscn")
const FLOOR_TEXTURE := preload("res://assets/sprites/floor.png")
const FLOOR_ALT_TEXTURE := preload("res://assets/sprites/floor_alt.png")
const WALL_TEXTURE := preload("res://assets/sprites/wall.png")
const BRICK_TEXTURE := preload("res://assets/sprites/brick.png")
const DEAD_TEXTURE := preload("res://assets/sprites/player_dead.png")
const MONKEY_PATH := "res://assets/sprites/player_%s.png"
const FACINGS: Array[Vector2i] = [Vector2i.DOWN, Vector2i.UP, Vector2i.LEFT, Vector2i.RIGHT]
const STEP_TIME := 1.0 / Tuning.BASE_SPEED
const FUSE_TIME := 2.2
const HOP_HEIGHT := 4.0
const HOP_SPEED := 14.0
const BREAK_TIME := 0.3
const DEATH_TIME := 0.8
const CHEER_TIME := Player.CHEER_HOP_TIME / 2.0
const BOMB_PRESS_TIME := 0.25

var map_size := Vector2i.ZERO
## When set, it shows the presses that steer the first monkey.
var controls: TouchControls

var _grid := ArenaGrid.new()
var _bricks: Dictionary[Vector2i, Sprite2D] = {}
var _bombs: Dictionary[Vector2i, Node2D] = {}
var _bomb_ranges: Dictionary[Vector2i, int] = {}
var _power_ups: Dictionary[Vector2i, PowerUpItem] = {}
var _monkeys: Array[Sprite2D] = []
var _last_positions: Dictionary[Sprite2D, Vector2] = {}
var _walking: Dictionary[Sprite2D, bool] = {}
var _walk_ends: Dictionary[Sprite2D, Vector2i] = {}
var _pilot_direction := Vector2i.ZERO
var _bomb_held := false
var _walk_time := 0.0
var _ground := Node2D.new()
var _items := Node2D.new()
var _flames := Node2D.new()
var _actors := Node2D.new()


## Rows of "." floor, "#" wall and "B" brick. Everything outside the map is wall.
func build(rows: PackedStringArray) -> void:
	for layer: Node2D in [_ground, _items, _flames, _actors]:
		add_child(layer)
	map_size = Vector2i(rows[0].length(), rows.size())
	for x: int in ArenaGrid.WIDTH:
		for y: int in ArenaGrid.HEIGHT:
			_grid.set_cell(Vector2i(x, y), ArenaGrid.Cell.WALL)
	for y: int in rows.size():
		for x: int in rows[y].length():
			var cell := Vector2i(x, y)
			var kind := rows[y][x]
			_add_sprite(_ground, FLOOR_TEXTURE if (x + y) % 2 == 0 else FLOOR_ALT_TEXTURE, cell)
			if kind == "#":
				_add_sprite(_ground, WALL_TEXTURE, cell)
			elif kind == "B":
				_bricks[cell] = _add_sprite(_ground, BRICK_TEXTURE, cell)
				_grid.set_cell(cell, ArenaGrid.Cell.BRICK)
			else:
				_grid.set_cell(cell, ArenaGrid.Cell.FLOOR)


func pixel_size() -> Vector2:
	return Vector2(map_size) * ArenaGrid.CELL_SIZE


func add_monkey(color: String, cell: Vector2i, facing := Vector2i.DOWN) -> Sprite2D:
	var monkey := Sprite2D.new()
	monkey.texture = load(MONKEY_PATH % color) as Texture2D
	monkey.hframes = FACINGS.size()
	monkey.frame = FACINGS.find(facing)
	monkey.position = ArenaGrid.cell_to_world(cell)
	_actors.add_child(monkey)
	_monkeys.append(monkey)
	_walk_ends[monkey] = cell
	return monkey


func add_power_up(cell: Vector2i, kind: PowerUp.Kind) -> void:
	var item := POWER_UP_SCENE.instantiate() as PowerUpItem
	_items.add_child(item)
	item.setup(cell, kind)
	_power_ups[cell] = item


## Walks the monkey from the end of its last planned walk, from start_time. Returns when it arrives.
func walk(monkey: Sprite2D, path: Array[Vector2i], start_time: float) -> float:
	var tween := create_tween()
	tween.tween_interval(start_time)
	var from := _walk_ends[monkey]
	var time := start_time
	for target: Vector2i in path:
		var steps := absi(target.x - from.x) + absi(target.y - from.y)
		var direction := (target - from) / maxi(steps, 1)
		tween.tween_property(monkey, "frame", FACINGS.find(direction), 0.0)
		if _is_pilot(monkey):
			tween.tween_callback(_steer.bind(direction))
		tween.tween_property(monkey, "position", ArenaGrid.cell_to_world(target), steps * STEP_TIME)
		tween.tween_callback(_take_power_up.bind(target))
		time += steps * STEP_TIME
		from = target
	if _is_pilot(monkey):
		tween.tween_callback(_steer.bind(Vector2i.ZERO))
	_walk_ends[monkey] = from
	return time


func at(time: float, action: Callable) -> void:
	create_tween().tween_callback(action).set_delay(time)


## The bomb goes off after FUSE_TIME, with the real flame rules.
func drop_bomb(cell: Vector2i, flame_range: int) -> void:
	var bomb := BOMB_SCENE.instantiate() as Node2D
	bomb.position = ArenaGrid.cell_to_world(cell)
	_items.add_child(bomb)
	_bombs[cell] = bomb
	_bomb_ranges[cell] = flame_range
	Audio.play("bomb_place")
	at(FUSE_TIME, _explode.bind(cell))
	_hold_bomb(true)
	at(BOMB_PRESS_TIME, _hold_bomb.bind(false))


func cheer(monkey: Sprite2D) -> void:
	Audio.play("round_win", 0.0)
	var tween := create_tween().set_loops(Player.CHEER_HOPS)
	tween.tween_property(monkey, "offset:y", -Player.CHEER_HEIGHT, CHEER_TIME).set_ease(Tween.EASE_OUT)
	tween.tween_property(monkey, "offset:y", 0.0, CHEER_TIME).set_ease(Tween.EASE_IN)


func _process(delta: float) -> void:
	_walk_time += delta
	var hop := absf(sin(_walk_time * HOP_SPEED))
	for monkey: Sprite2D in _monkeys:
		if not monkey.visible:
			continue
		var moved: bool = _last_positions.get(monkey, monkey.position) != monkey.position
		_last_positions[monkey] = monkey.position
		if moved:
			monkey.offset.y = -hop * HOP_HEIGHT
		elif _walking.get(monkey, false):
			monkey.offset.y = 0.0
		_walking[monkey] = moved


func _is_pilot(monkey: Sprite2D) -> bool:
	return controls != null and monkey == _monkeys[0]


func _steer(direction: Vector2i) -> void:
	_pilot_direction = direction
	controls.show_press(_pilot_direction, _bomb_held)


func _hold_bomb(held: bool) -> void:
	if controls == null:
		return
	_bomb_held = held
	controls.show_press(_pilot_direction, _bomb_held)


func _take_power_up(cell: Vector2i) -> void:
	if not _power_ups.has(cell):
		return
	_power_ups[cell].take()
	_power_ups.erase(cell)
	Audio.play("powerup_pickup")


func _explode(cell: Vector2i) -> void:
	if not _bombs.has(cell):
		return
	var result := Explosion.compute(_grid, _bomb_ranges, [cell])
	for bomb_cell: Vector2i in result.exploded_bombs:
		_bombs[bomb_cell].queue_free()
		_bombs.erase(bomb_cell)
		_bomb_ranges.erase(bomb_cell)
	for flame_cell: Vector2i in result.flames:
		var flame := FLAME_SCENE.instantiate() as FlameCell
		flame.position = ArenaGrid.cell_to_world(flame_cell)
		_flames.add_child(flame)
		flame.setup(result.flames[flame_cell].links)
	for brick_cell: Vector2i in result.destroyed_bricks:
		_break_brick(brick_cell)
	for monkey: Sprite2D in _monkeys:
		if monkey.visible and result.has_flame(Vector2i(monkey.position / ArenaGrid.CELL_SIZE)):
			_kill(monkey)
	Audio.play("explosion")


func _break_brick(cell: Vector2i) -> void:
	_grid.set_cell(cell, ArenaGrid.Cell.FLOOR)
	var brick: Sprite2D = _bricks[cell]
	_bricks.erase(cell)
	var tween := brick.create_tween().set_parallel()
	tween.tween_property(brick, "scale", Vector2.ONE * 0.3, BREAK_TIME).set_ease(Tween.EASE_IN)
	tween.tween_property(brick, "rotation", 0.4, BREAK_TIME)
	tween.tween_property(brick, "modulate:a", 0.0, BREAK_TIME)
	tween.chain().tween_callback(brick.queue_free)
	Audio.play("brick_break")


func _kill(monkey: Sprite2D) -> void:
	monkey.hide()
	var puff := _add_sprite(_actors, DEAD_TEXTURE, Vector2i(monkey.position / ArenaGrid.CELL_SIZE))
	puff.scale = Vector2.ONE * 0.5
	var tween := puff.create_tween()
	tween.tween_property(puff, "scale", Vector2.ONE * 1.15, 0.2).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	tween.tween_property(puff, "modulate:a", 0.0, DEATH_TIME - 0.2)
	Audio.play("player_death")


func _add_sprite(layer: Node2D, texture: Texture2D, cell: Vector2i) -> Sprite2D:
	var sprite := Sprite2D.new()
	sprite.texture = texture
	sprite.position = ArenaGrid.cell_to_world(cell)
	layer.add_child(sprite)
	return sprite
