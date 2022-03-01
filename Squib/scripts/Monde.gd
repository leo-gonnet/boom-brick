extends Node2D


onready var carte_initiale: Dictionary

onready var murs: TileMap = $Murs
onready var bombes: Node2D = $Bombes

#Ressource de bombe, parée à être instanciée
export var ressource_bombe: PackedScene
export var explosion_texture: Texture

remotesync func bombe_posee(coordonnees: Vector2, rayon_de_bombes: int, poseur_id: int):
	#Test normalement redondant
	if not bombes.has_node(str(coordonnees.x) + "," + str(coordonnees.y)):
		#On cree la bombe
		var bombe_instance: KinematicBody2D = ressource_bombe.instance()
		
		bombes.add_child(bombe_instance)
		bombe_instance.name = str(coordonnees.x) + "," + str(coordonnees.y)
		bombe_instance.position = coordonnees * murs.cell_size + murs.cell_size / 2
		
		#Parametrs de la bombe
		bombe_instance.set_rayon_explosion(rayon_de_bombes)
		bombe_instance.poseur_id = poseur_id
		
		if Global.is_server:
			#Les calculs de bombe sont fait sur le serveur
			bombe_instance.get_node("TimerAvantExplosion").connect("timeout", self, "bombe_explose", [bombe_instance])
			bombe_instance.get_node("TimerAvantExplosion").start()


#Appelé lorsque le timer d'une bombe est écoulé sur le serveur
func bombe_explose(bombe: KinematicBody2D):
	var coordonnees_chaine_de_caractere = bombe.name.split(",")
	var coordonnees_bombe := Vector2(int(coordonnees_chaine_de_caractere[0]), int(coordonnees_chaine_de_caractere[1]))
	var tween: Tween = bombe.get_node("Tween")
	#Choix de la texture centrale lors de l'anim explosion
	var orientation_tetxure_explosion_centre := []
	
#	print("Bombe explose : ", bombe.name)
	
	rpc("cache_bombe", bombe.name)
	
	bombe.get_node("0,0").get_node("CollisionShape2D").disabled = false
	
	for direction in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]:
		
		if murs.get_cellv(coordonnees_bombe + direction) == 1:
			orientation_tetxure_explosion_centre.append(1)
		else:
			orientation_tetxure_explosion_centre.append(0)
		
		for distance in range(1, bombe.rayon_explosion+1):
			var coordonne_a_tester = coordonnees_bombe + direction * distance
			
			### SI LE MUR EST CASSABLE ###
			if murs.get_cellv(coordonne_a_tester) == 0:
				rpc("supprime_tuile", coordonne_a_tester)
				
				if distance > 1:
					#Si il y a une texture avant, on la met comme non-fin d'explosion
					rpc("ajoute_texture_explosion_bombe", bombe.name, (distance-1) * direction * 32, direction.angle(), 7)
				
				#On ajoute la texture de fin d'explosion
				rpc("ajoute_texture_explosion_bombe", bombe.name, distance * direction * 32, direction.angle(), 14)
				
				rpc_id(bombe.poseur_id, "ajoute_rayon_bombe_joueur", bombe.poseur_id)
				
				break #Y'a un truc on s'arrete
			
			### AIR ###
			elif murs.get_cellv(coordonne_a_tester) == -1:
				### BOMBE ###
				if $Bombes.has_node(str(coordonne_a_tester.x) + "," + str(coordonne_a_tester.y)):
					#$Bombes.get_node(str(coordonne_a_tester.x) + "," + str(coordonne_a_tester.y))
					
					if distance > 1:
						#La fin de l'explosion avant la bombe
						rpc("ajoute_texture_explosion_bombe", bombe.name, (distance-1) * direction * 32, direction.angle(), 14)
					
					break #Si y'a une bombe sur le chemin, plus de propagation de l'explosion dans cette direction
				
				
				if Global.etat_de_jeu in [Global.ETATS_DE_JEU.EN_JEU, Global.ETATS_DE_JEU.SPECTATEUR]:
					#Active la zone de detection de joueurs
					bombe.get_node(str(direction.x * distance) + "," + str(direction.y * distance)).get_node("CollisionShape2D").disabled = false
					
#					for noeud_collision in bombe.get_node(str(direction.x * distance) + "," + str(direction.y * distance)).get_overlapping_bodies():
#						if noeud_collision.name.is_valid_integer():
#							print(noeud_collision, " explose !")
#
#							rpc("mort_de_joueur", int(noeud_collision.name))
#
#							$Joueurs.test_si_reste_joueur()
				
				
				if distance > 1:
					#Si il y a une texture avant, on la met comme non-fin d'explosion
					rpc("ajoute_texture_explosion_bombe", bombe.name, (distance-1) * direction * 32, direction.angle(), 7)
				
				#Si on est arrivé à la fin de l'explosion mais que c'est de l'air on met la fin de l'explosion
				if distance == bombe.rayon_explosion:
					rpc("ajoute_texture_explosion_bombe", bombe.name, distance * direction * 32, direction.angle(), 14)
				
				continue #Si c'est de l'air on va voir la distance d'après
			
			### MUR PAS CASSABLE ###
			else: #mur pas cassable
				if distance > 1:
					#La fin de l'explosion avant le mur pas cassable
					rpc("ajoute_texture_explosion_bombe", bombe.name, (distance-1) * direction * 32, direction.angle(), 14)
				
				break #Si c'est pas de l'air, plus de propagation de l'explosion dans cette direction
	
	#ajout de la texture centrale
	var somme_orientation_texture_centrale = 0
	for e in orientation_tetxure_explosion_centre:
		somme_orientation_texture_centrale +=e
	match somme_orientation_texture_centrale:
		0: #si il y a 0 murs verts autour de la bombe
			rpc("ajoute_texture_explosion_bombe", bombe.name, Vector2.ZERO, 0, 0)
		1:
			if orientation_tetxure_explosion_centre[0] == 1:
				rpc("ajoute_texture_explosion_bombe", bombe.name, Vector2.ZERO, PI/2, 21)
			elif orientation_tetxure_explosion_centre[1] == 1:
				rpc("ajoute_texture_explosion_bombe", bombe.name, Vector2.ZERO, 3*PI/2, 21)
			elif orientation_tetxure_explosion_centre[2] == 1:
				rpc("ajoute_texture_explosion_bombe", bombe.name, Vector2.ZERO, PI, 21)
			else:
				rpc("ajoute_texture_explosion_bombe", bombe.name, Vector2.ZERO, 0, 21)
		2:
			if orientation_tetxure_explosion_centre[0] == 1:
				if orientation_tetxure_explosion_centre[1] == 1: #0 et 1
					rpc("ajoute_texture_explosion_bombe", bombe.name, Vector2.ZERO, PI/2, 7)
				elif orientation_tetxure_explosion_centre[2] == 1: #0 et 2
					rpc("ajoute_texture_explosion_bombe", bombe.name, Vector2.ZERO, 3*PI/2, 28)
				elif orientation_tetxure_explosion_centre[3] == 1: #0 et 3
					rpc("ajoute_texture_explosion_bombe", bombe.name, Vector2.ZERO, 0, 28)
			elif  orientation_tetxure_explosion_centre[1] == 1:
				if orientation_tetxure_explosion_centre[2] == 1: #1 et 2
					rpc("ajoute_texture_explosion_bombe", bombe.name, Vector2.ZERO, PI, 28)
				elif orientation_tetxure_explosion_centre[3] == 1: #1 et 3
					rpc("ajoute_texture_explosion_bombe", bombe.name, Vector2.ZERO, PI/2, 28)
			else: # il ne reste que le cas (2 et 3) des murs verts
					rpc("ajoute_texture_explosion_bombe", bombe.name, Vector2.ZERO, 0, 7)
		3:
			if orientation_tetxure_explosion_centre[0] == 0:
				rpc("ajoute_texture_explosion_bombe", bombe.name, Vector2.ZERO, PI, 14)
			elif orientation_tetxure_explosion_centre[1] == 0:
				rpc("ajoute_texture_explosion_bombe", bombe.name, Vector2.ZERO, 0, 14)
			elif orientation_tetxure_explosion_centre[2] == 0:
				rpc("ajoute_texture_explosion_bombe", bombe.name, Vector2.ZERO, PI/2, 14)
			else:
				rpc("ajoute_texture_explosion_bombe", bombe.name, Vector2.ZERO, 3*PI/2, 14)
			
		
	
	#Un test pour verifier que toutes les textures soient instanciées/un timer serait pas de trop (cf latence)
	rpc("start_bombe_animation", bombe.name)

#Joueur mort
remotesync func mort_de_joueur(id: int):
	$Joueurs.cache_joueur(id)

# Supprime une tuile dans les murs
remotesync func supprime_tuile(cordonnees: Vector2):
	murs.set_cellv(cordonnees, -1)

#Si chanceux, le joueur a de meilleurs bombes
remotesync func ajoute_rayon_bombe_joueur(id: int):
#	print("Une chance de plus de rayon")
	
	if randf() > 0.9:
#		print("Reussi !")
		$Joueurs.get_node(str(id)).rayon_de_bombes += 1
	
#	else:
#		print("Rate...")

#Cache la bombe, mais laisse l'explosion
remotesync func cache_bombe(nom_bombe):
	var bombe = bombes.get_node(nom_bombe)
	bombe.get_node("texture").hide()
	bombe.get_node("CollisionShape2D").disabled = true
	bombe.get_node("CollisionShape2D2").disabled = true
	bombe.get_node("CollisionShape2D3").disabled = true
	bombe.get_node("CollisionShape2D4").disabled = true

#Ajoute une texture comme enfant de la bombe
remotesync func ajoute_texture_explosion_bombe(nom_bombe, position, rotation, start_frame):
	var bombe = bombes.get_node(nom_bombe)
	var cocacola = Sprite.new()
	
	bombe.add_child(cocacola)
	
	cocacola.position = position
	cocacola.rotation = rotation
	cocacola.scale = Vector2(0.5, 0.5)
	cocacola.texture = explosion_texture
	cocacola.hframes = 7
	cocacola.vframes = 5
	
	bombe.get_node("Tween").interpolate_property(cocacola, "frame", start_frame, start_frame + 6, 0.2)

#Lance l'animation d'explosion de la bombe
remotesync func start_bombe_animation(nom_bombe):
	bombes.get_node(nom_bombe).get_node("Tween").start()




func genere_carte_en_dict():
	var carte: Dictionary = {}

	for id in murs.tile_set.get_tiles_ids():
		carte[id] = murs.get_used_cells_by_id(id)

	return carte

func charge_carte(carte_a_charger: Dictionary):
	murs.clear()

	for id in carte_a_charger.keys():
		for pos in carte_a_charger[id]:
			murs.set_cell(pos.x, pos.y, id)
