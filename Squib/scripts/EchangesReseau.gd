extends Node

#Infos sur le pair
var pairENet: NetworkedMultiplayerENet
var pairENet_id: int

func _ready():
	pairENet = NetworkedMultiplayerENet.new()

############################## JOIN SERVER ##############################

#Se connecte à un serveur Enet
func connexion_a_un_serveur(ip: String, port: int):
	print("Connexion au serveur au port: ", port, ", IP: ", ip)
	
	#Ferme une possible connexion existante
	pairENet.close_connection()
	
	var reponse = pairENet.create_client(ip, port)
	
	print("Création du client a retourné ", reponse)
	get_tree().set_network_peer(pairENet)
	pairENet_id = get_tree().get_network_unique_id()
	
	return reponse

############################## CREATE SERVER ##############################

#Cree un serveur ENet
func creation_de_serveur(port: int, max_player: int):
	print("Creation de serveur au Port: ", port, ", Player max: ", max_player)
	
	#Close connection if already trying to connect to a server or anything
	pairENet.close_connection()
	
	var reponse = pairENet.create_server(port, max_player)
	print("Creation du serveur a retourné ", reponse)
	get_tree().set_network_peer(pairENet)
	pairENet_id = get_tree().get_network_unique_id()
	
	return reponse


func refuse_nouvelles_connections():
	pairENet.refuse_new_connections = true

func accepte_nouvelles_connections():
	pairENet.refuse_new_connections = false

#Ferme le pair
func ferme_le_pairENet():
	print("Fermeture de la connexion ENet")
	
	pairENet.close_connection()
	get_tree().set_network_peer(null)
