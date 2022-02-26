extends Button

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

#Set little variables to be displayed
func set_infos(full_server_details: Array):
	$HBoxContainer/Label.text = str(full_server_details[7]) + "/" + str(full_server_details[6])
	$HBoxContainer/VBoxContainer/Label.bbcode_text = full_server_details[1]
	$HBoxContainer/VBoxContainer/Label2.text = full_server_details[4] + ":" + str(full_server_details[3]) + " v" + full_server_details[2]
	
	#By default, set it not to be disabled
	disabled = false
	
	#If another version of game
	if not full_server_details[2] == Global.version:
		disabled = true
		#In red
		$HBoxContainer/VBoxContainer/Label.bbcode_text += " - [color=#ca7a7a]Mauvaise version du jeu[/color]"
	
	#Room full
	elif int(full_server_details[7]) >= int(full_server_details[6]):
		disabled = true
		#In red
		$HBoxContainer/VBoxContainer/Label.bbcode_text += " - [color=#ca7a7a]La partie est pleine[/color]"
	
	elif full_server_details[5] == "False":
		disabled = true
		#In cyan
		$HBoxContainer/VBoxContainer/Label.bbcode_text += " - [color=#59d1f8]En partie...[/color]"
