extends Control

export var chemin_bouton_lancement: NodePath
onready var bouton_lancement: Button = get_node(chemin_bouton_lancement)

export var noeud_joueur_chemin: NodePath
onready var noeud_joueur: KinematicBody2D = get_node(noeud_joueur_chemin)


func _ready():
	$Monde/Joueurs/Joueur.name = str(EchangesReseau.pairENet_id)
	$Monde/Joueurs.creer_toutes_les_instances_joueurs()
	
	$Monde.carte_initiale = $Monde.genere_carte_en_dict()
	
	nouvelle_partie()

remotesync func nouvelle_partie():
	print()
	print("On remet tout à zéro en vue de nouvelle partie")
	
	Global.etat_de_jeu = Global.ETATS_DE_JEU.EN_ATTENTE
	
	if Global.is_server:
		bouton_lancement.show()
		print("Accepte les nouvelles connexions")
		EchangesReseau.accepte_nouvelles_connections()
	
	else:
		bouton_lancement.hide()
	
	
	
	noeud_joueur.rayon_de_bombes = 1
	
	$CanvasLayer/AffichageTeteHaute/ControleMobiles.hide()
	$CanvasLayer/AffichageTeteHaute/ControleMobiles/PoseBombeBouton.set_process_input(false)
	$CanvasLayer/AffichageTeteHaute/ControleMobiles/Joystick.set_process_input(false)
	$CanvasLayer/AffichageTeteHaute/ControleMobiles/Joystick.reset_joy()
	

#Appelé sur le servuer
func _on_BoutonLancementDePartie_pressed():
	
	print()
	print("Lancement de la partie")
	
	EchangesReseau.refuse_nouvelles_connections()
	
	print("Refuse les nouvelles connexions")
	
	Global.etat_de_jeu = Global.ETATS_DE_JEU.EN_JEU
	
	$CanvasLayer/AffichageTeteHaute/ControleMobiles.show()
	$CanvasLayer/AffichageTeteHaute/ControleMobiles/PoseBombeBouton.set_process_input(true)
	$CanvasLayer/AffichageTeteHaute/ControleMobiles/Joystick.set_process_input(true)
	
	noeud_joueur.position = $Monde/PointsApparition/Node2D.position
	$Monde/Joueurs.affiche_toutes_les_instances_joueurs()
	
	for bombe in $Monde/Bombes.get_children():
		bombe.queue_free()
	$Monde.charge_carte($Monde.carte_initiale)
	
	bouton_lancement.hide()
	
	rpc("partie_lancee")

#Appelé sur le client
remote func partie_lancee():
	print("La partie est lancée !")
	Global.etat_de_jeu = Global.ETATS_DE_JEU.EN_JEU
	
	$CanvasLayer/AffichageTeteHaute/ControleMobiles.show()
	$CanvasLayer/AffichageTeteHaute/ControleMobiles/PoseBombeBouton.set_process_input(true)
	$CanvasLayer/AffichageTeteHaute/ControleMobiles/Joystick.set_process_input(true)
	
	noeud_joueur.position = $Monde/PointsApparition/Node2D2.position
	$Monde/Joueurs.affiche_toutes_les_instances_joueurs()
	
	for bombe in $Monde/Bombes.get_children():
		bombe.queue_free()
	$Monde.charge_carte($Monde.carte_initiale)
