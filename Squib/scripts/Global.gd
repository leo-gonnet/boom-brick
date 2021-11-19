extends Node

var pairENet := NetworkedMultiplayerENet.new()
var pairENet_id: int

var debug_level = 5 #0-5

enum DEMANDES { LACARTE }

enum ETATS_DE_JEU { MENU, CONNEXION, CHARGEMENT, EN_ATTENTE, SPECTATEUR, EN_JEU, FIN_DE_JEU }
var ETATS_DE_JEU_NON_EN_JEU = [ETATS_DE_JEU.MENU, ETATS_DE_JEU.CONNEXION, ETATS_DE_JEU.CHARGEMENT]
var etat_de_jeu = ETATS_DE_JEU.MENU

#Liste des joueurs et toutes leurs infos
var liste_de_joueurs = {}  # { id: { pseudo: "Gorg" } }

var pseudo: String = "Robert"
var is_server := false

func _ready():
	#Connecte les evenements lié au pair ENet
	pairENet.connect("peer_connected", self, "_nouveau_connecte")
	pairENet.connect("peer_disconnected", self, "_nouveau_deconnecte")
	pairENet.connect("server_disconnected", self, "_serveur_deconnecte")


##################################  DEMANDES ENTRE PAIRS  ##################################

#Demande une info à un pair parmi les demandes possibles dans DEMANDES
func demande_a_un_pair(demande: int, id := 1):
	debug(4, ["Demande au pair ", id, ": ", demande])
	rpc_id(id, "repond_a_demande", demande)

#Renvoie la réponse à une demande d'un pair
remote func repond_a_demande(demande: int):
	#L'id du pair qui a fait la demande
	var pair_id = get_tree().get_rpc_sender_id()
	debug(4, ["Recu du pair ", pair_id, ": ", demande])
	
	if demande == DEMANDES.LACARTE and not etat_de_jeu in ETATS_DE_JEU_NON_EN_JEU:
		var carte = genere_carte_en_dict()
		rpc_id(pair_id, "actualiser_infos", demande, carte)
		debug(5, ["Envoie en réponse ", carte])
	
	elif demande == DEMANDES.LACARTE:
		printerr("Demande de carte alors que le pair courant n'est pas en jeu")

#Genere la carte 
func genere_carte_en_dict():
	var carte := {}
	
	for id in get_node("/root/RacineEnJeu/Monde/Murs").tile_set.get_tiles_ids():
		carte[id] = get_node("/root/RacineEnJeu/Monde/Murs").get_used_cells_by_id(id)
	
	return carte

signal carte_recu()
signal donnees_de_joueurs_recu()

#Actualiser une info après avoir la réponse d'un pair
remote func actualiser_infos(demande: int, info):
	if demande == DEMANDES.LACARTE:
		emit_signal("carte_recu", info)


##################################  EVENEMENTS DE CONNEXION / DECONNEXION  ##################################

func _nouveau_connecte(id: int):
	print("Nouveau connecté : ", id)
	rpc_id(id, "enregistrer_joueur", { pseudo = pseudo })

remote func enregistrer_joueur(infos):
	var id = get_tree().get_rpc_sender_id()
	liste_de_joueurs[id] = infos

func _nouveau_deconnecte(id: int):
	print("Joueur déconnecté : ", id)
	liste_de_joueurs.erase(id)

func _serveur_deconnecte():
	get_tree().change_scene("res://scene/ConnexionMenu.tscn")
	pairENet.close_connection()


##################################  FONCTIONS PRATIQUES  ##################################

#Affiche args si le niveau de debug est superieur à celui requis
func debug(_debug_level: int, args: Array):
	if _debug_level <= debug_level:
		var stri = ""
		for arg in args:
			stri += str(arg)
		
		print(stri)
