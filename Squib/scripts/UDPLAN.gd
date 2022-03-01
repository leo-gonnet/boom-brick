extends Node

#La période d'emission de demande de LAN
const UDP_BROADCAST_FREQUENCY = 2

var udp_network: PacketPeerUDP
var broadcasting_udp_port: int = 1507
var _broadcast_timer: float = 0
var broadcasting: bool = false
var timer: Timer

############################## Broadcast infos ##############################

var is_on_menu: bool

#[IP, port]
var SERVERS_TO_SCAN = [
	
]

############################## Signals ##############################

#Emis lors d'une reponse d'un serveur
signal received_lan_server_broadcast(full_server_details)

#full_server_details = [
#	server_id,
#	server_name,
#	server_version,
#	server_port,
#	server_ip,
#	is_in_lobby,
#	max_player,
#	player_count
#]

############################## Ready ##############################

func _ready():
	udp_network = PacketPeerUDP.new()
	
	#Initialize a Timer for broadcast
	timer = Timer.new()
	timer.wait_time = UDP_BROADCAST_FREQUENCY
	self.add_child(timer)
	timer.connect("timeout", self, "broadcast_for_lan")

############################## LISTEN ##############################

func start_listen_for_LAN():
	if not udp_network.is_listening():
		var error = udp_network.listen(broadcasting_udp_port)
		if error != OK:
			printerr("Error listening on port: ", broadcasting_udp_port, ", with error: ", error)
		else:
			print("Listening on port: ", broadcasting_udp_port)
		return error
	
	else:
		print("Already listening")
		return OK

func stop_listen_for_LAN():
	udp_network.close()
	print("Stopping listening on port : ", broadcasting_udp_port)

############################## BROADCAST ##############################

func start_broadcasting_for_lan():
	udp_network.set_broadcast_enabled(true)
	timer.start()
	
	#Started broadcast for lan because on menu
	is_on_menu = true
	
	print("Starting broadcast for lan")

func stop_broadcasting_for_lan():
	udp_network.set_broadcast_enabled(false)
	timer.stop()
	
	is_on_menu = false
	
	print("Stopping broadcast for lan")

func broadcast_for_lan():
	send_udp_string("255.255.255.255", broadcasting_udp_port, "looking for lan")
	print(".............................................Broadcasted : looking for lan at 255.255.255.255:", broadcasting_udp_port)
	
	for server_port in SERVERS_TO_SCAN:
		send_udp_string(server_port[0], server_port[1], "looking for lan")
		print(".............................................Broadcasted : looking for lan at ...:", broadcasting_udp_port)

############################## IF GOT PACKET ##############################

func _process(_delta):
	#If received something
	if udp_network.is_listening() and udp_network.get_available_packet_count() > 0:
		#Get all packet infos
		var packet = udp_network.get_packet()
		var ip = udp_network.get_packet_ip()
		var port_remote = udp_network.get_packet_port()
		
		var packet_string = packet.get_string_from_ascii()
		print(".............................................Received packet : ", packet_string, " from ", ip)
		
		#If in game and receiving ask lan
		if packet_string == "looking for lan" and not is_on_menu and Global.is_server:
			#Get all infos
			var server_id = str(Global.server_id)
			var server_name = "Partie de " + Global.pseudo
			var server_version = Global.version
			var server_port = str(Global.server_port)
			var server_in_lobby = str(Global.etat_de_jeu == Global.ETATS_DE_JEU.EN_ATTENTE)
			var max_player = str(Global.max_player)
			var player_count = str(len(Global.infos_joueurs))
			
			#Send it all to client
			var string = server_id + "," +  server_name + "," + server_version + "," + server_port + "," + str(server_in_lobby) + "," + max_player + "," + player_count
			print("Sending ", string, " to ", ip, " with port ", port_remote)
			send_udp_string(ip, port_remote, string)
		
		elif not Global.is_server and packet_string == "looking for lan" and not is_on_menu:
			print(".............................................but not server")
		
		elif packet_string == "looking for lan":
			print(".............................................but in menu")
		
		else:
			var packet_array = packet_string.split(",")
			
			if packet_array.size() == 7:
				print(".............................................To be shown on list")
				#Received server infos !
				#Emit call with all infos, and add the ip of remote in there
				emit_signal("received_lan_server_broadcast", [packet_array[0], packet_array[1], packet_array[2], packet_array[3], ip, packet_array[4], packet_array[5], packet_array[6]])
			
			else:
				print('.............................................Packet not used')

############################## UTILITARIES ##############################

func send_udp_string(ip: String, port: int, string: String):
	var pac = string.to_ascii()
	udp_network.set_dest_address(ip, port)
	var error = udp_network.put_packet(pac)
	
	if error == 1:
		print("####! Error while sending '", string, "' UDP Packet to ", ip, ":", port)
