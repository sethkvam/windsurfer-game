extends "res://tests/test_case.gd"

const WeatherContractScript := preload("res://world/weather_contract.gd")
const SailingDynamicsScript := preload("res://physics/sailing_dynamics.gd")
const FIXED_DELTA := 1.0 / 60.0
const SETTLED_TIME := 60.0
const LOADED_SAIL_CHORD := Vector3(-0.9659258, 0.0, -0.2588190)
const EASED_SAIL_CHORD := Vector3.LEFT

var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_weather_changes_sail_load()
	_test_easing_reduces_overload()
	_test_fixed_step_determinism()
	_test_weather_change_has_no_force_impulse()

	if _failures.is_empty():
		print("PASS weather_sailing_integration_test: weather drives the complete deterministic sailing step")
		quit(0)
	else:
		for failure in _failures:
			push_error(failure)
		quit(1)


func _test_weather_changes_sail_load() -> void:
	var light := _evaluate_weather(_weather(7.0, 270.0), LOADED_SAIL_CHORD)
	var strong := _evaluate_weather(_weather(18.0, 270.0), LOADED_SAIL_CHORD)
	_expect(strong.sail_force_n > light.sail_force_n * 2.5, "stronger sustained wind must materially raise sail force")
	_expect(absf(strong.sail_heel_moment_nm) > absf(light.sail_heel_moment_nm) * 2.5, "stronger sustained wind must materially raise heel load")

	var westward := _evaluate_weather(_weather(18.0, 90.0), LOADED_SAIL_CHORD)
	var force_direction_changed := strong.sail_force.normalized().dot(westward.sail_force.normalized()) < 0.75
	_expect(signf(strong.lateral_sail_force_n) != signf(westward.lateral_sail_force_n) or force_direction_changed, "opposite weather bearings must change lateral load sign or sail-force direction")


func _test_easing_reduces_overload() -> void:
	var weather := _weather(22.0, 270.0)
	var loaded := _evaluate_weather(weather, LOADED_SAIL_CHORD)
	var eased := _evaluate_weather(weather, EASED_SAIL_CHORD)
	_expect(eased.sail_force_n < loaded.sail_force_n * 0.5, "easing the sail must unload the rig")
	_expect(eased.overload_ratio < loaded.overload_ratio, "easing the sail must reduce rider overload")


func _test_fixed_step_determinism() -> void:
	var first := _run_fixed_step_scenario()
	var second := _run_fixed_step_scenario()
	_expect(Vector3(first.velocity).is_equal_approx(Vector3(second.velocity)), "identical fixed-step weather runs must end at the same velocity")
	_expect(is_equal_approx(float(first.heel_angle_rad), float(second.heel_angle_rad)), "identical fixed-step weather runs must end at the same heel")
	_expect(is_equal_approx(float(first.roll_rate_rps), float(second.roll_rate_rps)), "identical fixed-step weather runs must end at the same roll rate")
	_expect(is_equal_approx(float(first.yaw_rate_rps), float(second.yaw_rate_rps)), "identical fixed-step weather runs must end at the same yaw rate")
	_expect(Vector3(first.board_forward).is_equal_approx(Vector3(second.board_forward)), "identical fixed-step weather runs must end at the same heading")
	_expect(is_equal_approx(float(first.load_checksum), float(second.load_checksum)), "identical fixed-step weather runs must produce the same load history")
	_expect(Vector3(first.velocity).length() > 0.1, "weather scenario must carry the returned horizontal velocity")
	_expect(absf(float(first.total_yaw_delta)) > 0.0001, "weather scenario must carry returned yaw transitions")


func _test_weather_change_has_no_force_impulse() -> void:
	var field := WindField.new()
	var point := Vector3(6.0, 1.0, -3.0)
	field.set_weather(_weather(9.0, 270.0))
	var before_wind := field.sample_at(point, SETTLED_TIME)
	var before := _step_sample(before_wind, _step_input())

	field.set_weather(_weather(24.0, 270.0))
	var immediate_wind := field.sample_at(point, SETTLED_TIME)
	var immediate := _step_sample(immediate_wind, _step_input())
	_expect(before_wind.velocity.is_equal_approx(immediate_wind.velocity), "a weather update must not jump true wind at its application time")
	_expect(before.effective_true_wind.is_equal_approx(immediate.effective_true_wind), "resolved true wind must not jump at weather application time")
	_expect(is_equal_approx(before.sail_force_n, immediate.sail_force_n), "a weather update must not create an instantaneous sail-force impulse")
	_expect(before.horizontal_velocity.is_equal_approx(immediate.horizontal_velocity), "a weather update must not create an instantaneous velocity impulse")

	var next_wind := field.sample_at(point, SETTLED_TIME + FIXED_DELTA)
	var next := _step_sample(next_wind, _step_input())
	var bounded_step := maxf(before.sail_force_n * 0.03, 2.0)
	_expect(absf(next.sail_force_n - before.sail_force_n) < bounded_step, "the first fixed step after a weather update must remain bounded")
	field.free()


func _evaluate_weather(
	weather: Dictionary,
	sail_chord: Vector3
) -> SailingDynamics.StepOutput:
	var field := WindField.new()
	field.set_weather(weather)
	var wind := field.sample_at(Vector3(0.0, 1.0, 0.0), SETTLED_TIME)
	var input := _step_input()
	input.sail_chord = sail_chord
	var output := _step_sample(wind, input)
	field.free()
	return output


func _run_fixed_step_scenario() -> Dictionary:
	var field := WindField.new()
	field.set_weather(_weather(16.0, 285.0, 4.0, 1.2))
	var input := _step_input()
	input.steering = 0.2
	var output := SailingDynamicsScript.StepOutput.new()
	var load_checksum := 0.0
	var total_yaw_delta := 0.0
	for index in range(180):
		var time := SETTLED_TIME + float(index) * FIXED_DELTA
		var wind := field.sample_at(Vector3(0.0, 1.0, 0.0), time)
		input.effective_true_wind = SailingDynamicsScript.resolve_true_wind(wind)
		SailingDynamicsScript.step(input, output)
		load_checksum += output.sail_force_n * float(index + 1)
		total_yaw_delta += output.yaw_delta_rad

		# Carry only the state returned by the deep interface into the next step.
		input.horizontal_velocity = output.horizontal_velocity
		input.heel_angle_rad = output.heel_angle_rad
		input.roll_rate_rps = output.roll_rate_rps
		input.yaw_rate_rps = output.yaw_rate_rps
		input.board_forward = input.board_forward.rotated(Vector3.UP, output.yaw_delta_rad).normalized()
		input.sail_chord = input.sail_chord.rotated(Vector3.UP, output.yaw_delta_rad).normalized()
	field.free()
	return {
		"velocity": input.horizontal_velocity,
		"heel_angle_rad": input.heel_angle_rad,
		"roll_rate_rps": input.roll_rate_rps,
		"yaw_rate_rps": input.yaw_rate_rps,
		"board_forward": input.board_forward,
		"load_checksum": load_checksum,
		"total_yaw_delta": total_yaw_delta,
	}


func _step_sample(
	wind: WindSample,
	input: SailingDynamics.StepInput
) -> SailingDynamics.StepOutput:
	input.effective_true_wind = SailingDynamicsScript.resolve_true_wind(wind)
	var output := SailingDynamicsScript.StepOutput.new()
	SailingDynamicsScript.step(input, output)
	return output


func _step_input() -> SailingDynamics.StepInput:
	var input := SailingDynamicsScript.StepInput.new()
	input.delta_seconds = FIXED_DELTA
	input.horizontal_velocity = Vector3.ZERO
	input.board_forward = Vector3.FORWARD
	input.sail_chord = LOADED_SAIL_CHORD
	input.on_water = true
	input.steering = 0.0
	input.stability_assist = 0.0
	input.no_go_softening = 0.0
	input.drag_scale = 1.0
	return input


func _weather(
	wind_mps: float,
	wind_from_degrees: float,
	gust_delta_mps: float = 0.0,
	turbulence_mps: float = 0.0
) -> Dictionary:
	var weather := WeatherContractScript.default_weather()
	weather.merge({
		"wind_mps": wind_mps,
		"wind_from_degrees": wind_from_degrees,
		"gust_delta_mps": gust_delta_mps,
		"gust_period_seconds": 8.0,
		"direction_variation_degrees": 4.0,
		"turbulence_mps": turbulence_mps,
	}, true)
	return weather


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append("FAIL weather_sailing_integration_test: " + message)
