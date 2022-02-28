extends KinematicBody2D


var rayon_explosion: int = 1
var poseur_id: int


func set_rayon_explosion(nouveau_rayon: int):
	rayon_explosion = nouveau_rayon
	
	for direction in [Vector2(1, 0), Vector2(-1, 0), Vector2(0, 1), Vector2(0, -1)]:
		for distance in range(1, rayon_explosion+1):
			var area: Area2D = Area2D.new()
			var coll := CollisionShape2D.new()
			
			add_child(area)
			area.add_child(coll)
			
			area.name = str(direction.x * distance) + "," + str(direction.y * distance)
			
			var shape := RectangleShape2D.new()
			shape.extents = Vector2(14, 14)
			coll.shape = shape
			
			area.position = distance * direction * 32


func _on_Tween_tween_all_completed():
	queue_free()
	rpc("supprime")

remote func supprime():
	queue_free()
