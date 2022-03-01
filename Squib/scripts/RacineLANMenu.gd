extends Control

export var lan_no_party_label_node_path: NodePath
onready var lan_no_party_label_node: Label = get_node(lan_no_party_label_node_path)
export var lan_connection_list_node_path: NodePath
onready var lan_connection_list_node: VBoxContainer = get_node(lan_connection_list_node_path)

export var lan_connection_button_scene: PackedScene


export var chemin_noeud_ecran_de_chargement: NodePath
onready var noeud_ecran_de_chargement: ColorRect = get_node(chemin_noeud_ecran_de_chargement)


func _ready():
	#On ecoute pour voir si y'a des reponses de serveurs en LAN
	var udp_error = Udplan.start_listen_for_LAN()
	
	if udp_error == OK:
		#Affiche l'animation de detection de partie
		
		lan_no_party_label_node.get_node("AnimationPlayer").play("looking")
		print("Scanning okay")
	else:
		#Le port est deja utilise... (mais il arrive que ca marche quand meme
		
		printerr("Impossible de scanner le réseau local")
		lan_no_party_label_node.text = "Impossible de scanner le réseau local..."
	
	Udplan.connect("received_lan_server_broadcast", self, "_received_lan_server_broadcast")
	
	get_tree().connect("connected_to_server", self, "_on_connected")
	get_tree().connect("connection_failed", self, "failed_connecting")
	
	#On envoie des demandes de LAN en masse
	Udplan.start_broadcasting_for_lan()
	
	#Set timer to clear lan connection buttons
	var timer = Timer.new()
	timer.wait_time = 5
	timer.connect("timeout", self, "clean_lan_server_list")
	self.add_child(timer)
	timer.start()


#Servers that needs to be refreshed that are shown to screen
var servers_id_shown: Array = []
var servers_id_received: Array = []

#Receiving new server infos
func _received_lan_server_broadcast(full_server_details):
	#If not already here
	if not full_server_details[0] in servers_id_shown:
		#If no party before
		if lan_no_party_label_node.is_visible():
			#Remove no party label
			lan_no_party_label_node.hide()
		
		#Instance the new button
		var new_button = lan_connection_button_scene.instance()
		new_button.name = full_server_details[0]
		lan_connection_list_node.add_child(new_button)
		new_button.set_infos(full_server_details)
		
		#Connect it to join party on click
		new_button.connect("pressed", self, "join_party", [full_server_details[4], full_server_details[3]])
		
		#Set it not to be cleared on next clearing button session
		servers_id_shown.append(full_server_details[0])
		servers_id_received.append(full_server_details[0])
		print("- Added New Connection Button of ", full_server_details[1], " from ", full_server_details[4])
	
	#If already shown
	elif full_server_details[0] in servers_id_shown:
		var button = lan_connection_list_node.get_node(str(full_server_details[0]))
		
		#Just updates the infos
		button.set_infos(full_server_details)
		button.disconnect("pressed", self, "join_party")
		button.connect("pressed", self, "join_party", [full_server_details[4], full_server_details[3]])
		
		#And set it not to be cleared
		if not full_server_details[0] in servers_id_received:
			servers_id_received.append(full_server_details[0])

#Clear all not confirmed servers
func clean_lan_server_list():
	for id in servers_id_shown:
		if not id in servers_id_received:
			#Removing all server not confirmed
			lan_connection_list_node.get_node(str(id)).queue_free()
			servers_id_shown.erase(id)
	
	#Clear confirmed server list
	servers_id_received = []
	
	#If no server anymore
	if servers_id_shown == []:
		#Display no party label
		lan_no_party_label_node.show()


##################################  REJOINDRE PARTIE  ##################################

#Quand on se connecte à une IP
func join_party(ip, port):
	#Créé un client
	var reponse = EchangesReseau.connexion_a_un_serveur(ip, int(port))
	
	if reponse == OK:
		print("Instance multijoueur client créée, connexion à ", ip, ":", port)
		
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
func failed_connecting():
	print("Connexion ratée...\n")
	
	#Retour à la case départ
	EchangesReseau.ferme_le_pairENet()
	Global.etat_de_jeu = Global.ETATS_DE_JEU.MENU
	noeud_ecran_de_chargement.hide()

#Quand la connection à un serveur a réussi
func _on_connected():
	print("Connexion réussi !")
	
	Global.infos_joueurs = { EchangesReseau.pairENet_id: { pseudo = Global.pseudo } }
	
	#Plus besoin des merdouilles de LAN
	Udplan.stop_broadcasting_for_lan()
	Udplan.stop_listen_for_LAN()
	
	get_tree().change_scene("res://scene/SceneEnJeu.tscn")

