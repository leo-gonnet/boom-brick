extends Node


var version = "alpha_beta"


#Les états de jeux possible
enum ETATS_DE_JEU { MENU, CONNEXION, CHARGEMENT, EN_ATTENTE, SPECTATEUR, EN_JEU, FIN_DE_JEU }
var etat_de_jeu = ETATS_DE_JEU.MENU

var ETATS_DE_JEU_NON_EN_JEU = [ETATS_DE_JEU.MENU, ETATS_DE_JEU.CONNEXION, ETATS_DE_JEU.CHARGEMENT]


#Liste des joueurs et toutes leurs infos
#ex: { 1: { pseudo: "Gorg" } }
var infos_joueurs = {}

#Variables du joueur
var pseudo: String = "Robert"

#Paramètres utilisés chez le serveur
var is_server: bool = false
var server_id: int
var server_port: int
var max_player: int

#Signal envoyé lorque les donnees d'un pair se connectant est recu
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
	
	print("Nouveau enregistré : ", id, ", ", infos)
	
	emit_signal("joueur_enregistrer", id, infos)

func _nouveau_deconnecte(id: int):
	print("Joueur déconnecté : ", id)
	infos_joueurs.erase(id)

func _serveur_deconnecte():
	print("Serveur déconnecté")
	
	Global.etat_de_jeu = Global.ETATS_DE_JEU.MENU
	
	get_tree().change_scene("res://scene/ConnexionMenu.tscn")


signal _data_loaded(has_data)
signal _data_saved(is_error)

const SAVE_PATH = "user://datas.cfg"

var config_file = ConfigFile.new()
var data = {
	pseudo = ""
}

func load_datas():
	var result = config_file.load(SAVE_PATH)
	
	if not result == OK:
		print("Failed loading datas file. Error code is %s" % result)
		emit_signal("_data_loaded", false)
		return
	
	for key in data.keys():
		data[key] = config_file.get_value("datas", key, data[key])
	
	print("loaded data : ", JSON.print(data, "\t"))
	emit_signal("_data_loaded", true)

func save_datas():
	for key in data.keys():
		config_file.set_value("datas", key, data[key])
	
	var result = config_file.save(SAVE_PATH)
	
	if not result == OK:
		printerr("Sauvegarde impossible")
		emit_signal("_data_saved", true)
	
	else:
		print("saved")
		emit_signal("_data_saved", false)
