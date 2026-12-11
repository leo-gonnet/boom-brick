class_name ItemAim
extends Node2D

const PINEAPPLE_TEXTURE := preload("res://assets/sprites/pineapple_target.png")
const MINE_TEXTURE := preload("res://assets/sprites/mine_marker.png")
const DOTS := 9
const DOT_RADIUS := 3.5
const DOT_OUTLINE := 1.5
const DOT_COLOR := Color(1.0, 0.98, 0.9, 0.9)
const INK := Color(0.17, 0.11, 0.18, 0.75)
const PULSE_SPEED := 6.0
const PULSE := 0.06
const MINE_GHOST_ALPHA := 0.4
const DART_DOT_GAP := 0.3 * ArenaGrid.CELL_SIZE
const DART_DOT_RADIUS := 2.5
const DART_MARCH_SPEED := 1.5 * ArenaGrid.CELL_SIZE
const DART_DOT_START := 0.4 * ArenaGrid.CELL_SIZE
const SWING_INSET := 6.0
const SWING_LINE := 2.5
const SWING_OUTLINE := 1.5

var _kind := PowerUp.Kind.NONE
var _from := Vector2.ZERO
var _to := Vector2.ZERO
var _time := 0.0
var _marker := Sprite2D.new()


func _ready() -> void:
	add_child(_marker)


func aim(kind: PowerUp.Kind, from: Vector2, to: Vector2) -> void:
	if visible and kind == _kind and from == _from and to == _to:
		return
	_kind = kind
	_from = from
	_to = to
	_marker.visible = kind == PowerUp.Kind.PINEAPPLE or kind == PowerUp.Kind.MINE
	_marker.texture = MINE_TEXTURE if kind == PowerUp.Kind.MINE else PINEAPPLE_TEXTURE
	_marker.modulate.a = MINE_GHOST_ALPHA if kind == PowerUp.Kind.MINE else 1.0
	_marker.scale = Vector2.ONE
	_marker.position = _to
	show()
	queue_redraw()


func follow_local_player(state: MatchState) -> void:
	var me := state.local_player()
	var kind := state.my_stats().item
	if me == null or not me.alive or not state.is_live() or not PowerUp.is_item(kind):
		hide()
		return
	var grid := state.arena.grid
	var cell := ArenaGrid.world_to_cell(me.position)
	var facing := Player.direction_of(me.facing)
	match kind:
		PowerUp.Kind.PINEAPPLE:
			aim(kind, me.position, ArenaGrid.cell_to_world(Items.pineapple_landing(grid, cell, facing)))
		PowerUp.Kind.BLOWGUN:
			if not Items.can_shoot(grid, cell, facing, state.bombs):
				hide()
				return
			aim(kind, Items.dart_start(me.position, facing), Items.dart_end(grid, cell, facing, state.bombs))
		PowerUp.Kind.HAMMER:
			var target := Items.hammer_target(cell, facing)
			if grid.get_cell(target) == ArenaGrid.Cell.WALL:
				hide()
				return
			aim(kind, me.position, Items.hammer_reach(me.position, facing))
		PowerUp.Kind.MINE:
			if not Items.can_bury(grid, cell, state.bombs, state.mines, state.flames):
				hide()
				return
			aim(kind, me.position, ArenaGrid.cell_to_world(cell))


func _process(delta: float) -> void:
	_time += delta
	if _marker.visible:
		_marker.scale = Vector2.ONE * _pulse()
	if _kind == PowerUp.Kind.BLOWGUN or _kind == PowerUp.Kind.HAMMER:
		queue_redraw()


func _draw() -> void:
	match _kind:
		PowerUp.Kind.PINEAPPLE:
			_draw_arc()
		PowerUp.Kind.BLOWGUN:
			_draw_dart_line()
		PowerUp.Kind.HAMMER:
			_draw_swing()


func _draw_arc() -> void:
	for index: int in range(1, DOTS + 1):
		var progress := float(index) / (DOTS + 1)
		var point := Items.arc_ground(_from, _to, progress) - Vector2(0.0, Items.arc_height(progress))
		draw_circle(point, DOT_RADIUS + DOT_OUTLINE, INK)
		draw_circle(point, DOT_RADIUS, DOT_COLOR)


func _draw_dart_line() -> void:
	var length := _from.distance_to(_to)
	var forward := _from.direction_to(_to)
	var travelled := DART_DOT_START + fmod(_time * DART_MARCH_SPEED, DART_DOT_GAP)
	while travelled <= length:
		var point := _from + forward * travelled
		draw_circle(point, DART_DOT_RADIUS + DOT_OUTLINE, INK)
		draw_circle(point, DART_DOT_RADIUS, DOT_COLOR)
		travelled += DART_DOT_GAP


func _draw_swing() -> void:
	var size := Vector2.ONE * (ArenaGrid.CELL_SIZE - 2.0 * SWING_INSET) * _pulse()
	var square := Rect2(_to - size / 2.0, size)
	draw_rect(square, INK, false, SWING_LINE + 2.0 * SWING_OUTLINE)
	draw_rect(square, DOT_COLOR, false, SWING_LINE)


func _pulse() -> float:
	return 1.0 + PULSE * sin(_time * PULSE_SPEED)
