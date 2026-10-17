extends SceneTree
## Headless test runner. Discovers res://tests/test_*.gd and runs every test_* method.
## Usage: godot --headless --path game -s res://tests/run_tests.gd [-- --only=rng,parity]
## Script errors raised during a test (caught via a Logger) count as failures.
## Exits non-zero if anything failed.


class ErrorCounter extends Logger:
	var mutex := Mutex.new()
	var count := 0
	var last := ""

	func _log_error(function: String, file: String, line: int, code: String, rationale: String,
			_editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		if error_type == ERROR_TYPE_WARNING:
			return
		mutex.lock()
		count += 1
		last = "%s (%s:%d in %s)" % [rationale if rationale != "" else code, file, line, function]
		mutex.unlock()

	func _log_message(_message: String, _error: bool) -> void:
		pass


var _started := false


# Tests run on the first frame, not in _initialize: until then nothing (not even root) is inside
# the tree, so scene tests (popups, focus) would run half-alive.
func _process(_delta: float) -> bool:
	if not _started:
		_started = true
		_run()
	return false


func _run() -> void:
	var only: PackedStringArray = []
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--only="):
			only = a.substr(7).split(",", false)
	var counter := ErrorCounter.new()
	OS.add_logger(counter)

	var files: PackedStringArray = []
	for f in DirAccess.get_files_at("res://tests"):
		if f.begins_with("test_") and f.ends_with(".gd"):
			files.append(f)
	files.sort()

	var passed := 0
	var failed: PackedStringArray = []
	for f in files:
		var stem := f.get_basename().trim_prefix("test_")
		if only.size() > 0 and not only.has(stem):
			continue
		var script: GDScript = load("res://tests/" + f)
		if script == null or not script.can_instantiate():
			failed.append("%s: failed to load" % f)
			continue
		var obj: Object = script.new()
		var methods: PackedStringArray = []
		for m in script.get_script_method_list():
			var name := String(m.name)
			if name.begins_with("test_") and not methods.has(name):
				methods.append(name)
		methods.sort()
		for m in methods:
			obj.set("current", "%s::%s" % [f, m])
			var fails_before: int = obj.get("failures").size()
			var errs_before := counter.count
			var t0 := Time.get_ticks_msec()
			obj.call(m)
			var ms := Time.get_ticks_msec() - t0
			var new_fails: PackedStringArray = obj.get("failures").slice(fails_before)
			if counter.count > errs_before:
				new_fails.append("%s::%s: script error: %s" % [f, m, counter.last])
			if new_fails.is_empty():
				passed += 1
				print("  ok    %s::%s (%d ms)" % [f, m, ms])
			else:
				print("  FAIL  %s::%s" % [f, m])
				failed.append_array(new_fails)

	print("")
	for msg in failed:
		print("FAIL: ", msg)
	print("%d passed, %d failed" % [passed, failed.size()])
	OS.remove_logger(counter)
	quit(1 if failed.size() > 0 else 0)
