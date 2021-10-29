extends KinematicBody2D

var vitesse := 5000
var direction_voulue: Vector2

func _process(delta):
	# Continuer que si on est bien en jeu
	if not Globals.etat_de_jeu == Globals.ETATS_DE_JEU.EN_JEU:
		return
	
	direction_voulue.x = int(Input.is_action_pressed("droite")) - int(Input.is_action_pressed("gauche"))
	direction_voulue.y = int(Input.is_action_pressed("bas")) - int(Input.is_action_pressed("haut"))
	
	move_and_slide(direction_voulue * vitesse * delta)
