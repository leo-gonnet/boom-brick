class_name ZooView
extends Node2D
## Zoo map: the "DO NOT FEED" sign and the keeper: his warning, his thrown bananas and his mood.
## Driven by the round clock on every phone; the host lands the bananas and fires the darts.

const KEEPER_TEXTURE := preload("res://assets/sprites/zoo_keeper.png")
const SIGN_TEXTURE := preload("res://assets/sprites/zoo_sign.png")
const BANANA_TEXTURE := preload("res://assets/sprites/zoo_banana.png")
enum KeeperFrame { HAPPY, THROW, ANGRY, BLOW }
## The sign hangs on the bottom rim (the half row shown), clear of the round timer at the top.
const SIGN_TOP := Arena.PIXEL_SIZE.y - ArenaGrid.CELL_SIZE + 2.0
const POP_TIME := 0.2
const BLINK_HZ := 6.0
const LANE_COLOR := Color(0.55, 0.35, 1.0, 0.32)
const LANE_INSET := 6.0
const SHADOW_COLOR := Color(0.1, 0.05, 0.0, 0.35)
const SHADOW_SIZE := Vector2(40.0, 16.0)
const THROW_POSE := 0.35
const BLOW_KICK := 4.0

var _arena: Arena
var _bombs: Dictionary[Vector2i, Bomb] = {}
var _time := 0.0
var _visit := -1
var _mood := Keeper.Mood.FEED
var _post := Keeper.NO_POST
var _cells: Array[Vector2i] = []
var _landed := true
var _thrown := -1
var _keeper := Sprite2D.new()


func _ready() -> void:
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
	visible = on
	_time = 0.0
	_visit = -1
	_post = Keeper.NO_POST
	_cells.clear()
	_landed = true
	_thrown = -1
	_keeper.hide()
	queue_redraw()


## A new visit announced by the host: the warning starts.
func show_visit(visit: int, mood: Keeper.Mood, post: Vector2i, cells: Array[Vector2i]) -> void:
	_visit = visit
	_mood = mood
	_post = post
	_cells = cells.duplicate()
	_landed = mood == Keeper.Mood.MAD
	_keeper.position = ArenaGrid.cell_to_world(post)
	_keeper.flip_h = Keeper.direction(post) == Vector2i.LEFT
	Audio.play("keeper_whistle" if mood == Keeper.Mood.FEED else "keeper_angry", 0.03, _pan())


## The host's bananas landed: stop drawing them in the air.
func bananas_landed() -> void:
	_landed = true
	queue_redraw()


func advance(time: float) -> void:
	if not visible:
		return
	_time = time
	if _visit >= 0 and _mood == Keeper.Mood.FEED and _thrown != _visit and time >= Keeper.visit_time(_visit):
		_thrown = _visit
		Audio.play("pineapple_throw", 0.06, _pan())
	_place_keeper()
	queue_redraw()


## Round over: the keeper leaves at once.
func stop() -> void:
	_keeper.hide()
	_visit = -1
	queue_redraw()


func _place_keeper() -> void:
	if _visit < 0:
		_keeper.hide()
		return
	var since := _time - Keeper.plan_time(_visit)
	var until := Keeper.visit_time(_visit) + Keeper.stay_time(_mood) - _time
	_keeper.visible = since >= 0.0 and until > 0.0
	if not _keeper.visible:
		return
	# He rises from behind the wall, and sinks back when he leaves.
	var pop := clampf(minf(since, until) / POP_TIME, 0.0, 1.0)
	_keeper.scale = Vector2(1.0, pop)
	_keeper.offset = Vector2(0.0, ArenaGrid.CELL_SIZE * 0.5 * (1.0 - pop) / maxf(pop, 0.05))
	var acting := _time - Keeper.visit_time(_visit)
	if _mood == Keeper.Mood.FEED:
		_keeper.frame = KeeperFrame.THROW if acting >= 0.0 and acting < THROW_POSE else KeeperFrame.HAPPY
		return
	_keeper.frame = KeeperFrame.BLOW if acting >= 0.0 else KeeperFrame.ANGRY
	if acting >= 0.0:
		var since_shot := fmod(acting, Tuning.KEEPER_DART_GAP)
		var kick := 1.0 - clampf(since_shot / (Tuning.KEEPER_DART_GAP * 0.5), 0.0, 1.0)
		_keeper.offset.x = -BLOW_KICK * kick


func _pan() -> float:
	return Audio.pan_for(float(_post.x) / (ArenaGrid.WIDTH - 1))


func _draw() -> void:
	if _arena == null or _visit < 0 or _time < Keeper.plan_time(_visit):
		return
	if _mood == Keeper.Mood.MAD:
		_draw_lane()
	else:
		_draw_feeding()


# The dart lane blinks from the warning until the last dart leaves.
func _draw_lane() -> void:
	var last := Keeper.shot_time(_visit, Tuning.KEEPER_DARTS - 1)
	if _time > last or fmod(_time * BLINK_HZ, 1.0) >= 0.5:
		return
	var resting: Dictionary[Vector2i, bool] = {}
	for cell: Vector2i in _bombs:
		if not _bombs[cell].is_moving():
			resting[cell] = true
	var size := Vector2.ONE * (ArenaGrid.CELL_SIZE - 2.0 * LANE_INSET)
	for cell: Vector2i in Keeper.lane(_arena.grid, _post, resting):
		draw_rect(Rect2(Vector2(cell) * ArenaGrid.CELL_SIZE + Vector2.ONE * LANE_INSET, size), LANE_COLOR)


# Blinking shadows where the bananas will land, then the bananas flying in an arc.
func _draw_feeding() -> void:
	if _landed:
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
		draw_set_transform(ground - Vector2(0.0, lift), spin, Vector2.ONE)
		draw_texture(BANANA_TEXTURE, -BANANA_TEXTURE.get_size() / 2.0)
		draw_set_transform(Vector2.ZERO)


func _draw_shadow(centre: Vector2, size: Vector2) -> void:
	draw_set_transform(centre, 0.0, Vector2(1.0, size.y / size.x))
	draw_circle(Vector2.ZERO, size.x / 2.0, SHADOW_COLOR)
	draw_set_transform(Vector2.ZERO)
