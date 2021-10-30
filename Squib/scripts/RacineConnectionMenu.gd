extends Node

export var scene_de_jeu: PackedScene

export var chemin_noeud_ecran_de_chargement: NodePath
onready var noeud_ecran_de_chargement: ColorRect = get_node(chemin_noeud_ecran_de_chargement)
export var chemin_noeud_saisie_ip: NodePath
onready var noeud_saisie_ip: LineEdit = get_node(chemin_noeud_saisie_ip)


func _ready():
	Globals.peer.connect("connection_succeeded", self, "_connection_reussi")
	Globals.peer.connect("connection_failed", self, "_connection_rate")


func _on_BoutonRejoindre_pressed():
	var erreur = Globals.peer.create_client(noeud_saisie_ip.text, 16520)
	if erreur == OK:
		Globals.etat_de_jeu = Globals.ETATS_DE_JEU.CONNECTION
		noeud_ecran_de_chargement.show()
		Globals.peer_id = get_tree().get_network_unique_id()
	
	else:
		print("Erreur de création de client : ", erreur)

func _on_AnnulerConnection_pressed():
	Globals.etat_de_jeu = Globals.ETATS_DE_JEU.MENU
	noeud_ecran_de_chargement.hide()
	Globals.peer.close_connection()

func _connection_rate():
	Globals.etat_de_jeu = Globals.ETATS_DE_JEU.MENU
	noeud_ecran_de_chargement.hide()
	Globals.peer.close_connection()

func _connection_reussi():
	Globals.etat_de_jeu = Globals.ETATS_DE_JEU.CHARGEMENT
	rpc_id(1, "renvoyer_infos_du_jeu")



func _on_BoutonHeberege_pressed():
	var erreur = Globals.peer.create_server(16520, 32)
	if erreur == OK:
		Globals.etat_de_jeu = Globals.ETATS_DE_JEU.EN_JEU
		get_tree().change_scene_to(scene_de_jeu)
	
	else:
		print("Erreur de création de serveur : ", erreur)
