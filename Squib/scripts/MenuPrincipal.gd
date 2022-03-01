extends Control


func _ready():
	Global.connect("_data_loaded", self, "charge_pseudo")
#	Global.load_datas()

func charge_pseudo(has_data):
	#Si y'a des donnees existantes
	if has_data:
		$Pseudo.text = Global.data.pseudo

func _on_BoutonJouer_pressed():
	if $Pseudo.text != '':
		Global.pseudo = $Pseudo.text
		Global.data.pseudo = Global.pseudo
#		Global.save_datas()
		get_tree().change_scene("res://scene/ConnexionMenu.tscn")
	
	else:
		$AnimationPlayer.play("secouemoilapince")

