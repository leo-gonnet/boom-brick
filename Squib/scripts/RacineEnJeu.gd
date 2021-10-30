extends Node

export var chemin_bouton_lancement: NodePath
onready var bouton_lancement: Button = get_node(chemin_bouton_lancement)

func _on_BoutonLancementDePartie_pressed():
	Global.etat_de_jeu = Global.ETATS_DE_JEU.EN_JEU
	
	bouton_lancement.queue_free()
	
