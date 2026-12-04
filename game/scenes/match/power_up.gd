class_name PowerUpItem
extends Node2D
## A power-up lying on the arena, with a gentle bob. Pickup and destruction are
## decided by the host; this node only shows them.

const TEXTURES: Dictionary[PowerUp.Kind, Texture2D] = {
	PowerUp.Kind.BOMB: preload("res://assets/sprites/powerup_bomb.png"),
	PowerUp.Kind.FLAME: preload("res://assets/sprites/powerup_flame.png"),
	PowerUp.Kind.SPEED: preload("res://assets/sprites/powerup_speed.png"),
}
const SIZE := 0.82

var kind := PowerUp.Kind.BOMB

var _elapsed := 0.0
var _leaving := false

@onready var _icon: Sprite2D = $Icon


func setup(item_cell: Vector2i, item_kind: PowerUp.Kind) -> void:
	kind = item_kind
	position = ArenaGrid.cell_to_world(item_cell)
	_icon.texture = TEXTURES[kind]


func _process(delta: float) -> void:
	if _leaving:
		return
	_elapsed += delta
	var appear := minf(_elapsed / 0.2, 1.0)
	_icon.position.y = sin(_elapsed * 3.0) * 3.0
	_icon.scale = Vector2.ONE * SIZE * appear * (1.0 + 0.03 * sin(_elapsed * 6.0))


## Picked up: grows and fades, then frees itself.
func take() -> void:
	_leaving = true
	var tween := create_tween().set_parallel()
	tween.tween_property(_icon, "scale", Vector2.ONE * 1.4, 0.25)
	tween.tween_property(_icon, "modulate:a", 0.0, 0.25)
	tween.chain().tween_callback(queue_free)
