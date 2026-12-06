extends SceneTree
## Headless test runner for rules/ and the touch controls.
## Run: cd game && godot --headless -s tests/run_tests.gd

const TestCase := preload("res://tests/test_case.gd")
## Loaded at run time, not preloaded: a suite that fails to compile must fail the run
## instead of silently dropping its tests.
const SUITES: Array[String] = [
	"res://tests/test_arena_grid.gd",
	"res://tests/test_bot_brain.gd",
	"res://tests/test_bomb_slide.gd",
	"res://tests/test_conveyor.gd",
	"res://tests/test_explosion.gd",
	"res://tests/test_items.gd",
	"res://tests/test_map_gen.gd",
	"res://tests/test_movement.gd",
	"res://tests/test_power_ups.gd",
	"res://tests/test_touch_controls.gd",
]


func _initialize() -> void:
	# Deferred: the root only enters the tree after _initialize (touch tests need it).
	_run_all.call_deferred()


func _run_all() -> void:
	var passed := 0
	var failed := 0
	for path: String in SUITES:
		var script := load(path) as GDScript
		if script == null or not script.can_instantiate():
			failed += 1
			print("FAIL %s: does not compile" % path.get_file())
			continue
		for method: Dictionary in script.get_script_method_list():
			var method_name: String = method["name"]
			if not method_name.begins_with("test_"):
				continue
			var suite: TestCase = script.new()
			suite.call(method_name)
			var test_name := "%s.%s" % [script.resource_path.get_file().get_basename(), method_name]
			if suite.failures.is_empty():
				passed += 1
				print("PASS %s" % test_name)
			else:
				failed += 1
				print("FAIL %s: %s" % [test_name, "; ".join(PackedStringArray(suite.failures))])
	print("%d passed, %d failed" % [passed, failed])
	quit(1 if failed > 0 else 0)
