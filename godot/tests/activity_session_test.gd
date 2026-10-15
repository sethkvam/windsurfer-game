extends "res://tests/test_case.gd"

## Each kind of local activity applies its declared session at the countdown,
## keeps it through a rematch, and returns everything the player chose on exit:
## a course time trial, the Daily Circuit, a Skill trial on a borrowed board
## from its own start, and Freeride, which overrides nothing.

const ActivityCatalogScript := preload("res://gameplay/activity_catalog.gd")
const CourseCatalogScript := preload("res://gameplay/courses/course_catalog.gd")
const DailyCircuitScript := preload("res://gameplay/daily_circuit.gd")
const SkillTrialDirectorScript := preload("res://gameplay/skill_trial_director.gd")

var _failures: Array[String] = []
var _game: Node
var _settings: Node
var _home_spawn: Transform3D
var _own_kit: Kit


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_declarations()
	_game = (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(_game)
	await process_frame
	_game.profile_director._persistence_enabled = false
	_game.profile_director.profile._autosave = false
	_settings = root.get_node("GameSettings")
	_home_spawn = _game.player.sim.spawn_transform
	_own_kit = _game.player.sim.kit.copy()
	for activity_id in ["downwind-slalom", DailyCircuitScript.ACTIVITY_ID, "trial-foil-flight", "freeride"]:
		await _sail_session(activity_id)
	paused = false
	_game.queue_free()
	await process_frame
	if _failures.is_empty():
		print("PASS activity_session_test: declared sessions apply at the countdown, survive a rematch and restore on exit")
		quit(0)
	else:
		for failure in _failures:
			push_error(failure)
		quit(1)


func _test_declarations() -> void:
	var ids: Array[String] = []
	for activity: Dictionary in ActivityCatalogScript.all():
		_expect(str(activity.id) not in ids, "%s is declared once" % activity.id)
		ids.append(str(activity.id))
		if bool(activity.get("lap_records", false)):
			_expect(bool(activity.get("times_course", false)), "%s times the course it records laps on" % activity.id)
	for course in CourseCatalogScript.ALL:
		_expect(bool(ActivityCatalogScript.find(course.id).get("lap_records", false)), "%s is a declared time trial" % course.id)
		_expect(ActivityCatalogScript.session(course.id, "2026-10-15").course == course, "%s times its own course" % course.id)
	for trial: Dictionary in SkillTrialDirectorScript.TRIALS:
		_expect(bool(ActivityCatalogScript.find(str(trial.id)).get("skill_trial", false)), "%s is a declared Skill trial" % trial.id)
	var daily := ActivityCatalogScript.session(DailyCircuitScript.ACTIVITY_ID, "2026-10-15")
	_expect(str(daily.record_id) == DailyCircuitScript.record_id("2026-10-15") and daily.conditions == DailyCircuitScript.conditions("2026-10-15"), "the Daily's session comes from its UTC date")
	_expect(not ActivityCatalogScript.overrides_player(ActivityCatalogScript.session("freeride", "2026-10-15")), "Freeride keeps everything the player chose")


func _sail_session(activity_id: String) -> void:
	var director: Node = _game.activity_director
	var hud: Node = _game.activity_hud
	var session := ActivityCatalogScript.session(activity_id, DailyCircuitScript.today())
	var weather_before: Dictionary = _game.weather_director.weather_snapshot()
	hud.solo_requested.emit(activity_id)
	_expect(director.snapshot().phase == "countdown", "%s starts its countdown" % activity_id)
	_expect_session(activity_id, session, "at the countdown")

	director.controller.tick(Time.get_ticks_msec() + 4000)
	await process_frame
	_expect(director.snapshot().phase == "play", "%s enters play" % activity_id)
	var activity := ActivityCatalogScript.find(activity_id)
	if bool(activity.get("lap_records", false)):
		root.get_node("GameEvents").lap_completed.emit(1, 80.0, 80.0, false)
	elif bool(activity.get("skill_trial", false)):
		director.controller.observe_trial_result(activity_id, false, "Time's up.")
	else:
		hud.finish_requested.emit()
	_expect(director.snapshot().phase == "results", "%s ends in results" % activity_id)

	hud.rematch_requested.emit()
	_expect(director.snapshot().phase == "countdown", "%s rematches through a countdown" % activity_id)
	_expect_session(activity_id, session, "after a rematch")

	hud.exit_requested.emit()
	var course: Node = _game.course_director
	var field: WindField = _game.wind_field
	_expect(director.snapshot().phase == "selection", "leaving %s returns to selection" % activity_id)
	_expect(course.course == CourseCatalogScript.WINDWARD_CIRCUIT and course.course_id == "windward-circuit", "leaving %s returns the Windward Circuit and its record" % activity_id)
	_expect(field.sea_override == -1 and field.shift_pattern == WindField.SHIFT_NONE, "leaving %s returns the player's sea and a steady wind" % activity_id)
	_expect(_game.style_director.time_of_day() == int(_settings.time_of_day), "leaving %s returns the player's light" % activity_id)
	_expect(_game.player.sim.kit.equals(_own_kit), "leaving %s returns the player's own board" % activity_id)
	_expect(_game.player.sim.spawn_transform.is_equal_approx(_home_spawn), "leaving %s returns the home start" % activity_id)
	if not (session.conditions as Dictionary).is_empty():
		_expect(_game.weather_director.weather_snapshot() == weather_before, "leaving %s resumes the player's weather where it paused" % activity_id)


func _expect_session(activity_id: String, session: Dictionary, when: String) -> void:
	var course: Node = _game.course_director
	var field: WindField = _game.wind_field
	var sim: RiderSim = _game.player.sim
	var label := "%s %s" % [activity_id, when]
	var expected_record := str(session.record_id) if not str(session.record_id).is_empty() else (session.course as CourseDefinition).id
	_expect(course.course == session.course and course.course_id == expected_record, "%s times %s under %s (got %s)" % [label, (session.course as CourseDefinition).id, expected_record, course.course_id])
	var conditions: Dictionary = session.conditions
	var sea := int(conditions.get("sea_condition", -1))
	var light := int(conditions.get("time_of_day", _settings.time_of_day))
	_expect(field.sea_override == sea, "%s holds sea %d (got %d)" % [label, sea, field.sea_override])
	_expect(_game.style_director.time_of_day() == light, "%s lights the sea at time of day %d" % [label, light])
	_expect(field.shift_pattern == int(session.shift_pattern), "%s sails shift pattern %d" % [label, int(session.shift_pattern)])
	var board := int(session.board) if int(session.board) >= 0 else _own_kit.board_type
	_expect(sim.kit.board_type == board, "%s rides board %d (got %d)" % [label, board, sim.kit.board_type])
	var spawn: Vector4 = session.spawn
	var start: Vector3 = Vector3(spawn.x, spawn.y, spawn.z) if spawn.is_finite() else (session.course as CourseDefinition).spawn_transform(_home_spawn).origin
	_expect(sim.spawn_transform.origin.is_equal_approx(start), "%s starts at %s (got %s)" % [label, start, sim.spawn_transform.origin])


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append("FAIL activity_session_test: " + message)
