extends "res://tests/test_case.gd"
## Touch controls: synthetic touch events must press the right InputMap actions.

const SCENE := preload("res://scenes/match/touch_controls.tscn")
const SCREEN := Vector2(1152, 648)
const STICK_START := Vector2(300, 400)
const MOVE_ACTIONS: Array[StringName] = [&"move_up", &"move_down", &"move_left", &"move_right"]


func test_pick_direction() -> void:
	var radius := TouchControls.JOYSTICK_RADIUS
	check_eq(TouchControls.pick_direction(Vector2(50, 10), radius, Vector2i.ZERO), Vector2i.RIGHT, "right")
	check_eq(TouchControls.pick_direction(Vector2(-10, -50), radius, Vector2i.ZERO), Vector2i.UP, "up")
	check_eq(TouchControls.pick_direction(Vector2(10, 10), radius, Vector2i.RIGHT), Vector2i.ZERO,
			"dead zone")
	check_eq(TouchControls.pick_direction(Vector2(50, 55), radius, Vector2i.RIGHT), Vector2i.RIGHT,
			"diagonal keeps the current direction")
	check_eq(TouchControls.pick_direction(Vector2(50, 55), radius, Vector2i.ZERO), Vector2i.DOWN,
			"diagonal from rest takes the dominant axis")
	check_eq(TouchControls.pick_direction(Vector2(40, 70), radius, Vector2i.RIGHT), Vector2i.DOWN,
			"a clear win of the other axis switches")
	check_eq(TouchControls.pick_direction(Vector2(-50, 5), radius, Vector2i.RIGHT), Vector2i.LEFT,
			"the opposite side switches at once")


func test_joystick_presses_actions() -> void:
	var controls := _make_controls()
	_touch(controls, 0, STICK_START, true)
	check_eq(_pressed(), [] as Array[StringName], "a touch alone gives no direction")
	_drag(controls, 0, STICK_START + Vector2(60, 5))
	check_eq(_pressed(), [&"move_right"] as Array[StringName], "drag right")
	_drag(controls, 0, STICK_START + Vector2(5, -60))
	check_eq(_pressed(), [&"move_up"] as Array[StringName], "drag up")
	_drag(controls, 0, STICK_START + Vector2(4, -8))
	check_eq(_pressed(), [] as Array[StringName], "back in the dead zone")
	_drag(controls, 0, STICK_START + Vector2(60, 0))
	_drag(controls, 0, STICK_START + Vector2(50, 56))
	check_eq(_pressed(), [&"move_right"] as Array[StringName], "diagonal hysteresis keeps right")
	_drag(controls, 0, STICK_START + Vector2(40, 75))
	check_eq(_pressed(), [&"move_down"] as Array[StringName], "clearly down switches")
	_drag(controls, 0, STICK_START + Vector2(400, 0))
	check_eq(_pressed(), [&"move_right"] as Array[StringName], "far drag still works (knob clamped)")
	_touch(controls, 0, STICK_START + Vector2(400, 0), false)
	check_eq(_pressed(), [] as Array[StringName], "release")
	_free(controls)


func test_bomb_and_stick_together() -> void:
	var controls := _make_controls()
	_touch(controls, 0, STICK_START, true)
	_drag(controls, 0, STICK_START + Vector2(-60, 0))
	_touch(controls, 1, controls.bomb_center(), true)
	check(Input.is_action_pressed(&"drop_bomb"), "bomb button presses drop_bomb")
	check_eq(_pressed(), [&"move_left"] as Array[StringName], "stick still held during the bomb")
	_drag(controls, 1, controls.bomb_center() + Vector2(-300, 0))
	check_eq(_pressed(), [&"move_left"] as Array[StringName], "the bomb finger does not move the stick")
	_touch(controls, 1, controls.bomb_center(), false)
	check(not Input.is_action_pressed(&"drop_bomb"), "bomb released")
	check_eq(_pressed(), [&"move_left"] as Array[StringName], "stick unaffected by the bomb release")
	_touch(controls, 2, Vector2(SCREEN.x - 300, 100), true)
	check(not Input.is_action_pressed(&"drop_bomb"), "a touch far from the button does nothing")
	_free(controls)


func test_deactivate_releases_everything() -> void:
	var controls := _make_controls()
	_touch(controls, 0, STICK_START, true)
	_drag(controls, 0, STICK_START + Vector2(0, 60))
	_touch(controls, 1, controls.bomb_center(), true)
	controls.active = false
	check_eq(_pressed(), [] as Array[StringName], "no move action after deactivation")
	check(not Input.is_action_pressed(&"drop_bomb"), "no bomb after deactivation")
	_touch(controls, 3, STICK_START, true)
	_drag(controls, 3, STICK_START + Vector2(60, 0))
	check_eq(_pressed(), [] as Array[StringName], "inactive controls ignore touches")
	controls.active = true
	_touch(controls, 4, STICK_START, true)
	_drag(controls, 4, STICK_START + Vector2(60, 0))
	check_eq(_pressed(), [&"move_right"] as Array[StringName], "active again")
	_free(controls)
	check_eq(_pressed(), [] as Array[StringName], "leaving the tree releases")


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
