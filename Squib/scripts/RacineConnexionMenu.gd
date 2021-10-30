extends Node

export(String, FILE) var chemin_fichier_scene_de_jeu
var scene_de_jeu_en_chargement: Node

export var chemin_noeud_ecran_de_chargement: NodePath
onready var noeud_ecran_de_chargement: ColorRect = get_node(chemin_noeud_ecran_de_chargement)
export var chemin_noeud_saisie_ip: NodePath
onready var noeud_saisie_ip: LineEdit = get_node(chemin_noeud_saisie_ip)


func _ready():
	#Connecte les évènements liés au pair ENet
	Global.pairENet.connect("connection_succeeded", self, "_connection_reussi")
	Global.pairENet.connect("connection_failed", self, "_connection_rate")

##################################  REJOINDRE PARTIE  ##################################

#Quand on se connecte à une IP
func _on_BoutonRejoindre_pressed():
	#Créé un client
	var erreur = Global.pairENet.create_client(noeud_saisie_ip.text, 16520)
	if erreur == OK:
		print("Client crée, connexion à ", noeud_saisie_ip.text, ":", 16520)
		get_tree().network_peer = Global.pairENet
		
		#Si pas d'erreur, on attend la connection
		noeud_ecran_de_chargement.show()
		Global.etat_de_jeu = Global.ETATS_DE_JEU.CONNECTION
		Global.pairENet_id = get_tree().get_network_unique_id()
	
	else:
		printerr("Erreur de création de client : ", erreur)

#Quand on annule la connection
func _on_AnnulerConnection_pressed():
	print("Connexion abortée\n")
	#Retour à la case départ
	Global.etat_de_jeu = Global.ETATS_DE_JEU.MENU
	Global.pairENet.close_connection()
	noeud_ecran_de_chargement.hide()

#Quand la connection à un serveur a raté
func _connection_rate():
	print("Connexion ratée...\n")
	#Retour à la case départ
	Global.etat_de_jeu = Global.ETATS_DE_JEU.MENU
	Global.pairENet.close_connection()
	noeud_ecran_de_chargement.hide()

#On lance le jeu quand tout est chargé
var reste_a_charger := { carte=1, joueurs=1 }

#Quand la connection à un serveur a réussi
func _connection_reussi():
	print("Connexion réussi !")
	#On charge les donnees
	Global.etat_de_jeu = Global.ETATS_DE_JEU.CHARGEMENT
	
	Global.liste_de_joueurs[Global.pairENet_id] = {}
	
	scene_de_jeu_en_chargement = load(chemin_fichier_scene_de_jeu).instance()
	Global.debug(2, ["Scène de jeu instanciée..."])
	
	Global.debug(2, ["Demande de la carte au serveur..."])
	Global.connect("carte_recu", self, "charger_carte")
	Global.demande_a_un_pair(Global.DEMANDES.LACARTE)

func charger_carte(carte: Dictionary):
	if not scene_de_jeu_en_chargement == null:
		Global.debug(1, ["Chargement de la carte sur la Tilemap de la SceneEnJeu..."])
		
		scene_de_jeu_en_chargement.get_node("Monde").charge_carte(carte)
		
		Global.debug(1, ["TileMap mise à jour"])
		
		#TODO: Attendre que tous les joueurs soient instanciée non ?
		
		
		Global.debug(1, ["Changement de scène"])
		queue_free() #On supprime la racine
		get_tree().get_root().add_child(scene_de_jeu_en_chargement)
	
	else:
		printerr("Impossible de charger la carte recu car la SceneEnJeu n'est pas instanciée : ", carte)

##################################  HEBERGE PARTIE  ##################################

func _on_BoutonHeberege_pressed():
	var erreur = Global.pairENet.create_server(16520, 4)
	if erreur == OK:
		print("Serveur crée sur le port ", 16520, " avec ", 4, " joueurs maximum")
		get_tree().network_peer = Global.pairENet
		
		Global.etat_de_jeu = Global.ETATS_DE_JEU.EN_ATTENTE
		scene_de_jeu_en_chargement = load(chemin_fichier_scene_de_jeu).instance()
		Global.debug(2, ["SceneEnJeu instanciée"])
		
		Global.debug(1, ["Changement de scène"])
		#Quand tout est pret
		queue_free() #On supprime la racine
		get_tree().get_root().add_child(scene_de_jeu_en_chargement)
	
	else:
		printerr("Erreur de création de serveur : ", erreur)

