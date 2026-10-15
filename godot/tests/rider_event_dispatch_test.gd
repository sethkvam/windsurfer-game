extends "res://tests/test_case.gd"

const UNKNOWN_EVENT := &"misspelled_rider_event"
const PROBE_ARG := "--unknown-rider-event-probe"

var _failures := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var surfer := WindSurfer.new()
	root.add_child(surfer)
	surfer.set_physics_process(false)
	if PROBE_ARG in OS.get_cmdline_user_args():
		surfer.sim.event_emitted.emit(UNKNOWN_EVENT, [])
		quit(0)
		return

	var events := root.get_node("GameEvents")
	var received: Array = []
	var on_jump := func() -> void: received.append(["jump"])
	var on_impact := func(speed: float) -> void: received.append(["impact", speed])
	var on_trick := func(label: String, score: int, combo: int, total: int) -> void:
		received.append([label, score, combo, total])
	events.jump_started.connect(on_jump)
	events.water_impact.connect(on_impact)
	events.trick_landed.connect(on_trick)
	surfer.sim.event_emitted.emit(&"jump_started", [])
	surfer.sim.event_emitted.emit(&"water_impact", [7.5])
	surfer.sim.event_emitted.emit(&"trick_landed", ["Forward", 900, 2, 1800])
	_check(received == [["jump"], ["impact", 7.5], ["Forward", 900, 2, 1800]], "the sim bridge delivers zero, one and four arguments unchanged and once")
	events.jump_started.disconnect(on_jump)
	events.water_impact.disconnect(on_impact)
	events.trick_landed.disconnect(on_trick)
	surfer.queue_free()
	await process_frame

	# The expected assertion runs in a child so the suite still rejects every
	# script error in this process. The child uses the real suite failure gate.
	var output: Array = []
	var code := OS.execute(OS.get_executable_path(), PackedStringArray([
		"--headless", "--audio-driver", "Dummy", "--fixed-fps", "60",
		"--path", ProjectSettings.globalize_path("res://"),
		"--script", "res://tests/run_tests.gd", "--", "rider_event_dispatch_test", PROBE_ARG,
	]), output, true)
	var log := "\n".join(output)
	_check(code == 1, "an unknown rider event fails the suite runner")
	_check(log.contains("Assertion failed: Unknown rider event '%s'" % UNKNOWN_EVENT), "the development failure names the unknown event")
	_check(log.contains("FAILED rider_event_dispatch_test: script error"), "the runner recognizes the failure as a script error")
	if _failures == 0:
		print("PASS rider_event_dispatch_test: delivery and actionable unknown-name failure")
	quit(_failures)

func _check(condition: bool, message: String) -> void:
	if condition:
		print("  ok: ", message)
	else:
		_failures += 1
		push_error("FAIL: " + message)
