extends KinematicBody2D

var vitesse := 7000
var direction: Vector2
var action_en_cours: String

#Quelques noeuds utiles
onready var racine_en_jeu = get_node("/root/RacineEnJeu")
onready var monde = racine_en_jeu.get_node("Monde")
onready var murs: TileMap = monde.get_node("Murs")
onready var bombes: Node2D = monde.get_node("Bombes")

#Ressource de bombe, parée à être instanciée
export var ressource_bombe: PackedScene

func _process(delta):
	#Ne rien faire si on est pas en jeu (ne devrait pas arriver)
	if not Global.etat_de_jeu == Global.ETATS_DE_JEU.EN_JEU:
		return
	
	if Input.is_action_just_pressed("pose_bombe"):
		#Le joueur veut poser une bombe
		var coo_cellule_sous_joueur = murs.world_to_map(position)
		
		#Vérifie qu'il n'y ai pas déja une bombe
		if not bombes.has_node(str(coo_cellule_sous_joueur.x) + "," + str(coo_cellule_sous_joueur)):
			var bombe_instance: KinematicBody2D = ressource_bombe.instance()
			
			bombes.add_child(bombe_instance)
			bombe_instance.name = str(coo_cellule_sous_joueur.x) + "," + str(coo_cellule_sous_joueur.y)
			bombe_instance.position = coo_cellule_sous_joueur * murs.cell_size + murs.cell_size / 2
			bombe_instance.get_node("TimerAvantExplosion").connect("timeout", monde, "bombe_explose", [bombe_instance])
			bombe_instance.get_node("TimerAvantExplosion").start()
			
			print("Nouvelle bombe en ", coo_cellule_sous_joueur, " en position globale : ", bombe_instance.position)
	
	#Récupère les informations de déplacement
	mettre_a_jour_la_direction()
	
	move_and_slide(direction * vitesse * delta)

func mettre_a_jour_la_direction():
	if Input.is_action_pressed("droite"):
		direction = Vector2(1,0)
	if Input.is_action_pressed("gauche"):
		direction = Vector2(-1, 0)
	if Input.is_action_pressed("bas"):
		direction = Vector2(0, 1)
	if Input.is_action_pressed("haut"):
		direction = Vector2(0, -1)
	if Input.is_action_just_released("bas"):
		pass
		
	
	if action_en_cours == "droite":
		direction = Vector2(1,0)
	if action_en_cours == "gauche":
		direction = Vector2(-1, 0)
	if action_en_cours == "bas":
		direction = Vector2(0, 1)
	if action_en_cours == "haut":
		direction = Vector2(0, -1)
