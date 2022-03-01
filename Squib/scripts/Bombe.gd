extends KinematicBody2D


var rayon_explosion: int = 1
var poseur_id: int


func set_rayon_explosion(nouveau_rayon: int):
	rayon_explosion = nouveau_rayon
	
	#Pour chaque position atteignable
	for direction in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]:
		for distance in range(1, rayon_explosion+1):
			#On cree une are de detection de joueur
			var area: Area2D = Area2D.new()
			var coll := CollisionShape2D.new()
			
			coll.disabled = true
			area.monitorable = false
			
			area.collision_layer = 0
			
			area.connect("body_entered", self, "_on_joueur_touche")
			
			add_child(area)
			area.add_child(coll)
			
			area.name = str(direction.x * distance) + "," + str(direction.y * distance)
			coll.name = "CollisionShape2D"
			
			var shape := RectangleShape2D.new()
			shape.extents = Vector2(14, 14)
			coll.shape = shape
			
			area.position = distance * direction * 32

#Un joueur est touche
func _on_joueur_touche(noeud_joueur):
	print("Joueur touché par explosion : ", noeud_joueur.name)
	get_parent().get_parent().rpc("mort_de_joueur", int(noeud_joueur.name))
	get_parent().get_parent().get_node("Joueurs").test_si_reste_joueur()

#L'explosion est finie
func _on_Tween_tween_all_completed():
	queue_free()
	rpc("supprime")

remote func supprime():
	queue_free()
