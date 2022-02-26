extends Node

export var chemin_bouton_lancement: NodePath
onready var bouton_lancement: Button = get_node(chemin_bouton_lancement)
onready var noeud_joueur = get_node("Monde/Joueurs/Joueur")


func _ready():
	if Global.is_server:
		bouton_lancement.show()
	else:
		bouton_lancement.hide()
	
	nouvelle_partie()

func nouvelle_partie():
	print("On remet tout à zéro en vue de novuelle partie")
	
	$Monde/Joueurs.creer_toutes_les_instances_joueurs()
	
	$CanvasLayer/AffichageTeteHaute/BoutonsDeplacement.hide()
	
	$Monde/Joueurs.hide()
	$Monde/Joueurs/Joueur.name = str(EchangesReseau.pairENet_id)

#Appelé sur le servuer
func _on_BoutonLancementDePartie_pressed():
	print("Lancement de la partie")
	
	Global.etat_de_jeu = Global.ETATS_DE_JEU.EN_JEU
	
	$CanvasLayer/AffichageTeteHaute/BoutonsDeplacement.show()
	$Monde/Joueurs.show()
	
	noeud_joueur.position = $Monde/PointsApparition/Node2D.position
	
	bouton_lancement.hide()
	
	rpc("partie_lancee")

#Appelé sur le client
remote func partie_lancee():
	print("La partie est lancée !")
	Global.etat_de_jeu = Global.ETATS_DE_JEU.EN_JEU
	
	$CanvasLayer/AffichageTeteHaute/BoutonsDeplacement.show()
	$Monde/Joueurs.show()
	
	noeud_joueur.position = $Monde/PointsApparition/Node2D2.position
