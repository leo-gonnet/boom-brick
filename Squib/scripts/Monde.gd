extends Node2D


onready var carte_initiale: Dictionary

onready var murs: TileMap= $Murs
onready var bombes: Node2D= $Bombes

#Ressource de bombe, parée à être instanciée
export var ressource_bombe: PackedScene
export var explosion_texture: Texture

remote func bombe_posee(coordonnees: Vector2):
	var bombe_instance: KinematicBody2D = ressource_bombe.instance()
	
	bombes.add_child(bombe_instance)
	bombe_instance.name = str(coordonnees.x) + "," + str(coordonnees.y)
	bombe_instance.position = coordonnees * murs.cell_size + murs.cell_size / 2
	
	print("Nouvelle (remote) bombe en ", coordonnees, " en position globale : ", bombe_instance.position)

#Appelé lorsque le timer d'une bombe est écoulé
func bombe_explose(bombe: KinematicBody2D):
	var coordonnees_chaine_de_caractere = bombe.name.split(",")
	var coordonnees_bombe := Vector2(int(coordonnees_chaine_de_caractere[0]), int(coordonnees_chaine_de_caractere[1]))
	var tween: Tween = bombe.get_node("Tween")
	
#	rpc("supprime_bombe", bombe.name)
	
	print("Bombe explose : ", bombe.name)
	
	var orangina := Sprite.new()
	bombe.add_child(orangina)
	orangina.texture = explosion_texture
	orangina.hframes = 7
	orangina.vframes = 5
	orangina.scale = Vector2(0.5, 0.5)
	tween.interpolate_property(orangina, "frame", 0, 6, 1)
	
	
	for direction in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]:
		var cocacola : Sprite
		for distance in range(1, bombe.rayon_explosion+1):
			var coordonne_a_tester = coordonnees_bombe + direction * distance
			
			if murs.get_cellv(coordonne_a_tester) == 0:
				#Appelé sur client et serveur
				rpc("supprime_tuile", coordonne_a_tester)
				
				tween.interpolate_property(cocacola, "frame", 7, 13, 1)
				cocacola = Sprite.new()
				bombe.add_child(cocacola)
				cocacola.position = distance * direction * 32
				cocacola.rotation = direction.angle()
				cocacola.scale = Vector2(0.5, 0.5)
				cocacola.texture = explosion_texture
				cocacola.hframes = 7
				cocacola.vframes = 5
				
				break #Y'a un truc on s'arrete
			
			elif murs.get_cellv(coordonne_a_tester) == -1:
				if $Bombes.has_node(str(coordonne_a_tester.x) + "," + str(coordonne_a_tester.y)):
					#$Bombes.get_node(str(coordonne_a_tester.x) + "," + str(coordonne_a_tester.y))
					
					break #Si y'a une bombe sur le chemin, plus de propagation de l'explosion dans cette direction
				
				if cocacola:
					tween.interpolate_property(cocacola, "frame", 7, 13, 1)
					cocacola = Sprite.new()
					bombe.add_child(cocacola)
					cocacola.position = distance * direction * 32
					cocacola.rotation = direction.angle()
					cocacola.scale = Vector2(0.5, 0.5)
					cocacola.texture = explosion_texture
					cocacola.hframes = 7
					cocacola.vframes = 5
					
				else:
					cocacola = Sprite.new()
					bombe.add_child(cocacola)
					cocacola.position = distance * direction * 32
					cocacola.rotation = direction.angle()
					cocacola.scale = Vector2(0.5, 0.5)
					cocacola.texture = explosion_texture
					cocacola.hframes = 7
					cocacola.vframes = 5
					
				continue #Si c'est de l'air on va voir la distance d'après
			
			else: #mur pas cassable
				break #Si c'est pas de l'air, plus de propagation de l'explosion dans cette direction
		
		tween.interpolate_property(cocacola, "frame", 21, 27, 1)
	tween.start()
		
	#Pour l'instant les detections sont fixes
	for noeud_collision in bombe.get_node("DetectPlayerArea2D").get_overlapping_bodies():
		if noeud_collision.name.is_valid_integer():
			print(noeud_collision, " est dans le rayon d'explosion de la bombe")
			print("C'est un joueur !")
			
			rpc("mort_de_joueur", int(noeud_collision.name))
			
			$Joueurs.test_si_reste_joueur()

remotesync func mort_de_joueur(id: int):
	$Joueurs.get_node(str(id)).hide()


remotesync func supprime_tuile(cordonnees: Vector2):
	murs.set_cellv(cordonnees, -1)

remotesync func supprime_bombe(nom_bombe):
	bombes.get_node(nom_bombe).queue_free()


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
