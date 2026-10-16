extends RefCounted
## Base for test_*.gd files. Tests call check()/check_eq(); the runner reads `failures`.

var failures: PackedStringArray = []
var current := ""


func check(cond: bool, msg: String = "check failed") -> bool:
	if not cond:
		failures.append("%s: %s" % [current, msg])
	return cond


func check_eq(actual: Variant, expected: Variant, msg: String = "") -> bool:
	if typeof(actual) == typeof(expected) and actual == expected:
		return true
	failures.append("%s: %s expected %s, got %s" % [current, msg, var_to_str(expected), var_to_str(actual)])
	return false
