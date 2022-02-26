extends KinematicBody2D

var rayon_explosion := 1


func _on_Tween_tween_all_completed():
	queue_free()
	rpc("supprime")

remote func supprime():
	queue_free()
