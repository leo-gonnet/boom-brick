extends Node2D


export var racine_en_jeu_chemin: NodePath
onready var racine_en_jeu: Node = get_node(racine_en_jeu_chemin)

export var joueur_poupee: PackedScene
export var noeud_joueur_chemin: NodePath
onready var noeud_joueur: KinematicBody2D = get_node(noeud_joueur_chemin)


func _ready():
	#Gere les flux de joeuurs
	Global.connect("joueur_enregistrer", self, "ajoute_joueur")
	EchangesReseau.pairENet.connect("peer_disconnected", self, "supprime_joueur")

func creer_toutes_les_instances_joueurs():
	for id in Global.infos_joueurs.keys():
		if not id == EchangesReseau.pairENet_id:
			ajoute_joueur(id, Global.infos_joueurs[id])


func supprime_joueur(id: int):
	get_node(str(id)).queue_free()
	
	test_si_reste_joueur()


func ajoute_joueur(id: int, infos: Dictionary):
	var nouveau_joueur_instance: KinematicBody2D = joueur_poupee.instance()
	add_child(nouveau_joueur_instance)
	
	nouveau_joueur_instance.set_network_master(id)
	nouveau_joueur_instance.name = str(id)
	nouveau_joueur_instance.get_node("CanvasLayer/Label").text = infos.pseudo
	
	if not Global.etat_de_jeu == Global.ETATS_DE_JEU.EN_ATTENTE:
		nouveau_joueur_instance.hide()


func cache_joueur(id):
	var noeud_joueur = get_node(str(id))
	noeud_joueur.hide()
	
	if noeud_joueur.has_node("CanvasLayer/Label"):
		noeud_joueur.get_node("CanvasLayer/Label").hide()

func affiche_toutes_les_instances_joueurs():
	for noeud in get_children():
		noeud.show()
		if noeud.has_node("CanvasLayer/Label"):
			noeud.get_node("CanvasLayer/Label").show()

func cache_toutes_les_instances_joueurs():
	for noeud in get_children():
		noeud.hide()
		if noeud.has_node("CanvasLayer/Label"):
			noeud.get_node("CanvasLayer/Label").hide()

#Test si la partie est fini
func test_si_reste_joueur():
	print("Est ce qu'il reste du monde ?")
	
	var nombre_joueurs_vivant = 0
	
	for noeud in get_children():
		if noeud.visible:
			nombre_joueurs_vivant += 1
	
	if nombre_joueurs_vivant <= 1:
		print("Plus personne en vie")
		racine_en_jeu.rpc("nouvelle_partie")
