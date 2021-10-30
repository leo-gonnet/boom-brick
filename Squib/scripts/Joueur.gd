extends KinematicBody2D

var vitesse := 7000
var direction: Vector2

onready var murs: TileMap = get_parent().get_parent().get_node("Murs")
onready var bombes: Node2D = get_parent().get_parent().get_node("Bombes")

func _process(delta):
	# Continuer que si on est bien en jeu
	if not Global.etat_de_jeu == Global.ETATS_DE_JEU.EN_JEU:
		return
	
	if Input.is_action_just_pressed("agir"):
		var coo_cellule_sous_joueur = murs.world_to_map(position)
		var coo_cellule_action = coo_cellule_sous_joueur + direction
		
		
		
#		if murs.get_cell(coo_cellule_action.x, coo_cellule_action.y) == 0:
#			murs.set_cell(coo_cellule_action.x, coo_cellule_action.y, -1)
	
	direction = Vector2.ZERO
	if Input.is_action_pressed("droite"): direction = Vector2(1,0)
	if Input.is_action_pressed("gauche"): direction = Vector2(-1, 0)
	if Input.is_action_pressed("bas"): direction = Vector2(0, 1)
	if Input.is_action_pressed("haut"): direction = Vector2(0, -1)
	
	move_and_slide(direction * vitesse * delta)
