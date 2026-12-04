extends RefCounted
## Base class for test suites: every method named test_* is one test.
## Checks record failures; the runner reports them.

var failures: Array[String] = []


func check(condition: bool, message: String) -> void:
	if not condition:
		failures.append(message)


func check_eq(actual: Variant, expected: Variant, message: String) -> void:
	if actual != expected:
		failures.append("%s (got %s, expected %s)" % [message, actual, expected])


func check_near(actual: float, expected: float, message: String, tolerance := 0.05) -> void:
	if absf(actual - expected) > tolerance:
		failures.append("%s (got %f, expected %f)" % [message, actual, expected])
