class_name CannonView
extends Node2D

const TEXTURE := preload("res://assets/sprites/pirate_cannon.png")
const BLINK_HZ := 6.0
const LANE_COLOR := Color(1.0, 0.3, 0.15, 0.32)
const LANE_INSET := 6.0
const RECOIL_TIME := 0.35
const RECOIL := 12.0
const SMOKE_COLOR := Color(0.92, 0.92, 0.95, 0.8)
## A shot older than this (the clock jumped: phone resumed, stall) is skipped without sound or recoil.
const LATE_SHOT := 0.25
const PEEK_SHARE := 0.6

var _arena: Arena
var _bombs: Dictionary[Vector2i, Bomb] = {}
var _time := 0.0
var _shots := 0
var _warned := -1
var _sprites: Array[Sprite2D] = []
var _smoke: Array[CPUParticles2D] = []
var _fired_at: Array[float] = []
var _peek: Tween


func _ready() -> void:
	y_sort_enabled = true
	for index: int in Cannons.CELLS.size():
		var cell := Cannons.CELLS[index]
		var sprite := Sprite2D.new()
		sprite.texture = TEXTURE
		sprite.flip_h = Cannons.direction(index) == Vector2i.LEFT
		sprite.position = ArenaGrid.cell_to_world(cell)
		add_child(sprite)
		_sprites.append(sprite)
		var smoke := CPUParticles2D.new()
		smoke.position = ArenaGrid.cell_to_world(cell) + Vector2(Cannons.direction(index)) * ArenaGrid.CELL_SIZE * 0.45
		smoke.emitting = false
		smoke.amount = 10
		smoke.lifetime = 0.7
		smoke.direction = Vector2.UP
		smoke.spread = 35.0
		smoke.gravity = Vector2(0.0, -40.0)
		smoke.initial_velocity_min = 20.0
		smoke.initial_velocity_max = 45.0
		smoke.scale_amount_min = 6.0
		smoke.scale_amount_max = 11.0
		smoke.color = SMOKE_COLOR
		add_child(smoke)
		_smoke.append(smoke)
		_fired_at.append(-INF)
	reset(false)


func setup(arena: Arena, bombs: Dictionary[Vector2i, Bomb]) -> void:
	_arena = arena
	_bombs = bombs


func reset(on: bool) -> void:
	_stop_peek()
	visible = on
	_time = 0.0
	_shots = 0
	_warned = -1
	for index: int in _fired_at.size():
		_fired_at[index] = -INF
		_smoke[index].emitting = false
		_sprites[index].offset = Vector2.ZERO
	queue_redraw()


## During the countdown every cannon smokes once, so players see the deck is armed before the first shot.
func peek(duration: float) -> void:
	_stop_peek()
	for smoke: CPUParticles2D in _smoke:
		smoke.restart()
		smoke.emitting = true
	Audio.play("cannon_fuse", 0.05)
	_peek = create_tween()
	_peek.tween_interval(duration * PEEK_SHARE)
	_peek.tween_callback(_stop_smoke)


func advance(time: float) -> void:
	if not visible:
		return
	_stop_peek()
	_time = time
	var fired := Cannons.fired_by(time)
	while _shots < fired:
		if time - Cannons.fire_time(_shots) <= LATE_SHOT:
			_fire(_shots)
		_shots += 1
	var next := _shots % Cannons.CELLS.size()
	var warning := Cannons.fire_time(_shots) - time <= Tuning.CANNON_WARNING
	for index: int in _smoke.size():
		_smoke[index].emitting = warning and index == next
		var since := time - _fired_at[index]
		var kick := 1.0 - clampf(since / RECOIL_TIME, 0.0, 1.0)
		_sprites[index].offset = -Vector2(Cannons.direction(index)) * RECOIL * kick
	if warning and _warned != _shots:
		_warned = _shots
		Audio.play("cannon_fuse", 0.05, _pan(next))
	queue_redraw()


func stop() -> void:
	_stop_peek()
	_stop_smoke()
	_time = -INF
	queue_redraw()


func _fire(shot: int) -> void:
	var index := shot % Cannons.CELLS.size()
	_fired_at[index] = _time
	Audio.play("cannon", 0.05, _pan(index))


func _pan(index: int) -> float:
	return Audio.pan_for(float(Cannons.CELLS[index].x) / (ArenaGrid.WIDTH - 1))


func _draw() -> void:
	if _arena == null or Cannons.fire_time(_shots) - _time > Tuning.CANNON_WARNING:
		return
	if fmod(_time * BLINK_HZ, 1.0) >= 0.5:
		return
	var size := Vector2.ONE * (ArenaGrid.CELL_SIZE - 2.0 * LANE_INSET)
	# The shot stops at resting bombs (moving ones are out of the chain); mines stay hidden.
	var resting: Dictionary[Vector2i, bool] = {}
	for cell: Vector2i in _bombs:
		if not _bombs[cell].is_moving():
			resting[cell] = true
	for cell: Vector2i in Cannons.lane(_arena.grid, _shots, resting):
		draw_rect(Rect2(Vector2(cell) * ArenaGrid.CELL_SIZE + Vector2.ONE * LANE_INSET, size), LANE_COLOR)


func _stop_peek() -> void:
	if _peek != null:
		_peek.kill()
		_peek = null


func _stop_smoke() -> void:
	for smoke: CPUParticles2D in _smoke:
		smoke.emitting = false
