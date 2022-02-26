extends Node2D


export var joueur_poupee: PackedScene
onready var noeud_joueur: KinematicBody2D = get_node("Joueur")

func _ready():
	EchangesReseau.pairENet.connect("peer_connected", self, "ajoute_joueur")
	EchangesReseau.pairENet.connect("peer_disconnected", self, "supprime_joueur")

func creer_toutes_les_instances_joueurs():
	for id in Global.infos_joueurs.keys():
		if not id == EchangesReseau.pairENet_id:
			ajoute_joueur(id)


func supprime_joueur(id: int):
	get_node(str(id)).queue_free()


func ajoute_joueur(id: int):
	var nouveau_joueur_instance: KinematicBody2D = joueur_poupee.instance()
	add_child(nouveau_joueur_instance)
	
	nouveau_joueur_instance.set_network_master(id)
	nouveau_joueur_instance.name = str(id)
