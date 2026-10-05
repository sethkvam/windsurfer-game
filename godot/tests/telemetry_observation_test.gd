extends "res://tests/test_case.gd"

const GameEventsScript := preload("res://core/game_events.gd")
const KNOTS_PER_MPS := 1.943844

var _failures := 0
var _emitted_packets: Array[Dictionary] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var events := GameEventsScript.new()
	root.add_child(events)
	events.telemetry_updated.connect(_on_telemetry)

	var source := {
		"board_speed_mps": 10.0,
		"wind_velocity": Vector3(12.0, 0.0, 0.0),
		"wind_speed": 12.0,
		"base_wind_velocity": Vector3(9.0, 0.0, 0.0),
		"base_wind_speed_mps": 9.0,
		"apparent_wind_velocity": Vector3(14.0, 0.0, 0.0),
		"apparent_wind_speed": 14.0,
		"heading_degrees": 0.0,
		"planing_ratio": 0.75,
		"trim": 0.62,
		"sail_drive_n": 840.0,
		"heel_deg": 13.0,
		"gust_strength": 0.4,
		# Conflicting presentation units prove that GameEvents derives them from SI.
		"speed_knots": 999.0,
		"true_wind_knots": 999.0,
		"base_wind_knots": 999.0,
		"apparent_wind_knots": 999.0,
	}
	var observation := events.publish_telemetry(source)

	_expect(_emitted_packets.size() == 1, "publishing canonicalizes and emits exactly one observation")
	_expect(observation.get("schema_version") == 1, "observation declares schema version 1")
	_expect(is_equal_approx(float(observation.speed_mps), 10.0), "legacy board speed normalizes to speed_mps")
	_expect(is_equal_approx(float(observation.speed_knots), 10.0 * KNOTS_PER_MPS), "speed_knots derives from canonical metres per second")
	_expect(Vector3(observation.true_wind_vector).is_equal_approx(Vector3(12.0, 0.0, 0.0)), "legacy wind vector normalizes to true_wind_vector")
	_expect(is_equal_approx(float(observation.true_wind_mps), 12.0), "legacy wind speed normalizes to true_wind_mps")
	_expect(is_equal_approx(float(observation.true_wind_knots), 12.0 * KNOTS_PER_MPS), "true_wind_knots derives from true_wind_mps")
	_expect(Vector3(observation.base_wind_vector).is_equal_approx(Vector3(9.0, 0.0, 0.0)), "legacy base wind vector normalizes")
	_expect(is_equal_approx(float(observation.base_wind_mps), 9.0), "legacy base wind speed normalizes")
	_expect(is_equal_approx(float(observation.base_wind_knots), 9.0 * KNOTS_PER_MPS), "base_wind_knots derives from base_wind_mps")
	_expect(Vector3(observation.apparent_wind_vector).is_equal_approx(Vector3(14.0, 0.0, 0.0)), "legacy apparent wind vector normalizes")
	_expect(is_equal_approx(float(observation.apparent_wind_mps), 14.0), "legacy apparent wind speed normalizes")
	_expect(is_equal_approx(float(observation.apparent_wind_knots), 14.0 * KNOTS_PER_MPS), "apparent_wind_knots derives from canonical metres per second")
	_expect(is_equal_approx(float(observation.heading_degrees), 0.0), "heading_degrees normalizes to the canonical heading")
	_expect(is_equal_approx(float(observation.planing_factor), 0.75), "legacy planing ratio normalizes")
	_expect(is_equal_approx(float(observation.sail_trim), 0.62), "legacy trim normalizes")
	_expect(is_equal_approx(float(observation.drive_force_n), 840.0), "legacy sail drive normalizes")
	_expect(is_equal_approx(float(observation.heel_degrees), 13.0), "legacy heel normalizes")
	_expect(is_equal_approx(float(observation.gust_factor), 0.4), "legacy gust strength normalizes")
	_expect(observation.point_of_sail == "beam reach", "point of sail derives from heading and true wind")
	_expect(is_equal_approx(float(observation.weather_activity), 0.5), "weather activity derives from board speed")
	_expect(not bool(observation.stalled) and not bool(observation.airborne) and not bool(observation.grinding), "missing boolean diagnostics default to false")
	_expect(is_equal_approx(float(observation.dynamic_pressure_pa), 0.0), "missing numeric diagnostics default to zero")
	_expect(String(observation.tack).is_empty() and String(observation.maneuver).is_empty(), "missing string diagnostics default to empty")
	_expect(not observation.has("board_speed_mps") and not observation.has("wind_speed"), "legacy aliases are not re-emitted")

	source.board_speed_mps = 99.0
	source.wind_velocity = Vector3.ZERO
	_expect(is_equal_approx(float(observation.speed_mps), 10.0) and Vector3(observation.true_wind_vector).is_equal_approx(Vector3(12.0, 0.0, 0.0)), "source mutation cannot change the returned observation")
	_expect(is_equal_approx(float(_emitted_packets[0].speed_mps), 10.0), "source mutation cannot change the emitted observation")

	observation.speed_mps = 77.0
	_expect(is_equal_approx(float(_emitted_packets[0].speed_mps), 10.0), "the returned observation is detached from the emitted observation")
	_emitted_packets[0].true_wind_mps = 66.0
	_expect(is_equal_approx(float(observation.true_wind_mps), 12.0), "the emitted observation is detached from the returned observation")

	events.queue_free()
	await process_frame
	if _failures == 0:
		print("PASS telemetry_observation_test: canonical schema, units, derivations, defaults, and detached observations")
	quit(_failures)


func _on_telemetry(data: Dictionary) -> void:
	_emitted_packets.append(data)


func _expect(condition: bool, message: String) -> void:
	if condition:
		print("  ok: ", message)
	else:
		_failures += 1
		push_error("FAIL telemetry_observation_test: " + message)
