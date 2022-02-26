extends Control


func recupere_direction():
	if $GridContainer/Button.pressed:
		return Vector2(0, -1)
	
	if $GridContainer/Button2.pressed:
		return Vector2(-1, 0)
	
	if $GridContainer/Button3.pressed:
		return Vector2(1, 0)
	
	if $GridContainer/Button4.pressed:
		return Vector2(0, 1)
	
	return Vector2.ZERO

