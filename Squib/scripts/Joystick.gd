extends Control


var touch_index: int = -1
var deplacement: Vector2

export var texture_none: Texture
export var texture_gauche: Texture
export var texture_droite: Texture
export var texture_haut: Texture
export var texture_bas: Texture
export var texture_haut_gauche: Texture
export var texture_haut_droite: Texture
export var texture_bas_gauche: Texture
export var texture_bas_droite: Texture



func _input(event):
	if event is InputEventScreenTouch:
		#Recupère le bouton appuié
		var button_touched = get_button_touched(event.position)
		
		if event.pressed:
			if touch_index == -1 and not button_touched == 0:
				#Si pas de bouton appuié et qu'on appuie sur un
				
				touch_index = event.index
				set_deplacement(button_touched)
				
				get_tree().set_input_as_handled()
		
		elif event.index == touch_index:
			#Le bouton est appuié et on enlève l'appui
			
			touch_index = -1
			set_deplacement(0)
			
			get_tree().set_input_as_handled()
	
	elif event is InputEventScreenDrag:
		#Recupère le bouton appuié
		var button_touched = get_button_touched(event.position)
		
		if not button_touched == 0:
			if touch_index == -1:
				#Le doigt passe au dessus du bouton alors qu'il est pas appuié
				
				touch_index = event.index
				set_deplacement(button_touched)
				
				get_tree().set_input_as_handled()
			
			elif touch_index == event.index:
				#Le doigt passe au dessus d'un bouton alors qu'y en a un qu'était appuié
				
				set_deplacement(button_touched)
				
				get_tree().set_input_as_handled()
		
		elif touch_index == event.index:
			#Le doigt bouge et sort des bouton
			
			touch_index = -1
			set_deplacement(button_touched)
			
			get_tree().set_input_as_handled()

func reset_joy():
	touch_index = -1
	set_deplacement(0)

#Change le deplacement en fonction de l'index du bouton touche
func set_deplacement(button_touched: int):
	match button_touched:
		0:
			$Joystick.texture = texture_none
			deplacement = Vector2.ZERO
		
		1:
			$Joystick.texture = texture_haut
			deplacement = Vector2(0, -1)
		
		2:
			$Joystick.texture = texture_haut_droite
			deplacement = Vector2(1, -1).normalized()
		
		3:
			$Joystick.texture = texture_droite
			deplacement = Vector2(1, 0)
		
		4:
			$Joystick.texture = texture_bas_droite
			deplacement = Vector2(1, 1).normalized()
		
		5:
			$Joystick.texture = texture_bas
			deplacement = Vector2(0, 1)
		
		6:
			$Joystick.texture = texture_bas_gauche
			deplacement = Vector2(-1, 1).normalized()
		
		7:
			$Joystick.texture = texture_gauche
			deplacement = Vector2(-1, 0)
		
		8:
			$Joystick.texture = texture_haut_gauche
			deplacement = Vector2(-1, -1).normalized()

#Retourne un bouton entre 0 (pas de bouton) et 8 (d'abord haut puis tourne clockwise jusqu'à haut gauche)
func get_button_touched(touch_position: Vector2) -> int:
	#Entre 0 et 1
	var relative_pos = (touch_position - rect_position) / (rect_size.x * get_global_transform_with_canvas().get_scale().x)
	
	if relative_pos.x > 0 and relative_pos.x < 1 and relative_pos.y > 0 and relative_pos.y < 1:
		#Dans le bouton
		
		if relative_pos.x < 0.33:
			#Partie droite du bouton
			
			if relative_pos.y > 0.33 and relative_pos.y < 0.66:
				#Centre droit
				return 7
			
			elif relative_pos.y < 0.33:
				#Bas droite
				return 8
			
			else:
				#Haut droit
				return 6
		
		elif relative_pos.x > 0.66:
			#Partie gauche du bouton
			if relative_pos.y > 0.33 and relative_pos.y < 0.66:
				#Centre gauche
				return 3
			
			elif relative_pos.y < 0.33:
				#Bas gauche
				return 2
			
			else:
				#Haut gauche
				return 4
		
		else:
			#Au centre vertical du bouton
			if relative_pos.y < 0.33:
				#Centre haut
				return 1
			
			elif relative_pos.y > 0.66:
				#Centre bas
				return 5
			
			else:
				#Centre milieu, le plus comliqué
				
				if relative_pos.x > relative_pos.y:
					if 1 - relative_pos.x > relative_pos.y:
						#Centre triangle haut
						return 1
					
					else:
						#Centre triangle gauche
						return 3
				
				else:
					if 1 - relative_pos.x > relative_pos.y:
						#Centre triangle droit
						return 7
					
					else:
						#Centre triangle bas
						return 5
	
	return 0
