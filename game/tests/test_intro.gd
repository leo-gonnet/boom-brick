extends "res://tests/test_case.gd"

const SCENE := preload("res://scenes/intro/intro.tscn")
const MENU_SCENE := preload("res://scenes/menu/menu.tscn")
const STEP := 1.0 / 60.0
const SETTLE_TIME := 0.5
## What each card must show, so a tuning change that breaks the story fails here.
const DEATHS: Array[Array] = [[], [], [], [], ["blue"]]

var _test_file := "user://test_intro_settings_%d.cfg" % OS.get_process_id()


func test_a_new_player_sees_the_intro_once() -> void:
	var seen := Settings.intro_seen
	Settings.intro_seen = false
	check(Main.shows_intro(), "a new player sees the intro")
	Settings.intro_seen = true
	check(not Main.shows_intro(), "a returning player goes to the menu")
	Settings.intro_seen = seen


func test_next_walks_every_card_to_the_menu() -> void:
	for touch: bool in [false, true]:
		var run := _start(touch)
		var intro: Control = run["intro"]
		var targets: Array[String] = run["targets"]
		var next: Button = intro.get_node("%NextButton")
		var captions: Array[String] = []
		for i: int in intro._cards.size():
			var caption: String = (intro.get_node("%Caption") as Label).text
			check(not caption.is_empty() and caption not in captions, "card %d has its own caption" % i)
			captions.append(caption)
			check(intro._stage.map_size != Vector2i.ZERO, "card %d draws a map" % i)
			check_eq(intro.get_node("%SkipButton").visible, i < intro._cards.size() - 1, "skip shown on card %d" % i)
			if touch:
				check_eq(intro._controls.visible, i <= 1, "touch controls shown on card %d" % i)
			next.pressed.emit()
		next.pressed.emit()
		check_eq(targets, [Main.MENU] as Array[String], "the last card opens the menu once (touch %s)" % touch)
		check(Settings.intro_seen, "finishing marks the intro seen")
		_stop(run)


func test_skip_opens_the_menu() -> void:
	var run := _start(false)
	var intro: Control = run["intro"]
	(intro.get_node("%SkipButton") as Button).pressed.emit()
	(intro.get_node("%NextButton") as Button).pressed.emit()
	check_eq(run["targets"], [Main.MENU] as Array[String], "skip opens the menu once")
	check(Settings.intro_seen, "skipping marks the intro seen")
	_stop(run)


func test_the_menu_replays_the_intro() -> void:
	var saved_path := Settings.file_path
	Settings.file_path = _test_file
	var menu: Control = MENU_SCENE.instantiate()
	var targets: Array[String] = []
	menu.navigate_requested.connect(func(path: String) -> void: targets.append(path))
	Engine.get_main_loop().root.add_child(menu)
	(menu.get_node("%HowToPlayButton") as Button).pressed.emit()
	check_eq(targets, [Main.INTRO] as Array[String], "how to play opens the intro")
	menu.free()
	Settings.file_path = saved_path
	DirAccess.remove_absolute(_test_file)


func test_every_card_tells_its_story() -> void:
	var run := _start(false)
	var intro: Control = run["intro"]
	for i: int in intro._cards.size():
		var stage := IntroStage.new()
		intro.add_child(stage)
		var length: float = intro._cards[i].scene.call(stage)
		var walls_hit: Array[String] = []
		var time := 0.0
		while time < length + SETTLE_TIME:
			_step_tweens(stage.get_tree())
			time += STEP
			for monkey: Sprite2D in stage._monkeys:
				var cell := ArenaGrid.world_to_cell(monkey.position)
				if monkey.visible and stage._grid.is_solid(cell) and walls_hit.is_empty():
					walls_hit.append("%s at %s, %.2f s" % [_color(monkey), cell, time])
		check(walls_hit.is_empty(), "card %d: a monkey walks through a wall or brick: %s" % [i, walls_hit])
		check(stage._bricks.is_empty(), "card %d: bricks left standing at %s" % [i, stage._bricks.keys()])
		check(stage._power_ups.is_empty(), "card %d: power-ups not picked up at %s" % [i, stage._power_ups.keys()])
		var dead: Array = []
		for monkey: Sprite2D in stage._monkeys:
			if not monkey.visible:
				dead.append(_color(monkey))
		check_eq(dead, DEATHS[i], "card %d: who dies" % i)
		stage.free()
	_stop(run)


func _start(touch: bool) -> Dictionary:
	var saved := {"path": Settings.file_path, "seen": Settings.intro_seen, "touch": Settings.touch_controls}
	Settings.file_path = _test_file
	Settings.intro_seen = false
	Settings.touch_controls = touch
	var intro: Control = SCENE.instantiate()
	var targets: Array[String] = []
	intro.navigate_requested.connect(func(path: String) -> void: targets.append(path))
	Engine.get_main_loop().root.add_child(intro)
	return {"intro": intro, "targets": targets, "saved": saved}


func _stop(run: Dictionary) -> void:
	(run["intro"] as Node).queue_free()
	var saved: Dictionary = run["saved"]
	Settings.file_path = saved["path"]
	Settings.intro_seen = saved["seen"]
	Settings.touch_controls = saved["touch"]
	DirAccess.remove_absolute(_test_file)


## Tests run without frames, so time moves by hand; tweens made during a step start on the next.
func _step_tweens(tree: SceneTree) -> void:
	for tween: Tween in tree.get_processed_tweens():
		if tween.is_valid() and tween.is_running():
			tween.custom_step(STEP)


func _color(monkey: Sprite2D) -> String:
	return monkey.texture.resource_path.get_file().get_basename().trim_prefix("player_")
