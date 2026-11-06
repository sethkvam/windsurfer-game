extends "res://tests/test_case.gd"

var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var game := (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(game)
	await process_frame
	var director := game.get_node("ProfileDirector")
	var profile_hud := game.get_node("ProfileHUD")
	var activity_hud := game.get_node("ActivityHUD")
	var course := game.get_node("CourseDirector")
	var settings := root.get_node("GameSettings")
	var events := root.get_node("GameEvents")

	_expect(director.snapshot().schema_version == 1, "runtime composes the schema-v1 local profile")
	settings.set_art_style(2)
	settings.set_master_volume(0.35)
	settings.set_instrumented_hud(true)
	_expect(int(director.snapshot().settings.art_style) == 2 and is_equal_approx(float(director.snapshot().settings.master_volume), 0.35) and bool(director.snapshot().settings.instrumented_hud), "GameSettings changes reach the profile")

	settings.set_board_livery(1)
	director.cycle_cosmetic("board")
	_expect(int(settings.board_livery) == 3, "cosmetic cycling skips a locked challenge reward")
	events.trick_state_updated.emit({"total_score": 1500})
	settings.set_board_livery(1)
	director.cycle_cosmetic("board")
	_expect(int(settings.board_livery) == 2 and "board:aqua-circuit" in director.snapshot().cosmetic_unlock_ids, "challenge completion unlocks and selects Aqua Circuit")

	for time in [62.5, 70.0, 58.25]:
		events.lap_completed.emit(1, time, minf(time, 62.5), time == 58.25)
	_expect(is_equal_approx(float(director.snapshot().records.course_best_seconds["windward-circuit"]), 58.25), "runtime retains the lower course personal best")
	_expect("outfit:retro-wave" in director.snapshot().cosmetic_unlock_ids, "three observed laps unlock Retro Wave")
	# A reset mid-wipeout goes straight from catapult to riding: an aborted
	# Recovery, not a completed one.
	for _index in 3:
		events.recovery_phase_changed.emit("catapult")
		events.recovery_phase_changed.emit("riding")
	_expect("sail:ultraviolet" not in director.snapshot().cosmetic_unlock_ids, "resets during a wipeout do not count as recoveries")
	for _index in 3:
		events.recovery_completed.emit()
	_expect("sail:ultraviolet" in director.snapshot().cosmetic_unlock_ids, "three completed recoveries unlock Ultraviolet")

	activity_hud.profile_requested.emit()
	await process_frame
	_expect(profile_hud.visible and (profile_hud.find_child("HighestFreestyleScore", true, false) as Label).text == "1500 points", "activity selector opens current progress")
	_expect((profile_hud.find_child("CoursePersonalBest", true, false) as Label).text.contains("00:58.25"), "progress overlay renders the persisted course best")
	director.call("_on_reset_requested")
	_expect(int(director.snapshot().records.freestyle_high_score) == 0 and director.snapshot().records.course_best_seconds.is_empty(), "confirmed reset clears local records")
	_expect(int(settings.art_style) == 0 and is_equal_approx(float(settings.master_volume), 0.8) and not bool(settings.instrumented_hud), "confirmed reset restores settings defaults")
	_expect(is_equal_approx(float(course.best_seconds), 0.0), "confirmed reset clears the live course best")

	paused = false
	game.queue_free()
	await process_frame
	if _failures.is_empty():
		print("PASS profile_director_test: settings, records, challenges, cosmetic gates, progress, and reset integration")
		quit(0)
	else:
		for failure in _failures:
			push_error(failure)
		quit(1)


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append("FAIL profile_director_test: " + message)
