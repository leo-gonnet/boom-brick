extends SceneTree
## Headless test runner for rules/.
## Run: cd game && godot --headless -s tests/run_tests.gd

const TestCase := preload("res://tests/test_case.gd")
const SUITES: Array[GDScript] = [
	preload("res://tests/test_arena_grid.gd"),
	preload("res://tests/test_explosion.gd"),
	preload("res://tests/test_movement.gd"),
	preload("res://tests/test_power_ups.gd"),
]


func _initialize() -> void:
	var passed := 0
	var failed := 0
	for script: GDScript in SUITES:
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
