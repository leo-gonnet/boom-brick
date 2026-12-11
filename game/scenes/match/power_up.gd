class_name PowerUpItem
extends Node2D

const TEXTURE_PATHS: Dictionary[PowerUp.Kind, String] = {
	PowerUp.Kind.BOMB: "res://assets/sprites/powerup_bomb.png",
	PowerUp.Kind.FLAME: "res://assets/sprites/powerup_flame.png",
	PowerUp.Kind.SPEED: "res://assets/sprites/powerup_speed.png",
	PowerUp.Kind.GLOVE: "res://assets/sprites/powerup_glove.png",
	PowerUp.Kind.SKATE: "res://assets/sprites/powerup_skate.png",
	PowerUp.Kind.BLOWGUN: "res://assets/sprites/powerup_blowgun.png",
	PowerUp.Kind.MINE: "res://assets/sprites/powerup_mine.png",
	PowerUp.Kind.HAMMER: "res://assets/sprites/powerup_hammer.png",
	PowerUp.Kind.PINEAPPLE: "res://assets/sprites/powerup_pineapple.png",
}
const FALLBACK_PATH := "res://assets/sprites/powerup_speed.png"
const SIZE := 0.82
const POP_SPEED := 4.0 * ArenaGrid.CELL_SIZE

static var _textures: Dictionary[PowerUp.Kind, Texture2D] = {}

var kind := PowerUp.Kind.BOMB
var cell := Vector2i.ZERO
var slide := Vector2i.ZERO

var _elapsed := 0.0
var _leaving := false
var _speed := Conveyor.SPEED_PIXELS
## Only the icon travels from where it popped out: pickups go by the item's own position.
var _pop_offset := Vector2.ZERO

@onready var _icon: Sprite2D = $Icon


func _ready() -> void:
	physics_interpolation_mode = PHYSICS_INTERPOLATION_MODE_OFF


func setup(item_cell: Vector2i, item_kind: PowerUp.Kind) -> void:
	kind = item_kind
	cell = item_cell
	position = ArenaGrid.cell_to_world(item_cell)
	_icon.texture = icon(kind)


static func icon(power_up_kind: PowerUp.Kind) -> Texture2D:
	if not _textures.has(power_up_kind):
		var path: String = TEXTURE_PATHS.get(power_up_kind, FALLBACK_PATH)
		if not ResourceLoader.exists(path):
			push_warning("[PowerUp] missing icon %s, using a fallback" % path)
			path = FALLBACK_PATH
		_textures[power_up_kind] = load(path) as Texture2D
	return _textures[power_up_kind]


func drift_to(next: Vector2i, speed: float) -> void:
	position = ArenaGrid.cell_to_world(cell)
	cell = next
	_speed = speed


func drawn_cell() -> Vector2i:
	return ArenaGrid.world_to_cell(position)


func is_drifting() -> bool:
	return position != ArenaGrid.cell_to_world(cell)


func _process(delta: float) -> void:
	position = position.move_toward(ArenaGrid.cell_to_world(cell), _speed * delta)
	if _leaving:
		return
	_elapsed += delta
	var appear := minf(_elapsed / 0.2, 1.0)
	_pop_offset = _pop_offset.move_toward(Vector2.ZERO, POP_SPEED * delta)
	_icon.position = _pop_offset + Vector2(0.0, sin(_elapsed * 3.0) * 3.0)
	_icon.scale = Vector2.ONE * SIZE * appear * (1.0 + 0.03 * sin(_elapsed * 6.0))


func pop_from(from: Vector2) -> void:
	_pop_offset = from - position
	_elapsed = 0.0


func take() -> void:
	_leaving = true
	var tween := create_tween().set_parallel()
	tween.tween_property(_icon, "scale", Vector2.ONE * 1.4, 0.25)
	tween.tween_property(_icon, "modulate:a", 0.0, 0.25)
	tween.chain().tween_callback(queue_free)
