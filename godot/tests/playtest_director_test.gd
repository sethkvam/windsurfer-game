extends "res://tests/test_case.gd"

var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var game := (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(game)
	await process_frame
	var director := game.get_node("PlaytestDirector")
	var activity_hud := game.get_node("ActivityHUD")
	var events := root.get_node("GameEvents")

	(activity_hud.find_child("StartPlaytest", true, false) as Button).emit_signal("pressed")
	_expect(director.is_active(), "selector starts an anonymous local playtest session")
	_expect(str(game.get_node("ActivityDirector").snapshot().selected_activity_id) == "freeride", "playtest begins with the first-ride Freeride tutorial")
	_expect((activity_hud.find_child("PlaytestRecording", true, false) as Control).visible, "active recording has a compact visible status")

	events.publish_telemetry({"speed_mps": 2.5})
	events.maneuver_completed.emit("tack", "starboard")
	events.wipeout_started.emit("test", 400.0)
	events.recovery_phase_changed.emit("treading")
	events.recovery_phase_changed.emit("riding")
	_expect(not bool(director.snapshot().report.milestones.recover.succeeded), "a Recovery cut short by a reset is not a recovery milestone")
	events.recovery_completed.emit()
	events.gate_cleared.emit(1, 7, 12.0)
	events.lap_completed.emit(1, 64.0, 64.0, true)
	var partial: Dictionary = director.snapshot().report
	_expect(bool(partial.milestones.accelerate.succeeded) and bool(partial.milestones.tack.succeeded), "canonical sailing events record first success")
	_expect(bool(partial.milestones.recover.succeeded) and bool(partial.milestones.gate.succeeded), "recovery and navigation events record first success")
	_expect(bool(partial.milestones.event_finish.succeeded) and partial.failure_point == "trick", "an event finish leaves the first missing trick as the failure point")
	events.trick_landed.emit("Indy", 100, 1, 100)
	var complete: Dictionary = director.snapshot().last_report
	_expect(not director.is_active() and bool(complete.complete), "all six milestones automatically complete the recording")
	_expect(not (activity_hud.find_child("PlaytestRecording", true, false) as Control).visible, "completion removes the recording strip")
	_expect(str(director.snapshot().last_save_path).is_empty() and not bool(director.snapshot().last_save_succeeded), "headless validation never writes user playtest data")
	var result_receipt := activity_hud.find_child("PlaytestResult", true, false) as Label
	_expect(result_receipt.visible and result_receipt.text.contains("all 6 milestones") and result_receipt.text.contains("not saved"), "completion reports its result and honest headless persistence state")

	activity_hud.playtest_requested.emit()
	_expect(not result_receipt.visible, "starting a new runtime session clears the prior receipt")
	events.publish_telemetry({"speed_mps": 2.5})
	activity_hud.playtest_finish_requested.emit()
	var stopped: Dictionary = director.snapshot().last_report
	_expect(not bool(stopped.complete) and stopped.failure_point == "tack", "manual end preserves the first incomplete failure point")
	_expect(result_receipt.visible and result_receipt.text.contains("complete a tack") and result_receipt.text.contains("not saved"), "manual end exposes the readable failure point without claiming persistence")

	paused = false
	game.queue_free()
	await process_frame
	if _failures.is_empty():
		print("PASS playtest_director_test: local start/end, canonical milestones, failure point, and headless privacy")
		quit(0)
	else:
		for failure in _failures:
			push_error(failure)
		quit(1)


func _expect(condition: bool, message: String) -> void:
	if condition:
		print("  ok: ", message)
	else:
		_failures.append("FAIL playtest_director_test: " + message)
