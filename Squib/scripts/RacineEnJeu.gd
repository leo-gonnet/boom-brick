extends Control

export var chemin_bouton_lancement: NodePath
onready var bouton_lancement: Button = get_node(chemin_bouton_lancement)

export var noeud_joueur_chemin: NodePath
onready var noeud_joueur: KinematicBody2D = get_node(noeud_joueur_chemin)


func _ready():
	#Les joueurs ont pour nom l'id du pair associe
	$Monde/Joueurs/Joueur.name = str(EchangesReseau.pairENet_id)
	
	#Ajoute tous les joueurs qui se sont enregistrés avant l'initialisation
	$Monde/Joueurs.creer_toutes_les_instances_joueurs()
	
	#On sauvegarde la carte pour la restaurer si besoin
	$Monde.carte_initiale = $Monde.genere_carte_en_dict()
	
	#Prepare le terrain pour passer une bonne partie
	nouvelle_partie()

remotesync func nouvelle_partie():
	print()
	print("On remet tout à zéro en vue de nouvelle partie")
	
	#En attente du lancement
	Global.etat_de_jeu = Global.ETATS_DE_JEU.EN_ATTENTE
	
	if Global.is_server:
		#Seul le serveur peut lancer la partie
		bouton_lancement.show()
		#C'est le moment où les gens peuvent rejoindre
		EchangesReseau.accepte_nouvelles_connections()
	
	else:
		bouton_lancement.hide()
	
	#Reinitialise la portee des bombes
	noeud_joueur.rayon_de_bombes = 1
	
	#On met bien tous les controles pour mobiles
	$CanvasLayer/AffichageTeteHaute/ControleMobiles.hide()
	$CanvasLayer/AffichageTeteHaute/ControleMobiles/PoseBombeBouton.set_process_input(false)
	$CanvasLayer/AffichageTeteHaute/ControleMobiles/Joystick.set_process_input(false)
	$CanvasLayer/AffichageTeteHaute/ControleMobiles/Joystick.reset_joy()
	

#Appelé sur le servuer
func _on_BoutonLancementDePartie_pressed():
	
	print()
	print("Lancement de la partie")
	
	#On ne rejoint pas la partie en cours (en spectateur si, mais plus tard...)
	EchangesReseau.refuse_nouvelles_connections()
	
	print("Refuse les nouvelles connexions")
	
	Global.etat_de_jeu = Global.ETATS_DE_JEU.EN_JEU
	
	#On affiche les controles
	$CanvasLayer/AffichageTeteHaute/ControleMobiles.show()
	$CanvasLayer/AffichageTeteHaute/ControleMobiles/PoseBombeBouton.set_process_input(true)
	$CanvasLayer/AffichageTeteHaute/ControleMobiles/Joystick.set_process_input(true)
	
	#On met le joueur en place
	noeud_joueur.position = $Monde/PointsApparition/Node2D.position
	$Monde/Joueurs.affiche_toutes_les_instances_joueurs()
	
	#On enleve les bombes si y'en a qui trainent
	for bombe in $Monde/Bombes.get_children():
		bombe.queue_free()
	
	#On remet la carte d'origine
	$Monde.charge_carte($Monde.carte_initiale)
	
	bouton_lancement.hide()
	
	rpc("partie_lancee")

#Appelé sur le client
remote func partie_lancee():
	print("La partie est lancée !")
	Global.etat_de_jeu = Global.ETATS_DE_JEU.EN_JEU
	
	#On affiche les controles
	$CanvasLayer/AffichageTeteHaute/ControleMobiles.show()
	$CanvasLayer/AffichageTeteHaute/ControleMobiles/PoseBombeBouton.set_process_input(true)
	$CanvasLayer/AffichageTeteHaute/ControleMobiles/Joystick.set_process_input(true)
	
	#On met le joueur en place
	noeud_joueur.position = $Monde/PointsApparition/Node2D2.position
	$Monde/Joueurs.affiche_toutes_les_instances_joueurs()
	
	#On enleve les bombes si y'en a qui trainent
	for bombe in $Monde/Bombes.get_children():
		bombe.queue_free()
	
	#On remet la carte d'origine
	$Monde.charge_carte($Monde.carte_initiale)
