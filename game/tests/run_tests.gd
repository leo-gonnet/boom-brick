extends SceneTree

const TestCase := preload("res://tests/test_case.gd")
const SUITE_DIR := "res://tests/"


## Records engine errors (runtime script errors, push_error) so a test that hits one fails.
class ErrorCatcher extends Logger:
	var errors: Array[String] = []

	func _log_error(function: String, file: String, line: int, code: String, rationale: String,
			_editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		if error_type == ERROR_TYPE_WARNING:
			return
		errors.append("%s (%s:%d)" % [rationale if not rationale.is_empty() else code,
				file.get_file(), line])


func _initialize() -> void:
	# Deferred: the root only enters the tree after _initialize (touch tests need it).
	_run_all.call_deferred()


func _run_all() -> void:
	var passed := 0
	var failed := 0
	var catcher := ErrorCatcher.new()
	OS.add_logger(catcher)
	for path: String in _find_suites():
		catcher.errors.clear()
		var script := load(path) as GDScript
		if script == null or not script.can_instantiate() or not catcher.errors.is_empty():
			failed += 1
			print("FAIL %s: does not compile or load: %s" % [path.get_file(), "; ".join(PackedStringArray(catcher.errors))])
			continue
		for method: Dictionary in script.get_script_method_list():
			var method_name: String = method["name"]
			if not method_name.begins_with("test_"):
				continue
			var suite: TestCase = script.new()
			catcher.errors.clear()
			suite.call(method_name)
			# Let deferred calls queued by the test run, so their errors are blamed on it.
			await process_frame
			for error: String in catcher.errors:
				suite.failures.append("engine error: " + error)
			var test_name := "%s.%s" % [script.resource_path.get_file().get_basename(), method_name]
			if suite.failures.is_empty():
				passed += 1
				print("PASS %s" % test_name)
			else:
				failed += 1
				print("FAIL %s: %s" % [test_name, "; ".join(PackedStringArray(suite.failures))])
	await process_frame
	if not catcher.errors.is_empty():
		failed += 1
		print("FAIL stray engine errors: %s" % "; ".join(PackedStringArray(catcher.errors)))
	print("%d passed, %d failed" % [passed, failed])
	OS.remove_logger(catcher)
	quit(1 if failed > 0 else 0)


func _find_suites() -> Array[String]:
	var paths: Array[String] = []
	for file: String in DirAccess.get_files_at(SUITE_DIR):
		if file.begins_with("test_") and file.ends_with(".gd"):
			paths.append(SUITE_DIR + file)
	paths.sort()
	return paths
