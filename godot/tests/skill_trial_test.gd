extends "res://tests/test_case.gd"

## Skill trials run end to end in the main scene: scripted RiderIntents that
## sail each objective well pass it, lazy ones fail, the best result reaches
## the profile and selection, and leaving restores the player's own start,
## weather and sea.

const DT := 1.0 / 60.0
const PlayerProfileScript := preload("res://core/player_profile.gd")
const TestTemp := preload("res://tests/test_temp.gd")
const GATES := [Vector3(83.69297, 0, 27.193495), Vector3(32.96538, 0, 81.59218), Vector3(-39.951164, 0, 78.40858)]

var _failures: Array[String] = []
var _game: Node
var _player: WindSurfer
var _director: Node


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var started := Time.get_ticks_msec()
	_test_profile_migration()
	_test_session_bests()
	_game = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(_game)
	await process_frame
	_game.profile_director._persistence_enabled = false
	_game.profile_director.profile._autosave = false
	_freeze(_game)
	_player = _game.player
	_player.reads_local_input = false
	_director = _game.activity_director
	var settings := root.get_node("GameSettings")
	var home_spawn: Transform3D = _player.sim.spawn_transform
	var original_sea: int = settings.sea_condition
	var weather_before: Dictionary = _game.weather_director.weather_snapshot()
	var hud: Node = _game.activity_hud
	_expect(hud.find_child("SkillTrialsHeading", true, false) != null and hud.find_child("Activity_trial_pump_to_plane_Solo", true, false) != null, "activity selection lists the Skill trials")

	# Carve gybe: bear away decisively and the board stays on the plane; a
	# slow, lazy carve bleeds speed and drops off it mid-gybe.
	var carve := await _attempt("trial-carve-gybe", func(t: float, intent: RiderIntent): intent.steer = 0.6 if t > 1.0 else 0.0)
	_expect(bool(carve.passed) and str(carve.summary).contains("kn"), "a committed carve gybe passes with its exit speed (%s)" % carve.summary)
	var lazy_carve := await _attempt("trial-carve-gybe", func(t: float, intent: RiderIntent): intent.steer = 0.35 if t > 1.0 else 0.0)
	_expect(not bool(lazy_carve.passed) and str(lazy_carve.summary).contains("Dropped off the plane"), "a slow carve drops off the plane and fails (%s)" % lazy_carve.summary)
	# The next trial's countdown shows none of the carve gybe's best.
	_director.call("_on_solo_requested", "trial-pump-to-plane")
	var countdown_best := (_game.hud.find_child("SkillTrialBest", true, false) as Label).text
	_expect(countdown_best.is_empty(), "a Skill trial's countdown shows no best from another trial (%s)" % countdown_best)
	_director.call("_on_exit_requested")
	_player.set_physics_process(false)

	# Pump onto the plane: full pumps (hold 0.45 s, release, every 0.9 s) plane
	# within the limit; waiting or tapping the button does not. Each pull luffs
	# the board up, so the rider holds the beam reach they start on.
	var hold_reach := func(intent: RiderIntent) -> void:
		var yaw: float = _player.global_basis.get_euler().y
		intent.steer = clampf(-wrapf(PI - yaw, -PI, PI) * 1.5, -1.0, 1.0)
	var pumped := await _attempt("trial-pump-to-plane", func(t: float, intent: RiderIntent):
		hold_reach.call(intent)
		intent.pump = roundi(t / DT) % 54 < 27)
	_expect(bool(pumped.passed), "full pumps plane within the limit (%s)" % pumped.summary)
	var waited := await _attempt("trial-pump-to-plane", func(_t: float, intent: RiderIntent): hold_reach.call(intent))
	_expect(not bool(waited.passed) and str(waited.summary).contains("Time's up"), "waiting in light wind never planes (%s)" % waited.summary)
	var tapped := await _attempt("trial-pump-to-plane", func(t: float, intent: RiderIntent):
		hold_reach.call(intent)
		intent.pump = roundi(t / DT) % 12 < 2)
	_expect(not bool(tapped.passed), "quick taps do not plane (%s)" % tapped.summary)

	# Gust gates: steering at each gate in turn clears three inside the limit.
	var gates := await _attempt("trial-gust-gates", func(_t: float, intent: RiderIntent):
		var target: Vector3 = GATES[mini(int(_game.course_director.next_gate_index), 2)]
		var to := target - _player.global_position
		var forward := -_player.global_basis.z
		var error := Vector3(forward.x, 0.0, forward.z).signed_angle_to(Vector3(to.x, 0.0, to.z).normalized(), Vector3.UP)
		intent.steer = clampf(-error * 3.0, -1.0, 1.0))
	_expect(bool(gates.passed), "steering at each gate clears the gust gates (%s)" % gates.summary)

	# Fly the foil: the trial rides the hydrofoil whatever the player's board.
	# Feet that hold the height fly 15 s straight; stamping the back foot climbs
	# until the wing breaches, and the board crashes back down.
	var steady_feet := func(t: float, intent: RiderIntent) -> void:
		hold_reach.call(intent)
		var foil: Hydrofoil = _player.sim.foil
		var want := -3.0 * (foil.height - Hydrofoil.CRUISE_HEIGHT_M) - 1.6 * foil.rate
		var duty := fmod(t * 22.2, 1.0)
		intent.grab_left = want > 0.0 and duty < absf(want)
		intent.grab_right = want < 0.0 and duty < absf(want)
	var flown := await _attempt("trial-foil-flight", steady_feet)
	_expect(bool(flown.passed), "holding the ride height flies the foil trial (%s)" % flown.summary)
	var stamped := await _attempt("trial-foil-flight", func(_t: float, intent: RiderIntent):
		hold_reach.call(intent)
		intent.grab_left = true)
	_expect(not bool(stamped.passed) and str(stamped.summary).contains("Crashed off the foil"), "lifting the nose until the wing breaches crashes the attempt (%s)" % stamped.summary)
	_expect(_player.kit.equals(settings.kit) and _player.sim.kit.equals(settings.kit), "leaving the foil trial returns the player's own board")

	var profile_director: Node = _game.profile_director
	_expect(profile_director.skill_trial_best("trial-carve-gybe") > 0.0 and profile_director.skill_trial_best("trial-pump-to-plane") > 0.0 and profile_director.skill_trial_best("trial-gust-gates") > 0.0, "each passed trial's best reaches the profile")
	var note := hud.find_child("Activity_trial_pump_to_plane_Note", true, false) as Label
	_expect(note != null and note.text.begins_with("Best"), "selection shows a trial's best")

	# Resetting the board (R) restarts the attempt from the trial's start.
	_director.call("_on_solo_requested", "trial-carve-gybe")
	_director.controller.tick(Time.get_ticks_msec() + 4000)
	for tick in 90:
		await _step(func(_t: float, intent: RiderIntent): intent.reset = tick == 60, tick * DT)
	var speed := Vector2(_player.velocity.x, _player.velocity.z).length()
	_expect(_director.snapshot().phase == "play" and _director.skill_trials.elapsed_seconds < 0.6 and speed > 8.0, "a board reset restarts the trial clock and launch (%.2f s, %.1f m/s)" % [_director.skill_trials.elapsed_seconds, speed])
	_director.call("_on_exit_requested")
	_player.set_physics_process(false)

	# Retry runs the same conditions again; leaving restores the player's own.
	await _attempt("trial-pump-to-plane", func(_t: float, _intent: RiderIntent): pass, false)
	_expect((hud.find_child("ActivityRematch", true, false) as Button).text == "Retry", "trial results offer Retry")
	_director.call("_on_rematch_requested")
	_expect(_director.snapshot().phase == "countdown" and _game.wind_field.sea_override == 0, "Retry restarts the trial in its fixed conditions")
	_director.call("_on_exit_requested")
	_player.set_physics_process(false)
	_expect(_player.sim.spawn_transform == home_spawn, "leaving restores the player's start")
	_expect(_game.wind_field.sea_override == -1 and settings.sea_condition == original_sea, "leaving returns the player's sea setting")
	_expect(_game.weather_director.weather_snapshot() == weather_before, "leaving resumes the player's weather")

	paused = false
	_game.queue_free()
	await process_frame
	if _failures.is_empty():
		print("PASS skill_trial_test: scripted trial runs pass and lazy ones fail, bests persist, settings restored (%.1f s)" % ((Time.get_ticks_msec() - started) / 1000.0))
		quit(0)
	else:
		for failure in _failures:
			push_error(failure)
		quit(1)


## Starts a trial through activity selection and sails it with `script` until
## its result; returns the result and optionally exits to selection.
func _attempt(trial_id: String, script: Callable, exit := true) -> Dictionary:
	_director.call("_on_solo_requested", trial_id)
	_director.controller.tick(Time.get_ticks_msec() + 4000)
	var t := 0.0
	while _director.snapshot().phase == "play" and t < 120.0:
		await _step(script, t)
		t += DT
	var result: Dictionary = _director.snapshot().result
	if exit:
		_director.call("_on_exit_requested")
		# Going offline re-enables the rider's own physics; this test steps it.
		_player.set_physics_process(false)
	return result


func _step(script: Callable, t: float) -> void:
	await physics_frame
	_player.intent.clear()
	script.call(t, _player.intent)
	_game.wind_field._physics_process(DT)
	_game.weather_director._physics_process(DT)
	_player._physics_process(DT)
	_game.course_director._physics_process(DT)
	_director.skill_trials._physics_process(DT)


func _test_profile_migration() -> void:
	var path := TestTemp.path("windfall-trial-profile-%d.json" % OS.get_process_id())
	var legacy := PlayerProfileScript.new("", false).snapshot()
	legacy.records.erase("skill_trial_bests")
	var file := FileAccess.open(path, FileAccess.WRITE)
	file.store_string(JSON.stringify(legacy))
	file.close()
	var profile := PlayerProfileScript.new(path, false)
	_expect(profile.load() and (profile.snapshot().records.skill_trial_bests as Dictionary).is_empty(), "a profile saved before Skill trials loads with no trial bests")
	_expect(profile.observe_skill_trial("trial-pump-to-plane", 8.0, false) and profile.observe_skill_trial("trial-pump-to-plane", 6.0, false) and not profile.observe_skill_trial("trial-pump-to-plane", 7.0, false), "a faster time replaces the best, a slower one does not")
	_expect(profile.observe_skill_trial("trial-carve-gybe", 7.0, true) and not profile.observe_skill_trial("trial-carve-gybe", 6.5, true), "a slower exit speed does not replace the best")
	DirAccess.remove_absolute(path)


func _test_session_bests() -> void:
	var director := preload("res://gameplay/activity_director.gd").new()
	director.controller = preload("res://ui/activity_controller.gd").new()
	for trial_id in ["trial-carve-gybe", "trial-pump-to-plane"]:
		for score in [8.0, 8.0, 7.0, 9.0]:
			director._on_skill_trial_finished({"trial_id": trial_id, "passed": true, "score": score, "summary": "Passed."})
	_expect(director._session_trial_bests == {"trial-carve-gybe": 9.0, "trial-pump-to-plane": 7.0}, "without a profile, each trial retains its own best using its metric")
	director._on_skill_trial_finished({"trial_id": "trial-carve-gybe", "passed": false, "score": 12.0, "summary": "Failed."})
	_expect(director._session_trial_bests["trial-carve-gybe"] == 9.0, "a failed trial never replaces the session best")
	director.free()


func _freeze(node: Node) -> void:
	node.set_process(false)
	node.set_physics_process(false)
	for child in node.get_children():
		_freeze(child)


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append("FAIL skill_trial_test: " + message)
