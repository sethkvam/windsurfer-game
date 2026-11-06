extends "res://tests/test_case.gd"

## Wind shifts: slow back-and-forth swings of the wind's direction on courses,
## shown on the compass as lifts and headers, with a pattern per Daily.

const WeatherContractScript := preload("res://world/weather_contract.gd")
const DailyCircuitScript := preload("res://gameplay/daily_circuit.gd")
const WindCompassScript := preload("res://ui/wind_compass.gd")

const T0 := 200.0

var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_shifts_swing_the_wind_smoothly()
	_test_weather_updates_keep_the_shift_bounded()
	_test_host_shares_the_shifts()
	_test_leaving_a_host_keeps_the_wind_moving()
	_test_compass_reads_lifts_and_headers()
	_test_daily_picks_a_pattern()
	if _failures.is_empty():
		print("PASS wind_shift_test: smooth bounded shifts, veer sign, host sync, lifts and headers on both tacks, a pattern per Daily")
		quit(0)
	else:
		for failure in _failures:
			push_error(failure)
		quit(1)


func _test_shifts_swing_the_wind_smoothly() -> void:
	var field := _field()
	var point := Vector3(10.0, 1.0, -4.0)
	# Weather transitions have long settled by T0.
	var steady := _from_bearing(field.sample_at(point, T0))
	field.set_shift_pattern(WindField.SHIFT_OSCILLATING, T0)
	_expect(absf(angle_difference(deg_to_rad(steady), deg_to_rad(_from_bearing(field.sample_at(point, T0))))) < 1e-4, "a pattern starts on the steady wind")
	var largest := 0.0
	var largest_step := 0.0
	var previous := steady
	var time := T0
	while time < T0 + 240.0:
		time += 1.0 / 60.0
		var sample := field.sample_at(point, time)
		var bearing := _from_bearing(sample)
		var offset := rad_to_deg(angle_difference(deg_to_rad(steady), deg_to_rad(bearing)))
		largest = maxf(largest, absf(offset))
		largest_step = maxf(largest_step, absf(rad_to_deg(angle_difference(deg_to_rad(previous), deg_to_rad(bearing)))))
		previous = bearing
		_expect(absf(offset - sample.shift_degrees) < 0.01, "an oscillation's shift is its whole offset (%.2f vs %.2f)" % [offset, sample.shift_degrees])
	_expect(largest > 10.0 and largest <= 14.01, "the oscillating pattern swings about ±11–14° (%.1f°)" % largest)
	_expect(largest_step < 0.04, "the wind turns slowly, about 2°/s at most (%.3f° per tick)" % largest_step)
	# Positive shifts veer: at a quarter period the 80 s swing is at its peak.
	var veered := field.sample_at(point, T0 + 20.0)
	_expect(veered.shift_degrees > 8.0 and rad_to_deg(angle_difference(deg_to_rad(steady), deg_to_rad(_from_bearing(veered)))) > 8.0, "a positive shift veers the wind clockwise")
	field.set_shift_pattern(WindField.SHIFT_NONE)
	_expect(is_zero_approx(field.sample_at(point, T0 + 100.0).shift_degrees), "the steady pattern holds the direction")
	# A persistent pattern moves the mean line too, but reports only the swing.
	field.set_shift_pattern(5, T0)
	var backed := field.sample_at(point, T0 + 400.0)
	var full := rad_to_deg(angle_difference(deg_to_rad(steady), deg_to_rad(_from_bearing(backed))))
	_expect(absf(full - (-18.0 + backed.shift_degrees)) < 0.05, "a backing pattern shifts the mean 18° left and swings about it (%.1f°)" % full)
	field.free()


## The weather director republishes every 0.25 s and the simulated weather's
## wind speed always drifts, so each update starts a new transition. The
## shift must still be the wind's whole offset, not added again per update.
func _test_weather_updates_keep_the_shift_bounded() -> void:
	var field := _field()
	var point := Vector3(10.0, 1.0, -4.0)
	var steady := _from_bearing(field.sample_at(point, T0))
	field.set_shift_pattern(WindField.SHIFT_OSCILLATING, T0)
	var worst := 0.0
	var time := T0
	var update := 0
	while time < T0 + 120.0:
		time += 0.25
		update += 1
		field.simulation_time_seconds = time
		field.set_weather(WeatherContractScript.sanitize_weather({
			"wind_mps": 12.0 + 0.01 * float(update % 7),
			"wind_from_degrees": 300.0,
			"gust_delta_mps": 0.0,
			"turbulence_mps": 0.0,
			"direction_variation_degrees": 0.0,
		}))
		var sample := field.sample_at(point, time)
		var offset := rad_to_deg(angle_difference(deg_to_rad(steady), deg_to_rad(_from_bearing(sample))))
		worst = maxf(worst, absf(offset - sample.shift_degrees))
	_expect(worst < 0.05, "weather updates leave the shift as the whole offset (worst gap %.2f°)" % worst)
	field.free()


## A client that sailed alone for a long time joins a host whose clock is
## behind its own. Back offline, its own weather must take over from the
## host's clock, not from its old, later one.
func _test_leaving_a_host_keeps_the_wind_moving() -> void:
	var client := _field()
	var point := Vector3(0.0, 1.0, 0.0)
	client.sample_at(point, 1800.0)
	var host := WindField.new()
	host.simulation_time_seconds = 300.0
	host.set_weather(WeatherContractScript.sanitize_weather({"wind_mps": 20.0, "wind_from_degrees": 0.0}))
	_expect(client.apply_host_state(host.host_state()), "the client adopts the host's state")
	client.simulation_time_seconds = 900.0
	client.sample_at(point, 900.0)
	client.stop_following_host()
	client.set_weather(WeatherContractScript.sanitize_weather({
		"wind_mps": 8.0,
		"wind_from_degrees": 270.0,
		"gust_delta_mps": 0.0,
		"turbulence_mps": 0.0,
		"direction_variation_degrees": 0.0,
	}))
	var speed := client.sample_at(point, 930.0).base_velocity.length()
	_expect(absf(speed - 8.0) < 0.5, "back offline the client's own wind takes over within seconds (%.2f m/s)" % speed)
	host.free()
	client.free()


func _test_host_shares_the_shifts() -> void:
	var host := _field()
	host.simulation_time_seconds = 50.0
	host.set_shift_pattern(3)
	var client := _field()
	_expect(client.apply_host_state(host.host_state()), "a client adopts the host's state")
	_expect(client.shift_pattern == 3 and is_equal_approx(client.shift_start_time, 50.0), "the client follows the host's shift pattern and its start")
	var point := Vector3(-30.0, 1.0, 12.0)
	_expect(client.sample_at(point, 95.0).velocity.is_equal_approx(host.sample_at(point, 95.0).velocity), "host and client sample the same shifted wind")
	client.set_shift_pattern(WindField.SHIFT_NONE)
	_expect(client.shift_pattern == 3, "a client cannot change the host's shifts")
	host.free()
	client.free()


func _test_compass_reads_lifts_and_headers() -> void:
	var compass: WindCompass = WindCompassScript.new()
	root.add_child(compass)
	# Wind from the north travels +z. A rider close-hauled on starboard tack
	# (wind over the right side) heads 45° left of it: north-west.
	var wind := Vector3(0.0, 0.0, 10.0)
	var starboard := _heading_toward(Vector2(-1.0, -1.0))
	var port := _heading_toward(Vector2(1.0, -1.0))
	# A 10° veer: the wind now comes from 010°, further round to starboard,
	# so it moves aft for starboard tack and toward the bow for port.
	var veered := wind.rotated(Vector3.UP, -deg_to_rad(10.0))
	compass.set_wind(veered, veered, port)
	compass.set_shift(10.0, true)
	_expect(absf(compass.lift_degrees() + 10.0) < 0.1, "a veer heads port tack (%.1f)" % compass.lift_degrees())
	_expect(compass.shift_advice().begins_with("HEADED 10°") and compass.shift_advice().ends_with("TACK"), "headed upwind, the compass says tack (%s)" % compass.shift_advice())
	compass.set_wind(veered, veered, starboard)
	_expect(absf(compass.lift_degrees() - 10.0) < 0.1, "the same veer lifts starboard tack (%.1f)" % compass.lift_degrees())
	_expect(compass.shift_advice().ends_with("HOLD"), "lifted upwind, the compass says hold (%s)" % compass.shift_advice())
	# Running on starboard toward the south-south-west, the veer moves the
	# wind aft: gybe on the lift.
	compass.set_wind(veered, veered, _heading_toward(Vector2(-0.5, 1.0)))
	_expect(compass.lift_degrees() > 9.0 and compass.shift_advice().ends_with("GYBE"), "lifted downwind, the compass says gybe (%s)" % compass.shift_advice())
	compass.set_shift(10.0, false)
	_expect(compass.shift_advice().is_empty(), "a steady wind shows no shift advice")
	compass.queue_free()


func _test_daily_picks_a_pattern() -> void:
	var patterns := {}
	var day_start := int(Time.get_unix_time_from_datetime_string("2026-10-01T00:00:00Z"))
	for day in range(30):
		var conditions := DailyCircuitScript.conditions(DailyCircuitScript.date_key(day_start + day * 86400))
		var pattern := int(conditions.shift_pattern)
		_expect(pattern > WindField.SHIFT_NONE and pattern < WindField.SHIFT_PATTERNS.size(), "every Daily has shifts")
		patterns[pattern] = true
	_expect(patterns.size() >= 4, "a month of Dailies uses most patterns (%s)" % [patterns.keys()])


func _field() -> WindField:
	var field := WindField.new()
	field.set_weather(WeatherContractScript.sanitize_weather({
		"wind_mps": 12.0,
		"wind_from_degrees": 300.0,
		"gust_delta_mps": 0.0,
		"turbulence_mps": 0.0,
		"direction_variation_degrees": 0.0,
	}))
	return field


## Compass bearing the base wind comes from, in degrees.
func _from_bearing(sample: WindSample) -> float:
	var source := -sample.base_velocity
	return rad_to_deg(atan2(source.x, -source.z))


## The board yaw (Godot rotation.y) that points the bow along a map direction.
func _heading_toward(direction: Vector2) -> float:
	return atan2(-direction.x, -direction.y)


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append(message)
