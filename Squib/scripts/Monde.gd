extends Node2D


func _ready():
	Global.pairENet.connect("peer_connected", self, "_nouveau_connecte")
	Global.pairENet.connect("peer_disconnected", self, "_nouveau_deconnecte")


func charge_carte(carte_a_charger: Dictionary):
	get_node("Murs").clear()
	for id in carte_a_charger.keys():
		for pos in carte_a_charger[id]:
			get_node("Murs").set_cell(pos.x, pos.y, id)
