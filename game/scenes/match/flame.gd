class_name FlameCell
extends Sprite2D
## One animated flame cell. Plays the 7 frames of its explosion-sheet row over
## [constant LIFETIME], then frees itself. Purely visual: lethality is decided by
## the host in the match script.

## Seconds a flame stays on screen (and stays lethal).
const LIFETIME := Tuning.FLAME_LIFETIME
const COLUMNS := 7
const ROW_CENTER := 0
const ROW_ARM := 1
## Arm end whose rounded tip points right in the sheet.
const ROW_END := 2

var _elapsed := 0.0


## Picks the sheet row and rotation for a flame [param piece] (an
## [enum Explosion.Piece]) and its [param direction] (see [member Explosion.Flame.direction]).
func setup(piece: Explosion.Piece, direction: Vector2i) -> void:
	var row := ROW_CENTER
	match piece:
		Explosion.Piece.ARM:
			row = ROW_ARM
		Explosion.Piece.END:
			row = ROW_END
	frame_coords = Vector2i(0, row)
	rotation = 0.0 if direction == Vector2i.ZERO else Vector2(direction).angle()


func _process(delta: float) -> void:
	_elapsed += delta
	if _elapsed >= LIFETIME:
		queue_free()
		return
	var column := mini(int(_elapsed / LIFETIME * COLUMNS), COLUMNS - 1)
	frame_coords = Vector2i(column, frame_coords.y)
