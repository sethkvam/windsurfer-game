extends "res://tests/test_case.gd"

## The Daily Circuit sails the same wind and sea for everyone on a UTC date,
## keeps its best per day apart from the Windward Circuit best, and leaving it
## returns the player's own weather and sea setting.

const DailyCircuitScript := preload("res://gameplay/daily_circuit.gd")
const WeatherDirectorScript := preload("res://world/weather_director.gd")
const PlayerProfileScript := preload("res://core/player_profile.gd")
const DT := 1.0 / 60.0
const SAMPLE_POINTS := [Vector3(0.0, 0.0, 18.0), Vector3(83.7, 0.0, 27.2), Vector3(-74.6, 0.0, -46.6)]

var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_dates()
	_test_same_day_same_wind()
	_test_daily_records()
	await _test_activity_flow()
	if _failures.is_empty():
		print("PASS daily_circuit_test: UTC date seeds, identical wind and sea per day, per-day bests and restored settings")
		quit(0)
	else:
		for failure in _failures:
			push_error(failure)
		quit(1)


func _test_dates() -> void:
	var day_start := int(Time.get_unix_time_from_datetime_string("2026-10-05T00:00:00"))
	_expect(DailyCircuitScript.date_key(day_start) == "2026-10-05" and DailyCircuitScript.date_key(day_start + 86399) == "2026-10-05", "a UTC day keeps one date")
	_expect(DailyCircuitScript.date_key(day_start + 86400) == "2026-10-06", "the date turns over at UTC midnight")
	_expect(DailyCircuitScript.record_id("2026-10-05") == "downwind-slalom@2026-10-05" and DailyCircuitScript.record_id("2026-10-06") == "windward-circuit@2026-10-06", "the daily record is keyed by the day's course and date")
	var courses := {}
	for day in 4:
		courses[DailyCircuitScript.course(DailyCircuitScript.date_key(day_start + day * 86400)).id] = true
	_expect(courses.size() == 2, "the courses take turns as the Daily (%s)" % [courses.keys()])
	_expect(DailyCircuitScript.conditions("2026-10-05") == DailyCircuitScript.conditions("2026-10-05"), "a date always picks the same conditions")
	var seas := {}
	for day in 30:
		var conditions := DailyCircuitScript.conditions(DailyCircuitScript.date_key(day_start + day * 86400))
		seas[conditions.sea_condition] = true
		_expect(int(conditions.sea_condition) in DailyCircuitScript.SEA_CONDITIONS, "the daily sea is never Big Wave Sets")
	_expect(seas.size() == DailyCircuitScript.SEA_CONDITIONS.size(), "a month of dates uses every daily sea (%s)" % [seas.keys()])
	var lights := {}
	for day in 30:
		lights[DailyCircuitScript.conditions(DailyCircuitScript.date_key(day_start + day * 86400)).time_of_day] = true
	_expect(lights.size() == 3 and not lights.has(TimeOfDay.Preset.MIDDAY), "a month of dates sails dawn, golden hour and dusk (%s)" % [lights.keys()])


## Samples wind and water through the same fixed-conditions start the activity
## uses, after unrelated weather has run first.
func _test_same_day_same_wind() -> void:
	var field := WindField.new()
	root.add_child(field)
	var weather := WeatherDirectorScript.new()
	weather.configure(4242, "", false)
	root.add_child(weather)
	weather.bind_runtime(field)
	var first := _sample_day(field, weather, "2026-10-05")
	# Sail the player's own weather for a while, then start the day again.
	weather.stop_fixed_weather()
	field.stop_fixed_conditions()
	for tick in 900:
		field._physics_process(DT)
		weather._physics_process(DT)
	var second := _sample_day(field, weather, "2026-10-05")
	_expect(first.wind == second.wind and first.water == second.water, "the same date samples identical wind and water")
	_expect(field.waves.sea_condition == int(DailyCircuitScript.conditions("2026-10-05").sea_condition), "the daily sea is in place")
	var other := _sample_day(field, weather, "2026-10-06")
	_expect(first.wind != other.wind, "another date samples different wind")
	weather.stop_fixed_weather()
	field.stop_fixed_conditions()
	weather.queue_free()
	field.queue_free()


func _sample_day(field: WindField, weather: Node, date: String) -> Dictionary:
	var conditions := DailyCircuitScript.conditions(date)
	weather.start_fixed_weather(int(conditions.weather_seed), float(conditions.weather_start_seconds), conditions.weather)
	field.start_fixed_conditions(weather.weather_snapshot(), int(conditions.sea_condition))
	var wind := PackedVector3Array()
	var water := PackedFloat64Array()
	# Two minutes covers a lap's worth of weather updates and gust cycles.
	for tick in 7200:
		field._physics_process(DT)
		weather._physics_process(DT)
		if tick % 120 == 0:
			for point in SAMPLE_POINTS:
				wind.append(field.sample_at(point, field.simulation_time_seconds).velocity)
				water.append(float(field.waves.sample_at(point, field.simulation_time_seconds).height))
	return {"wind": wind, "water": water}


func _test_daily_records() -> void:
	var profile := PlayerProfileScript.new("", false)
	profile.observe_lap("windward-circuit", 70.0)
	for day in range(1, 10):
		profile.observe_lap("windward-circuit@2026-10-%02d" % day, 90.0 - day)
	var bests: Dictionary = profile.snapshot().records.course_best_seconds
	_expect(is_equal_approx(float(bests["windward-circuit"]), 70.0), "daily laps leave the Windward Circuit best alone")
	_expect(bests.size() == 1 + PlayerProfileScript.DAILY_RECORDS_KEPT, "only the most recent %d days are kept (%d records)" % [PlayerProfileScript.DAILY_RECORDS_KEPT, bests.size()])
	_expect(not bests.has("windward-circuit@2026-10-02") and bests.has("windward-circuit@2026-10-03") and bests.has("windward-circuit@2026-10-09"), "the oldest days are dropped first")


func _test_activity_flow() -> void:
	var game := (load("res://main.tscn") as PackedScene).instantiate()
	root.add_child(game)
	await process_frame
	game.profile_director._persistence_enabled = false
	game.profile_director.profile._autosave = false
	var director: Node = game.activity_director
	var course: Node = game.course_director
	var field: WindField = game.wind_field
	var settings := root.get_node("GameSettings")
	var events := root.get_node("GameEvents")
	var original_sea: int = settings.sea_condition
	game.profile_director.profile.observe_lap("windward-circuit", 70.0)
	game.profile_director._restore_course_best()
	var today := DailyCircuitScript.today()
	var daily_button := game.activity_hud.find_child("Activity_windward_circuit_Daily", true, false) as Button
	_expect(daily_button != null and daily_button.text.contains(DailyCircuitScript.course(today).title), "the Windward Circuit card offers today's Daily on today's course")
	var weather_before: Dictionary = game.weather_director.weather_snapshot()

	var now_ms := Time.get_ticks_msec()
	daily_button.pressed.emit()
	var conditions := DailyCircuitScript.conditions(today)
	_expect(director.snapshot().phase == "countdown" and str(director.snapshot().selected_activity_id) == "daily-circuit", "the Daily button starts the Daily Circuit")
	_expect(course.course_id == DailyCircuitScript.record_id(today) and is_zero_approx(course.best_seconds), "the daily times against today's record, not the Windward best")
	_expect(field.sea_override == int(conditions.sea_condition), "the daily holds today's sea")
	_expect(course.course == DailyCircuitScript.course(today) and game.world.course == course.course, "the daily times and shows today's course")
	_expect(field.shift_pattern == int(conditions.shift_pattern) and is_equal_approx(field.shift_start_time, field.simulation_time_seconds), "the daily's wind shifts start with its countdown")
	_expect(daily_button.text.contains(WindField.shift_pattern_title(int(conditions.shift_pattern))), "the Daily button names today's shifts (%s)" % daily_button.text)
	var sun := game.world.get_node("WarmSun") as DirectionalLight3D
	var daily_light := TimeOfDay.sun_rotation_degrees(int(conditions.time_of_day))
	_expect(game.style_director.time_of_day() == int(conditions.time_of_day) and sun.rotation_degrees.is_equal_approx(daily_light), "the daily lights the sea at today's time of day")
	director.controller.tick(now_ms + 4000)
	await process_frame
	_expect(bool(course.activity_enabled) and (game.hud.find_child("CourseTitle", true, false) as Label).text.begins_with("DAILY CIRCUIT"), "the daily runs the course under its own title")
	events.lap_completed.emit(1, 80.0, 80.0, true)
	var bests: Dictionary = game.profile_director.snapshot().records.course_best_seconds
	_expect(is_equal_approx(float(bests.get(DailyCircuitScript.record_id(today), 0.0)), 80.0) and is_equal_approx(float(bests["windward-circuit"]), 70.0), "the daily best is stored apart from the Windward best")
	_expect(str(director.snapshot().result.summary).contains("today"), "results speak of today's best")
	director.call("_on_exit_requested")
	_expect(course.course_id == "windward-circuit" and is_equal_approx(course.best_seconds, 70.0), "leaving restores the Windward record and best")
	_expect(field.sea_override == -1 and settings.sea_condition == original_sea, "leaving returns the player's sea setting")
	_expect(field.shift_pattern == WindField.SHIFT_NONE, "leaving returns a steady wind direction")
	_expect(game.weather_director.weather_snapshot() == weather_before, "leaving resumes the player's weather where it paused")
	_expect(game.style_director.time_of_day() == int(settings.time_of_day) and sun.rotation_degrees.is_equal_approx(TimeOfDay.sun_rotation_degrees(settings.time_of_day)), "leaving returns the player's own time of day")
	var note := game.activity_hud.find_child("Activity_daily_circuit_Note", true, false) as Label
	_expect(note != null and note.visible and note.text.contains("01:20.00"), "selection shows today's daily best")
	paused = false
	game.queue_free()
	await process_frame


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append("FAIL daily_circuit_test: " + message)
