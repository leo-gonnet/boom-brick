class_name FlameCell
extends Sprite2D
## One animated flame cell. Plays the 7 frames of its explosion-sheet row over
## [constant LIFETIME], then frees itself. Purely visual: lethality is decided by
## the host in the match script.

## Seconds a flame stays on screen (and stays lethal).
const LIFETIME := Tuning.FLAME_LIFETIME
const COLUMNS := 7

var _elapsed := 0.0


## Picks the sheet row and rotation from the flame's [param links] (see
## [method Explosion.sprite_of]).
func setup(links: int) -> void:
	vframes = maxi(1, floori(texture.get_height() / ArenaGrid.CELL_SIZE))
	var sprite := Explosion.sprite_of(links)
	# Until the sheet has a solo row, a lone flame uses the cross.
	var row := sprite.x if sprite.x < vframes else Explosion.Piece.CROSS
	frame_coords = Vector2i(0, row)
	rotation = sprite.y * PI / 2.0


func _process(delta: float) -> void:
	_elapsed += delta
	if _elapsed >= LIFETIME:
		queue_free()
		return
	var column := mini(int(_elapsed / LIFETIME * COLUMNS), COLUMNS - 1)
	frame_coords = Vector2i(column, frame_coords.y)
