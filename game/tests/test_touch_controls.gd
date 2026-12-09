extends "res://tests/test_case.gd"

const SCENE := preload("res://scenes/match/touch_controls.tscn")
const SCREEN := Vector2(1152, 648)
const MOVE_ACTIONS: Array[StringName] = [&"move_up", &"move_down", &"move_left", &"move_right"]


func test_dpad_direction() -> void:
	check_eq(TouchControls.dpad_direction(Vector2(80, 0)), Vector2i.RIGHT, "right")
	check_eq(TouchControls.dpad_direction(Vector2(-10, -80)), Vector2i.UP, "up")
	check_eq(TouchControls.dpad_direction(Vector2(5, 8)), Vector2i.ZERO, "dead zone")
	check_eq(TouchControls.dpad_direction(Vector2(60, -60)), Vector2i(1, -1), "diagonal up-right")
	check_eq(TouchControls.dpad_direction(Vector2(-60, 55)), Vector2i(-1, 1), "diagonal down-left")
	# The wedge is 30 degrees: 15 on each side of the diagonal.
	var inside := Vector2.from_angle(deg_to_rad(45.0 + 13.0)) * 100.0
	var outside := Vector2.from_angle(deg_to_rad(45.0 + 17.0)) * 100.0
	check_eq(TouchControls.dpad_direction(inside), Vector2i(1, 1), "13 degrees from the diagonal: both")
	check_eq(TouchControls.dpad_direction(outside), Vector2i.DOWN, "17 degrees from the diagonal: one arm")
	check_eq(TouchControls.dpad_direction(Vector2(600, 30)), Vector2i.RIGHT, "far from the cross still works")


func test_dpad_presses_actions() -> void:
	var controls := _make_controls()
	var centre := controls.dpad_center()
	_touch(controls, 0, centre, true)
	check_eq(_pressed(), [] as Array[StringName], "a touch in the centre gives no direction")
	_drag(controls, 0, centre + Vector2(80, 5))
	check_eq(_pressed(), [&"move_right"] as Array[StringName], "slide right")
	_drag(controls, 0, centre + Vector2(70, -70))
	check_eq(_pressed(), [&"move_up", &"move_right"] as Array[StringName], "diagonal holds both")
	_drag(controls, 0, centre + Vector2(5, -80))
	check_eq(_pressed(), [&"move_up"] as Array[StringName], "slide to up: instant switch")
	_drag(controls, 0, centre + Vector2(-80, -10))
	check_eq(_pressed(), [&"move_left"] as Array[StringName], "slide to left")
	_drag(controls, 0, centre + Vector2(4, -8))
	check_eq(_pressed(), [] as Array[StringName], "back in the dead zone")
	_touch(controls, 0, centre + Vector2(0, 80), false)
	check_eq(_pressed(), [] as Array[StringName], "release")
	_touch(controls, 1, Vector2(centre.x + 20.0, 60.0), true)
	check_eq(_pressed(), [&"move_up"] as Array[StringName], "touch far above the cross")
	_touch(controls, 1, Vector2(centre.x + 20.0, 60.0), false)
	_free(controls)


func test_bomb_and_dpad_together() -> void:
	var controls := _make_controls()
	var centre := controls.dpad_center()
	_touch(controls, 0, centre, true)
	_drag(controls, 0, centre + Vector2(-80, 0))
	_touch(controls, 1, controls.bomb_center(), true)
	check(Input.is_action_pressed(&"drop_bomb"), "bomb button presses drop_bomb")
	check_eq(_pressed(), [&"move_left"] as Array[StringName], "D-pad still held during the bomb")
	_drag(controls, 1, controls.bomb_center() + Vector2(-700, 0))
	check_eq(_pressed(), [&"move_left"] as Array[StringName], "the bomb finger does not move the D-pad")
	_touch(controls, 1, controls.bomb_center(), false)
	check(not Input.is_action_pressed(&"drop_bomb"), "bomb released")
	check_eq(_pressed(), [&"move_left"] as Array[StringName], "D-pad unaffected by the bomb release")
	_touch(controls, 2, controls.bomb_center() + Vector2(-TouchControls.BOMB_HIT_RADIUS + 10.0, 0.0), true)
	check(Input.is_action_pressed(&"drop_bomb"), "generous bomb hit radius")
	_touch(controls, 2, Vector2.ZERO, false)
	_touch(controls, 3, Vector2(SCREEN.x - 300, 100), true)
	check(not Input.is_action_pressed(&"drop_bomb"), "a touch far from the button does nothing")
	_free(controls)


func test_controls_keep_corners_free() -> void:
	var controls := _make_controls()
	var corner := ScreenSafe.CORNER
	var dpad := controls.dpad_center()
	var bomb := controls.bomb_center()
	check(dpad.x - TouchControls.DPAD_RADIUS >= corner, "D-pad left arm away from the edge")
	check(SCREEN.y - (dpad.y + TouchControls.DPAD_RADIUS) >= 20.0, "D-pad bottom arm above the edge")
	check(dpad.x - TouchControls.ARM_WIDTH / 2.0 >= corner, "bottom arm away from the corner")
	var to_corner := (SCREEN - bomb).length() - TouchControls.BOMB_RADIUS
	check(to_corner >= corner, "bomb button away from the corner (%f)" % to_corner)
	_free(controls)


func test_deactivate_releases_everything() -> void:
	var controls := _make_controls()
	var centre := controls.dpad_center()
	_touch(controls, 0, centre, true)
	_drag(controls, 0, centre + Vector2(0, 80))
	_touch(controls, 1, controls.bomb_center(), true)
	controls.active = false
	check_eq(_pressed(), [] as Array[StringName], "no move action after deactivation")
	check(not Input.is_action_pressed(&"drop_bomb"), "no bomb after deactivation")
	_touch(controls, 3, centre, true)
	_drag(controls, 3, centre + Vector2(80, 0))
	check_eq(_pressed(), [] as Array[StringName], "inactive controls ignore touches")
	controls.active = true
	_touch(controls, 4, centre, true)
	_drag(controls, 4, centre + Vector2(80, 0))
	check_eq(_pressed(), [&"move_right"] as Array[StringName], "active again")
	_free(controls)
	check_eq(_pressed(), [] as Array[StringName], "leaving the tree releases")


func test_thumb_held_through_deactivation_takes_the_dpad() -> void:
	var controls := _make_controls()
	var centre := controls.dpad_center()
	controls.active = false
	_touch(controls, 0, centre, true)
	controls.active = true
	_drag(controls, 0, centre + Vector2(-80, 0))
	check_eq(_pressed(), [&"move_left"] as Array[StringName], "a thumb already down steers once it moves")
	_touch(controls, 0, centre, false)
	check_eq(_pressed(), [] as Array[StringName], "lifting it releases")
	_free(controls)


func _make_controls() -> TouchControls:
	var controls := SCENE.instantiate() as TouchControls
	var tree := Engine.get_main_loop() as SceneTree
	tree.root.add_child(controls)
	controls.set_anchors_preset(Control.PRESET_TOP_LEFT)
	controls.size = SCREEN
	controls.show()
	return controls


func _free(controls: TouchControls) -> void:
	controls.get_parent().remove_child(controls)
	controls.free()


func _touch(controls: TouchControls, index: int, point: Vector2, pressed: bool) -> void:
	var event := InputEventScreenTouch.new()
	event.index = index
	event.position = point
	event.pressed = pressed
	controls.handle_event(event)


func _drag(controls: TouchControls, index: int, point: Vector2) -> void:
	var event := InputEventScreenDrag.new()
	event.index = index
	event.position = point
	controls.handle_event(event)


func _pressed() -> Array[StringName]:
	var result: Array[StringName] = []
	for action: StringName in MOVE_ACTIONS:
		if Input.is_action_pressed(action):
			result.append(action)
	return result
