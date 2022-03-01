extends KinematicBody2D


var mouvement: Vector2

#Recupere la position du pair distant
remote func nouvelle_position(_position: Vector2):
	position = _position

#Recupere le mouvement du pair distant
remote func nouveau_mouvement(_mouvement: Vector2):
	mouvement = _mouvement

#Estimation d'interpolation de la nouvelle position du pair distant
func _process(delta):
	move_and_slide(mouvement * delta * 0.9)
