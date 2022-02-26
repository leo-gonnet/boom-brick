extends KinematicBody2D


var mouvement: Vector2

remote func nouvelle_position(_position: Vector2):
	position = _position

remote func nouveau_mouvement(_mouvement: Vector2):
	mouvement = _mouvement

func _process(delta):
	move_and_slide(mouvement * delta * 0.9)
