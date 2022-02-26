extends Node


var version = "alpha_beta"


enum ETATS_DE_JEU { MENU, CONNEXION, CHARGEMENT, EN_ATTENTE, SPECTATEUR, EN_JEU, FIN_DE_JEU }
var etat_de_jeu = ETATS_DE_JEU.MENU

var ETATS_DE_JEU_NON_EN_JEU = [ETATS_DE_JEU.MENU, ETATS_DE_JEU.CONNEXION, ETATS_DE_JEU.CHARGEMENT]


#Liste des joueurs et toutes leurs infos
#ex: { 1: { pseudo: "Gorg", en_vie: true } }
var infos_joueurs = {}

#Variables du joueur
var pseudo: String = "Robert"

var is_server: bool = false
var server_id: int
#port pour l'instance Enet
var server_port: int
var max_player: int

signal joueur_enregistrer(id, infos)


func _ready():
	randomize()
	
	EchangesReseau.pairENet.connect("peer_connected", self, "_nouveau_connecte")
	EchangesReseau.pairENet.connect("peer_disconnected", self, "_nouveau_deconnecte")
	EchangesReseau.pairENet.connect("server_disconnected", self, "_serveur_deconnecte")

##################################  EVENEMENTS DE CONNEXION / DECONNEXION  ##################################

func _nouveau_connecte(id: int):
	print("Nouveau connecté : ", id)
	rpc_id(id, "enregistrer_joueur", { pseudo = pseudo })

remote func enregistrer_joueur(infos):
	var id = get_tree().get_rpc_sender_id()
	infos_joueurs[id] = infos
	
	emit_signal("joueur_enregistrer", id, infos)

func _nouveau_deconnecte(id: int):
	print("Joueur déconnecté : ", id)
	infos_joueurs.erase(id)

func _serveur_deconnecte():
	print("Serveur déconnecté")
	
	Global.etat_de_jeu = Global.ETATS_DE_JEU.MENU
	
	get_tree().change_scene("res://scene/ConnexionMenu.tscn")
