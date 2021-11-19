extends Node

#Infos sur le pair
var pairEnet: NetworkedMultiplayerENet
var pairEnet_id: int

func _ready():
	pairEnet = NetworkedMultiplayerENet.new()

############################## JOIN SERVER ##############################

#Connect to Server
func connect_to_server(ip: String, port: int):
	print("Joining at port: ", port, ", IP: ", ip)
	
	#Close connection if already trying to connect to a server or anything
	pairEnet.close_connection()
	
	var error = pairEnet.create_client(ip, port)
	print("Joining returned error ", error)
	get_tree().set_network_pairEnet(pairEnet)
	pairEnet_id = get_tree().get_network_unique_id()

############################## CREATE SERVER ##############################

#Creating server
func create_server(port: int, max_player: int):
	print("Creating at Port: ", port, ", Player max: ", max_player)
	
	#Close connection if already trying to connect to a server or anything
	pairEnet.close_connection()
	
	var error = pairEnet.create_server(port, max_player)
	print("Creating returned error ", error)
	get_tree().set_network_pairEnet(pairEnet)
	pairEnet_id = get_tree().get_network_unique_id()
	
	return error

#Closing pairEnet
func close_network_pairEnet():
	get_tree().set_network_pairEnet(null)
