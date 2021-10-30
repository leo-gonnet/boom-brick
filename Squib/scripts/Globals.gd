extends Node

var peer := NetworkedMultiplayerENet.new()
var peer_id: int

enum ETATS_DE_JEU { MENU, CONNECTION, CHARGEMENT, EN_ATTENTE, SPECTATEUR, EN_JEU, FIN_DE_JEU }
var etat_de_jeu = ETATS_DE_JEU.MENU

var liste_de_joueurs = {}  # { id: [] }


func _ready():
	get_tree().network_peer = peer
	
	peer.connect("peer_connected", self, "_nouveau_connecte")
	peer.connect("peer_disconnected", self, "_nouveau_deconnecte")
	peer.connect("server_disconnected", self, "_serveur_deconnecte")

func _nouveau_connecte(id: int):
	pass

func _nouveau_deconnecte(id: int):
	pass

func _serveur_deconnecte():
	pass
