extends Control


func _ready():
	pass # Replace with function body.

func _on_BoutonJouer_pressed():
	if $Pseudo.text != '':
		Global.pseudo = $Pseudo.text
		get_tree().change_scene("res://scene/ConnexionMenu.tscn")
	else:
		$AnimationPlayer.play("secouemoilapince")

