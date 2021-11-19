extends Node2D

onready var murs := $Murs


func _ready():
	Global.pairENet.connect("peer_connected", self, "_nouveau_connecte")
	Global.pairENet.connect("peer_disconnected", self, "_nouveau_deconnecte")


func charge_carte(carte_a_charger: Dictionary):
	murs.clear()
	
	for id in carte_a_charger.keys():
		for pos in carte_a_charger[id]:
			murs.set_cell(pos.x, pos.y, id)

#Appelé lorsque le timer d'une bombe est écoulé
func bombe_explose(bombe: KinematicBody2D):
	var coordonnees_chaine_de_caractere = bombe.name.split(",")
	var coordonnees_bombe := Vector2(int(coordonnees_chaine_de_caractere[0]), int(coordonnees_chaine_de_caractere[1]))
	
	print("Bombe explose : ", bombe.name)
	
	for direction in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]:
		for distance in range(1, bombe.rayon_explosion):
			var coordonne_a_tester = coordonnees_bombe + direction * distance
			
			if murs.get_cellv(coordonne_a_tester) == 0:
				murs.set_cellv(coordonne_a_tester, -1)
				break
			
			elif murs.get_cellv(coordonne_a_tester) == -1:
				continue #Si c'est de l'air on va voir la distance d'après
			
			else:
				break #Si c'est pas de l'air, plus de propagation de l'explosion dans cette direction
	
	bombe.queue_free()
