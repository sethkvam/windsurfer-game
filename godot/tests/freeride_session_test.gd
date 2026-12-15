extends "res://tests/test_case.gd"

## A Freeride session keeps distance, top speed, longest plane and session time
## from telemetry, leaving out paused time, Recovery and the R reset's jump.
## The profile keeps the bests (older profiles load them at zero), the results
## screen shows all four figures, and the focused HUD shows distance and time.

const TestTemp := preload("res://tests/test_temp.gd")
const FreerideSessionScript := preload("res://gameplay/freeride_session.gd")
const PlayerProfileScript := preload("res://core/player_profile.gd")
const PauseScript := preload("res://core/pause.gd")

var _failures: Array[String] = []
var _save_path := TestTemp.path("windfall-freeride-profile-%d.json") % OS.get_process_id()


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_scripted_session()
	_test_profile_bests()
	await _test_runtime_session()
	_cleanup()
	if _failures.is_empty():
		print("PASS freeride_session_test: session figures skip pauses, Recovery and resets; bests persist; results and HUD show them")
		quit(0)
	else:
		for failure in _failures:
			push_error(failure)
		quit(1)


# Scripted telemetry through a pause, a wipeout and an R reset.
func _test_scripted_session() -> void:
	var session := FreerideSessionScript.new()
	session.reset()
	# 10 s sailing off the plane at 5 m/s: 50 m.
	session.observe_telemetry(_sample(5.0, 0.2))
	_advance(session, 10.0)
	# 4 s on the plane at 10 m/s, then a jump that holds the plane for 1 s: 50 m.
	session.observe_telemetry(_sample(10.0, 0.8))
	_advance(session, 4.0)
	session.observe_telemetry(_sample(10.0, 0.0, {"airborne": true}))
	_advance(session, 1.0)
	# A long pause counts for nothing and does not break the run on the plane.
	session.advance(30.0, true)
	session.observe_telemetry(_sample(10.0, 0.5))
	_advance(session, 2.0)
	_expect(is_equal_approx(session.longest_plane_seconds, 7.0), "a jump and a pause leave the run on the plane unbroken (%.2f s)" % session.longest_plane_seconds)
	# A wipeout: the catapult's speed and the whole Recovery count for nothing.
	session.observe_telemetry(_sample(15.0, 0.9, {"wiped_out": true, "recovery_phase": "catapult"}))
	_advance(session, 3.0)
	session.observe_telemetry(_sample(1.0, 0.0, {"wiped_out": true, "recovery_phase": "treading"}))
	_advance(session, 4.0)
	session.observe_telemetry(_sample(0.5, 0.0, {"recovery_phase": "climbing"}))
	_advance(session, 2.0)
	# Back aboard: 2 s at 3 m/s, then 3 s on the plane at 12 m/s: 42 m.
	session.observe_telemetry(_sample(3.0, 0.1, {"recovery_phase": "riding"}))
	_advance(session, 2.0)
	session.observe_telemetry(_sample(12.0, 0.9))
	_advance(session, 3.0)
	# R: the jump back to the start adds nothing and ends the run on the
	# plane. The clock runs on, with no speed until the next observation.
	session.observe_reset()
	_advance(session, 1.0)
	session.observe_telemetry(_sample(8.0, 0.9))
	_advance(session, 2.0)

	_expect(is_equal_approx(session.distance_m, 50.0 + 50.0 + 20.0 + 42.0 + 16.0), "distance covers only riding time (%.2f m)" % session.distance_m)
	_expect(is_equal_approx(session.top_speed_mps, 12.0), "top speed leaves out the catapult (%.2f m/s)" % session.top_speed_mps)
	_expect(is_equal_approx(session.longest_plane_seconds, 7.0), "the longest plane is the unbroken first run (%.2f s)" % session.longest_plane_seconds)
	_expect(is_equal_approx(session.session_seconds, 10.0 + 5.0 + 2.0 + 2.0 + 3.0 + 1.0 + 2.0), "session time leaves out the pause and Recovery (%.2f s)" % session.session_seconds)
	var summary := session.summary()
	_expect(summary.keys().size() == 4 and is_equal_approx(float(summary.distance_m), session.distance_m), "the summary carries the four figures")
	session.reset()
	_expect(session.distance_m == 0.0 and session.top_speed_mps == 0.0 and session.longest_plane_seconds == 0.0 and session.session_seconds == 0.0, "a new session starts at zero")


func _test_profile_bests() -> void:
	_cleanup()
	# A profile saved before these records existed.
	var legacy := {
		"schema_version": PlayerProfileScript.SCHEMA_VERSION,
		"records": {"course_best_seconds": {"windward-circuit": 70.0}, "freestyle_high_score": 900},
	}
	var file := FileAccess.open(_save_path, FileAccess.WRITE)
	file.store_string(JSON.stringify(legacy))
	file.close()
	var store = PlayerProfileScript.new(_save_path, false)
	_expect(store.load(), "a profile from before Freeride bests loads")
	var records: Dictionary = store.snapshot().records
	_expect(float(records.freeride_top_speed_mps) == 0.0 and float(records.freeride_longest_plane_seconds) == 0.0, "an older profile loads with Freeride bests at zero")
	_expect(int(records.freestyle_high_score) == 900 and not FileAccess.file_exists(store.rejected_path()), "the older profile keeps its other records and is not set aside")

	var first: Dictionary = store.observe_freeride_session(9.0, 12.0)
	_expect(bool(first.top_speed) and bool(first.longest_plane), "a first session sets both bests")
	var slower: Dictionary = store.observe_freeride_session(8.0, 20.0)
	_expect(not bool(slower.top_speed) and bool(slower.longest_plane), "only the figure that improved is a new best")
	var invalid: Dictionary = store.observe_freeride_session(NAN, -1.0)
	_expect(not bool(invalid.top_speed) and not bool(invalid.longest_plane), "invalid figures are never bests")
	_expect(store.save(), "the profile saves")
	var reloaded = PlayerProfileScript.new(_save_path, false)
	reloaded.load()
	records = reloaded.snapshot().records
	_expect(is_equal_approx(float(records.freeride_top_speed_mps), 9.0) and is_equal_approx(float(records.freeride_longest_plane_seconds), 20.0), "Freeride bests survive a save and load")


# The running game: the HUD line in play, pauses held off the clock, and the
# results and progress screens after End session.
func _test_runtime_session() -> void:
	var game := (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(game)
	await process_frame
	game.profile_director._persistence_enabled = false
	game.profile_director.profile._autosave = false
	game.profile_director.profile.reset()
	var director: Node = game.activity_director
	director.call("_on_solo_requested", "freeride")
	director.controller.tick(Time.get_ticks_msec() + 4000)
	for frame in 20:
		await process_frame
	_expect(director.snapshot().phase == "play" and director.freeride_session.session_seconds > 0.0, "a Freeride session's clock runs in play")
	var session_row := game.hud.find_child("TelemetrySession", true, false) as Control
	_expect(session_row != null and session_row.is_visible_in_tree(), "the focused HUD shows the session line in Freeride")
	var session_value := session_row.get_child(1) as Label if session_row != null else null
	_expect(session_value != null and session_value.text.contains(" km") and session_value.text.contains(":"), "the session line shows kilometres and a clock")

	PauseScript.hold_for(director, PauseScript.SETTINGS)
	var held_at: float = director.freeride_session.session_seconds
	for frame in 10:
		await process_frame
	_expect(is_equal_approx(director.freeride_session.session_seconds, held_at), "paused time stays off the session clock")
	PauseScript.release_for(director, PauseScript.SETTINGS)
	await process_frame

	# Make sure the session has a best to call out.
	root.get_node("GameEvents").publish_telemetry({"speed_mps": 11.0, "planing_factor": 0.9})
	await process_frame
	(game.activity_hud.find_child("ActivityPlayFinish", true, false) as Button).pressed.emit()
	var result: Dictionary = director.snapshot().result
	_expect(director.snapshot().phase == "results" and (result.get("stats", []) as Array).size() == 4, "End session shows the four figures")
	var stats := game.activity_hud.find_child("ActivityResultsStats", true, false) as Label
	_expect(stats != null and stats.is_visible_in_tree(), "the results screen shows the session figures")
	if stats != null:
		for part in ["Distance", " km", "Top speed", " kn", "Longest plane", "Session time", "NEW BEST!"]:
			_expect(stats.text.contains(part), "the results show '%s'" % part)
	_expect(not session_row.is_visible_in_tree(), "the session line leaves the HUD with play")
	var records: Dictionary = game.profile_director.snapshot().records
	_expect(float(records.freeride_top_speed_mps) >= 11.0, "End session saves the top speed best")

	game.profile_director.show_progress()
	var bests := game.profile_hud.find_child("FreerideBests", true, false) as Label
	_expect(bests != null and bests.text.contains("Top speed") and bests.text.contains(" kn") and bests.text.contains("Longest plane"), "the progress screen lists both Freeride bests")
	game.profile_hud.call("_on_close_pressed")
	director.call("_on_exit_requested")
	paused = false
	game.queue_free()
	await process_frame


func _sample(speed_mps: float, planing_factor: float, extra: Dictionary = {}) -> Dictionary:
	var sample := {"speed_mps": speed_mps, "planing_factor": planing_factor, "airborne": false, "wiped_out": false, "recovery_phase": "riding"}
	sample.merge(extra, true)
	return sample


# Advances in quarter-second frames, as the game would.
func _advance(session: RefCounted, seconds: float) -> void:
	for step in roundi(seconds * 4.0):
		session.advance(0.25)


func _cleanup() -> void:
	for path in [_save_path, _save_path + ".tmp", _save_path + ".bak", _save_path + ".rejected"]:
		if FileAccess.file_exists(path):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(path))


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append("FAIL freeride_session_test: " + message)
