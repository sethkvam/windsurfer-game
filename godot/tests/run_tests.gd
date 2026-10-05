extends SceneTree

## Runs every suite test in this one Godot process. A suite test is any script
## under res://tests/ that extends res://tests/test_case.gd, so adding a test
## needs no list edit. Pass file names (with or without .gd) to run a subset;
## `--` options pass through to the tests' own argument parsing:
##   godot --headless --audio-driver Dummy --path godot --script res://tests/run_tests.gd
##   godot --headless --audio-driver Dummy --path godot --script res://tests/run_tests.gd -- planing_feedback_test
##   godot --path godot --script res://tests/run_tests.gd -- big_wave_runtime_test --capture
## Each test reports its own assertions; the runner fails a test that quits
## non-zero, logs a script error, or does not finish, and exits non-zero if any
## test failed. Between tests it frees what the test added to the root and
## restores the shared state a fresh process would have.

const TestCase := preload("res://tests/test_case.gd")
const TIMEOUT_MS := 300000
## Test-named scripts that keep their own SceneTree process, and why.
const STANDALONE := {
	"sail_window_render_test.gd": "renders through a real display",
	"wave_render_test.gd": "renders through a real display",
}


## Captures script errors so the runner can fail the test that caused them.
## Godot calls loggers from any thread.
class ScriptErrorLogger extends Logger:
	var _mutex := Mutex.new()
	var _errors: Array[String] = []

	func _log_error(_function: String, file: String, line: int, code: String, rationale: String, _editor_notify: bool, error_type: int, _script_backtraces: Array[ScriptBacktrace]) -> void:
		if error_type != ERROR_TYPE_SCRIPT:
			return
		_mutex.lock()
		_errors.append("%s:%d %s" % [file, line, rationale if not rationale.is_empty() else code])
		_mutex.unlock()

	func has_errors() -> bool:
		_mutex.lock()
		var result := not _errors.is_empty()
		_mutex.unlock()
		return result

	func take() -> Array[String]:
		_mutex.lock()
		var result := _errors.duplicate()
		_errors.clear()
		_mutex.unlock()
		return result


var _logger := ScriptErrorLogger.new()


func _initialize() -> void:
	OS.add_logger(_logger)
	call_deferred("_run_all")


func _run_all() -> void:
	var started := Time.get_ticks_msec()
	var failures: Array[String] = []
	var tests := _discover(failures)
	var settings := root.get_node("GameSettings")
	var settings_defaults: Dictionary = settings.snapshot()
	var engine_defaults := [Engine.time_scale, Engine.physics_ticks_per_second, Engine.max_physics_steps_per_frame]
	for path in tests:
		var test_name := path.get_file().get_basename()
		print("==> ", test_name)
		var test_started := Time.get_ticks_msec()
		var autoloads := root.get_children()
		var test: TestCase = load(path).new()
		test.name = test_name
		root.add_child(test)
		test._initialize()
		while test.exit_code < 0 and not _logger.has_errors() and Time.get_ticks_msec() - test_started < TIMEOUT_MS:
			await process_frame
		var exit_code := test.exit_code
		for child in root.get_children():
			if child not in autoloads:
				child.queue_free()
		paused = false
		Engine.time_scale = engine_defaults[0]
		Engine.physics_ticks_per_second = engine_defaults[1]
		Engine.max_physics_steps_per_frame = engine_defaults[2]
		settings.apply_persisted(settings_defaults)
		InputMap.load_from_project_settings()
		for action in InputMap.get_actions():
			Input.action_release(action)
		await process_frame
		var errors := _logger.take()
		var seconds := (Time.get_ticks_msec() - test_started) / 1000.0
		if not errors.is_empty():
			failures.append("%s: script error %s" % [test_name, "; ".join(errors)])
		elif exit_code < 0:
			failures.append("%s: did not call quit() within %d s" % [test_name, TIMEOUT_MS / 1000])
		elif exit_code != 0:
			failures.append("%s: exit code %d" % [test_name, exit_code])
		else:
			print("    ok %s (%.1f s)" % [test_name, seconds])
			continue
		print("    FAILED %s (%.1f s)" % [test_name, seconds])
	print("\n%d suite tests in %.1f s" % [tests.size(), (Time.get_ticks_msec() - started) / 1000.0])
	if failures.is_empty():
		print("All suite tests passed.")
		quit(0)
		return
	for failure in failures:
		printerr("FAILED ", failure)
	quit(1)


## Suite tests under res://tests/, filtered by command-line names. A test-named
## script that still extends SceneTree is reported, so it cannot be skipped
## silently.
func _discover(failures: Array[String]) -> PackedStringArray:
	var wanted := PackedStringArray()
	for arg in OS.get_cmdline_user_args():
		if not arg.begins_with("-"):
			wanted.append(arg.trim_suffix(".gd"))
	var paths := PackedStringArray()
	for file in DirAccess.get_files_at("res://tests"):
		if not file.ends_with(".gd") or file == "test_case.gd" or file == "run_tests.gd":
			continue
		if not wanted.is_empty() and file.get_basename() not in wanted:
			continue
		var script := load("res://tests/" + file) as Script
		var errors := _logger.take()
		if script == null or not script.can_instantiate() or not errors.is_empty():
			failures.append("%s: failed to load %s" % [file, "; ".join(errors)])
			continue
		var base := script
		while base != null and base != TestCase:
			base = base.get_base_script()
		if base == TestCase:
			paths.append("res://tests/" + file)
		elif (file.ends_with("_test.gd") or file.begins_with("test_")) and script.get_instance_base_type() == &"SceneTree" and not STANDALONE.has(file):
			failures.append("%s: extends SceneTree, so the suite would skip it; extend res://tests/test_case.gd or list it in STANDALONE in run_tests.gd" % file)
	return paths
