class_name PilotController
extends RefCounted
## Drives the players this peer controls: the local one, and the bots when this peer is the host.


class Pilot:
	extends RefCounted
	var intent := MoveIntent.new()
	var ignored: Array[Vector2i] = []
	var push_cooldown := 0.0
	var busy := 0.0
