class_name ZooView
extends Node2D

const KEEPER_TEXTURE := preload("res://assets/sprites/zoo_keeper.png")
const SIGN_TEXTURE := preload("res://assets/sprites/zoo_sign.png")
const BANANA_TEXTURE := preload("res://assets/sprites/zoo_banana.png")
enum KeeperFrame { HAPPY, THROW, ANGRY, BLOW }
const SIGN_TOP := Arena.PIXEL_SIZE.y - ArenaGrid.CELL_SIZE + 2.0
const POP_TIME := 0.2
const BLINK_HZ := 6.0
const LANE_COLOR := Color(0.55, 0.35, 1.0, 0.32)
const LANE_INSET := 6.0
const SHADOW_COLOR := Color(0.1, 0.05, 0.0, 0.35)
const SHADOW_SIZE := Vector2(40.0, 16.0)
const THROW_POSE := 0.35
const BLOW_KICK := 4.0
const KICK_TIME := 0.2
const SLIDE_SPEED := 14.0 * ArenaGrid.CELL_SIZE
const PEEK_POST := Vector2i(0, ArenaGrid.HEIGHT >> 1)

var _arena: Arena
var _bombs: Dictionary[Vector2i, Bomb] = {}
var _time := 0.0
var _visit := -1
var _mood := Keeper.Mood.FEED
var _post := Keeper.NO_POST
var _shot_at := -1.0
var _last_time := 0.0
var _cells: Array[Vector2i] = []
var _landed := true
var _thrown := -1
var _keeper := Sprite2D.new()
var _flight := Node2D.new()
var _peek: Tween


func _ready() -> void:
	y_sort_enabled = true
	_flight.z_index = 1
	_flight.draw.connect(_draw_feeding)
	add_child(_flight)
	var sign_sprite := Sprite2D.new()
	sign_sprite.texture = SIGN_TEXTURE
	sign_sprite.position = Vector2(Arena.PIXEL_SIZE.x / 2.0, SIGN_TOP + SIGN_TEXTURE.get_height() / 2.0)
	add_child(sign_sprite)
	_keeper.texture = KEEPER_TEXTURE
	_keeper.hframes = KeeperFrame.size()
	add_child(_keeper)
	reset(false)


func setup(arena: Arena, bombs: Dictionary[Vector2i, Bomb]) -> void:
	_arena = arena
	_bombs = bombs


func reset(on: bool) -> void:
	_stop_peek()
	visible = on
	_time = 0.0
	_visit = -1
	_post = Keeper.NO_POST
	_shot_at = -1.0
	_last_time = 0.0
	_cells.clear()
	_landed = true
	_thrown = -1
	_keeper.hide()
	queue_redraw()
	_flight.queue_redraw()


## During the countdown the keeper pops up once, happy then cross, so players know he is around.
func peek(duration: float) -> void:
	_stop_peek()
	_keeper.position = ArenaGrid.cell_to_world(PEEK_POST)
	_keeper.flip_h = Keeper.direction(PEEK_POST) == Vector2i.LEFT
	_keeper.frame = KeeperFrame.HAPPY
	_set_pop(0.0)
	_keeper.show()
	Audio.play("keeper_whistle", 0.03, Audio.pan_for(0.0))
	var hold := maxf(duration - 2.0 * POP_TIME, 0.0) / 2.0
	_peek = create_tween()
	_peek.tween_method(_set_pop, 0.0, 1.0, POP_TIME)
	_peek.tween_interval(hold)
	_peek.tween_callback(_keeper.set.bind("frame", KeeperFrame.ANGRY))
	_peek.tween_interval(hold)
	_peek.tween_method(_set_pop, 1.0, 0.0, POP_TIME)
	_peek.tween_callback(_keeper.hide)


func show_visit(visit: int, mood: Keeper.Mood, post: Vector2i, cells: Array[Vector2i]) -> void:
	_visit = visit
	_mood = mood
	_post = post
	_shot_at = -1.0
	_cells = cells.duplicate()
	_landed = mood == Keeper.Mood.MAD
	_keeper.position = ArenaGrid.cell_to_world(post)
	_keeper.flip_h = Keeper.direction(post) == Vector2i.LEFT
	Audio.play("keeper_whistle" if mood == Keeper.Mood.FEED else "keeper_angry", 0.03, _pan())


func move_keeper(post: Vector2i) -> void:
	if post.x != _post.x:
		_keeper.position = ArenaGrid.cell_to_world(post)
	_post = post
	_keeper.flip_h = Keeper.direction(post) == Vector2i.LEFT
	queue_redraw()


func fired(at: float) -> void:
	_shot_at = at
	_keeper.position = ArenaGrid.cell_to_world(_post)


func bananas_landed() -> void:
	_landed = true
	queue_redraw()
	_flight.queue_redraw()


func advance(time: float) -> void:
	if not visible:
		return
	_stop_peek()
	var step := maxf(time - _last_time, 0.0)
	_last_time = time
	_time = time
	_keeper.position = _keeper.position.move_toward(ArenaGrid.cell_to_world(_post), SLIDE_SPEED * step)
	if _visit >= 0 and _mood == Keeper.Mood.FEED and _thrown != _visit and time >= Keeper.visit_time(_visit):
		_thrown = _visit
		Audio.play("pineapple_throw", 0.06, _pan())
	_place_keeper()
	queue_redraw()
	_flight.queue_redraw()


func stop() -> void:
	_stop_peek()
	_keeper.hide()
	_visit = -1
	queue_redraw()
	_flight.queue_redraw()


func _place_keeper() -> void:
	if _visit < 0:
		_keeper.hide()
		return
	var since := _time - Keeper.plan_time(_visit)
	var until := Keeper.leave_time(_visit, _mood, _shot_at) - _time
	_keeper.visible = since >= 0.0 and until > 0.0
	if not _keeper.visible:
		return
	_set_pop(clampf(minf(since, until) / POP_TIME, 0.0, 1.0))
	var acting := _time - Keeper.visit_time(_visit)
	if _mood == Keeper.Mood.FEED:
		_keeper.frame = KeeperFrame.THROW if acting >= 0.0 and acting < THROW_POSE else KeeperFrame.HAPPY
		return
	_keeper.frame = KeeperFrame.BLOW if acting >= 0.0 else KeeperFrame.ANGRY
	if _shot_at >= 0.0:
		var kick := 1.0 - clampf((_time - _shot_at) / KICK_TIME, 0.0, 1.0)
		_keeper.offset.x = -BLOW_KICK * kick


func _set_pop(pop: float) -> void:
	_keeper.scale = Vector2(1.0, pop)
	_keeper.offset = Vector2(0.0, ArenaGrid.CELL_SIZE * 0.5 * (1.0 - pop) / maxf(pop, 0.05))


func _stop_peek() -> void:
	if _peek != null:
		_peek.kill()
		_peek = null


func _pan() -> float:
	return Audio.pan_for(float(_post.x) / (ArenaGrid.WIDTH - 1))


func _draw() -> void:
	if _planned() and _mood == Keeper.Mood.MAD:
		_draw_lane()


func _planned() -> bool:
	return _arena != null and _visit >= 0 and _time >= Keeper.plan_time(_visit)


func _draw_lane() -> void:
	if _shot_at >= 0.0 or _time >= Keeper.forced_shot_time(_visit) or fmod(_time * BLINK_HZ, 1.0) >= 0.5:
		return
	var resting: Dictionary[Vector2i, bool] = {}
	for cell: Vector2i in _bombs:
		if not _bombs[cell].is_moving():
			resting[cell] = true
	var size := Vector2.ONE * (ArenaGrid.CELL_SIZE - 2.0 * LANE_INSET)
	for cell: Vector2i in Keeper.lane(_arena.grid, _post, resting):
		draw_rect(Rect2(Vector2(cell) * ArenaGrid.CELL_SIZE + Vector2.ONE * LANE_INSET, size), LANE_COLOR)


func _draw_feeding() -> void:
	if not _planned() or _mood == Keeper.Mood.MAD or _landed:
		return
	var throw_at := Keeper.visit_time(_visit)
	var progress := (_time - throw_at) / Tuning.KEEPER_THROW_FLIGHT
	var blink := progress >= 0.0 or fmod(_time * BLINK_HZ, 1.0) < 0.5
	var start := ArenaGrid.cell_to_world(_post)
	for cell: Vector2i in _cells:
		var target := ArenaGrid.cell_to_world(cell)
		if blink:
			var grow := clampf(0.6 + 0.4 * progress, 0.6, 1.0)
			_draw_shadow(target + Vector2(0.0, ArenaGrid.CELL_SIZE * 0.25), SHADOW_SIZE * grow)
		if progress < 0.0 or progress > 1.0:
			continue
		var ground := Items.arc_ground(start, target, progress)
		var lift := Items.arc_height(progress)
		var spin := progress * TAU * (1.0 if _post.x == 0 else -1.0)
		_flight.draw_set_transform(ground - Vector2(0.0, lift), spin, Vector2.ONE)
		_flight.draw_texture(BANANA_TEXTURE, -BANANA_TEXTURE.get_size() / 2.0)
		_flight.draw_set_transform(Vector2.ZERO)


func _draw_shadow(centre: Vector2, size: Vector2) -> void:
	_flight.draw_set_transform(centre, 0.0, Vector2(1.0, size.y / size.x))
	_flight.draw_circle(Vector2.ZERO, size.x / 2.0, SHADOW_COLOR)
	_flight.draw_set_transform(Vector2.ZERO)
