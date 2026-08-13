extends SceneTree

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
		print("PASS weather_sailing_integration_test: weather drives deterministic sail, board, and rider loads")
		quit(0)
	else:
		for failure in _failures:
			push_error(failure)
		quit(1)


func _test_weather_changes_sail_load() -> void:
	var light := _evaluate_weather(_weather(7.0, 270.0), LOADED_SAIL_CHORD)
	var strong := _evaluate_weather(_weather(18.0, 270.0), LOADED_SAIL_CHORD)
	_expect(float(strong.sail_force_n) > float(light.sail_force_n) * 2.5, "stronger sustained wind must materially raise sail force")
	_expect(absf(float(strong.sail_heel_moment_nm)) > absf(float(light.sail_heel_moment_nm)) * 2.5, "stronger sustained wind must materially raise heel load")

	var westward := _evaluate_weather(_weather(18.0, 90.0), LOADED_SAIL_CHORD)
	var east_lateral := float(strong.lateral_sail_force_n)
	var west_lateral := float(westward.lateral_sail_force_n)
	var force_direction_changed := Vector3(strong.aerodynamic.force).normalized().dot(Vector3(westward.aerodynamic.force).normalized()) < 0.75
	_expect(signf(east_lateral) != signf(west_lateral) or force_direction_changed, "opposite weather bearings must change lateral load sign or the material sail-force direction")


func _test_easing_reduces_overload() -> void:
	var weather := _weather(22.0, 270.0)
	var loaded := _evaluate_weather(weather, LOADED_SAIL_CHORD)
	var eased := _evaluate_weather(weather, EASED_SAIL_CHORD)
	_expect(float(eased.sail_force_n) < float(loaded.sail_force_n) * 0.5, "easing the sail must unload the rig")
	_expect(float(eased.overload_ratio) < float(loaded.overload_ratio), "easing the sail must reduce rider overload")


func _test_fixed_step_determinism() -> void:
	var first := _run_fixed_step_scenario()
	var second := _run_fixed_step_scenario()
	_expect(Vector3(first.velocity).is_equal_approx(Vector3(second.velocity)), "identical fixed-step weather runs must end at the same velocity")
	_expect(is_equal_approx(float(first.roll_rate_rps), float(second.roll_rate_rps)), "identical fixed-step weather runs must end at the same roll rate")
	_expect(is_equal_approx(float(first.yaw_rate_rps), float(second.yaw_rate_rps)), "identical fixed-step weather runs must end at the same yaw rate")
	_expect(is_equal_approx(float(first.load_checksum), float(second.load_checksum)), "identical fixed-step weather runs must produce the same load history")


func _test_weather_change_has_no_force_impulse() -> void:
	var field := WindField.new()
	var point := Vector3(6.0, 1.0, -3.0)
	field.set_weather(_weather(9.0, 270.0))
	var before_wind := field.sample_at(point, SETTLED_TIME)
	var before := SailingDynamicsScript.evaluate(_state(), _controls(), before_wind, _tuning())

	field.set_weather(_weather(24.0, 270.0))
	var immediate_wind := field.sample_at(point, SETTLED_TIME)
	var immediate := SailingDynamicsScript.evaluate(_state(), _controls(), immediate_wind, _tuning())
	_expect(before_wind.velocity.is_equal_approx(immediate_wind.velocity), "a weather update must not jump true wind at its application time")
	_expect(is_equal_approx(float(before.sail_force_n), float(immediate.sail_force_n)), "a weather update must not create an instantaneous sail-force impulse")

	var next_wind := field.sample_at(point, SETTLED_TIME + FIXED_DELTA)
	var next := SailingDynamicsScript.evaluate(_state(), _controls(), next_wind, _tuning())
	var bounded_step := maxf(float(before.sail_force_n) * 0.03, 2.0)
	_expect(absf(float(next.sail_force_n) - float(before.sail_force_n)) < bounded_step, "the first fixed step after a weather update must remain bounded")
	field.free()


func _evaluate_weather(weather: Dictionary, sail_chord: Vector3) -> Dictionary:
	var field := WindField.new()
	field.set_weather(weather)
	var wind := field.sample_at(Vector3(0.0, 1.0, 0.0), SETTLED_TIME)
	var state := _state()
	state.sail_chord = sail_chord
	var result := SailingDynamicsScript.evaluate(state, _controls(), wind, _tuning())
	field.free()
	return result


func _run_fixed_step_scenario() -> Dictionary:
	var field := WindField.new()
	field.set_weather(_weather(16.0, 285.0, 4.0, 1.2))
	var state := _state()
	var load_checksum := 0.0
	for index in range(180):
		var time := SETTLED_TIME + float(index) * FIXED_DELTA
		var wind := field.sample_at(Vector3(0.0, 1.0, 0.0), time)
		var result := SailingDynamicsScript.evaluate(state, _controls(), wind, _tuning())
		state.velocity = Vector3(state.velocity) + Vector3(result.net_force) / GameConfig.TOTAL_MASS_KG * FIXED_DELTA
		state.roll_rate_rps = float(state.roll_rate_rps) + float(result.roll_acceleration_rps2) * FIXED_DELTA
		state.yaw_rate_rps = float(state.yaw_rate_rps) + float(result.yaw_acceleration_rps2) * FIXED_DELTA
		load_checksum += float(result.sail_force_n) * float(index + 1)
	field.free()
	return {
		"velocity": state.velocity,
		"roll_rate_rps": state.roll_rate_rps,
		"yaw_rate_rps": state.yaw_rate_rps,
		"load_checksum": load_checksum,
	}


func _state() -> Dictionary:
	return {
		"velocity": Vector3.ZERO,
		"board_forward": Vector3.FORWARD,
		"sail_chord": LOADED_SAIL_CHORD,
		"heel_angle": 0.0,
		"roll_rate_rps": 0.0,
		"yaw_rate_rps": 0.0,
		"on_water": true,
	}


func _controls() -> Dictionary:
	return {
		"steering": 0.0,
	}


func _tuning() -> Dictionary:
	return {
		"gust_response": 1.0,
		"no_go_softening": 0.0,
		"drag_scale": 1.0,
		"stability_assist": 0.0,
	}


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
