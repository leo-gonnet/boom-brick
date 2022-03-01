extends Node



export var chemin_noeud_ecran_de_chargement: NodePath
onready var noeud_ecran_de_chargement: ColorRect = get_node(chemin_noeud_ecran_de_chargement)
export var chemin_noeud_saisie_ip: NodePath
onready var noeud_saisie_ip: LineEdit = get_node(chemin_noeud_saisie_ip)


func _ready():
	#Connecte les évènements liés au pair ENet
	EchangesReseau.pairENet.connect("connection_succeeded", self, "_connexion_reussi")
	EchangesReseau.pairENet.connect("connection_failed", self, "_connexion_rate")

##################################  REJOINDRE PARTIE  ##################################

#Quand on se connecte à une IP
func _on_BoutonRejoindre_pressed():
	
	####DEBUG
	get_tree().change_scene("res://scene/LANMenu.tscn")
	return
	
	
	
	#Créé un client
	var reponse = EchangesReseau.connexion_a_un_serveur(noeud_saisie_ip.text, 16520)
	
	if reponse == OK:
		print("Instance multijoueur client créée, connexion à ", noeud_saisie_ip.text, ":", 16520)
		
		#Si pas d'erreur, on attend la connection
		Global.etat_de_jeu = Global.ETATS_DE_JEU.CONNEXION
		noeud_ecran_de_chargement.show()
	
	else:
		printerr("Erreur de création de client : ", reponse)

#Quand on annule la connexion
func _on_AnnulerConnexion_pressed():
	print("Connexion abortée\n")
	
	#Retour à la case départ
	EchangesReseau.ferme_le_pairENet()
	Global.etat_de_jeu = Global.ETATS_DE_JEU.MENU
	noeud_ecran_de_chargement.hide()

#Quand la connection à un serveur a raté
func _connexion_rate():
	print("Connexion ratée...\n")
	
	#Retour à la case départ
	EchangesReseau.ferme_le_pairENet()
	Global.etat_de_jeu = Global.ETATS_DE_JEU.MENU
	noeud_ecran_de_chargement.hide()

#Quand la connection à un serveur a réussi
func _connexion_reussi():
	print("Connexion réussi !")
	
	Global.infos_joueurs = { EchangesReseau.pairENet_id: { pseudo = Global.pseudo } }
	
	get_tree().change_scene("res://scene/SceneEnJeu.tscn")

##################################  HEBERGE PARTIE  ##################################

func _on_BoutonHeberege_pressed():
	var reponse = EchangesReseau.creation_de_serveur(16520, 2)
	
	if reponse == OK:
		print("Serveur crée sur le port ", 16520, " avec ", 2, " joueurs maximum")
		
		#Enregistrement des donnees utiles
		Global.is_server = true
		
		#id attriubee aleatoirement pour identifie les parties en LAN
		Global.server_id = randi()
		Global.server_port = 16520
		Global.max_player = 2
		
		#Initialise la liste des joueurs
		Global.infos_joueurs = { 1: { pseudo = Global.pseudo } }
		
		#necessaire pour envoyer les donnees de la partie en LAN
		Udplan.start_listen_for_LAN()
		
		Global.etat_de_jeu = Global.ETATS_DE_JEU.EN_ATTENTE
		get_tree().change_scene("res://scene/SceneEnJeu.tscn")
	
	else:
		printerr("Erreur de création de serveur : ", reponse)



func _on_BoutonRetour_pressed():
	get_tree().change_scene("res://scene/MenuPrincipal.tscn")
