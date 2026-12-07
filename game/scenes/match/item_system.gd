class_name ItemSystem
extends RefCounted
## Held items in play: mines, banana peels, hammers and pineapples.


class ItemAction:
	extends RefCounted
	var kind := PowerUp.Kind.NONE
	var direction := Vector2i.DOWN
	var time_left := 0.0
