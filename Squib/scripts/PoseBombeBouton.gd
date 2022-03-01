extends TextureRect


signal pose_bombe()


func _input(event):
	if event is InputEventScreenTouch:
		if event.pressed and _is_point_inside_button_area(event.position):
			emit_signal("pose_bombe")
			
			get_tree().set_input_as_handled()


func _is_point_inside_button_area(point: Vector2) -> bool:
	var x: bool = point.x >= rect_global_position.x and point.x <= rect_global_position.x + (rect_size.x * get_global_transform_with_canvas().get_scale().x)
	var y: bool = point.y >= rect_global_position.y and point.y <= rect_global_position.y + (rect_size.y * get_global_transform_with_canvas().get_scale().y)
	return x and y
