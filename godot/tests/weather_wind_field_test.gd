extends "res://tests/test_case.gd"

const WeatherContractScript := preload("res://world/weather_contract.gd")

var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_standalone_defaults()
	_test_meteorological_direction_and_speed_response()
	_test_shortest_arc_transition_and_continuity()
	_test_idempotency_and_frame_independence()
	_test_gust_and_turbulence_bounds()
	_test_visible_gusts_follow_the_gust_band()

	if _failures.is_empty():
		print("PASS weather_wind_field_test: schema-v2 weather deterministically drives continuous local wind")
		quit(0)
	else:
		for failure in _failures:
			push_error(failure)
		quit(1)


func _test_standalone_defaults() -> void:
	var field := WindField.new()
	var point := Vector3(12.3, 1.1, -8.7)
	var sample := field.sample_at(point, 4.25)
	var expected_direction := Vector3(0.91, 0.0, 0.42).normalized()
	_expect(sample.base_velocity.normalized().is_equal_approx(expected_direction), "standalone wind retains the original prevailing direction")
	# 11.5 m/s at 10 m, sheared to 3.1 m above the water.
	_expect(absf(sample.base_velocity.length() - 11.337) < 0.001, "standalone wind retains the original 11.5 m/s regime")
	var repeated := field.sample_at(point, 4.25)
	_expect(sample.velocity.is_equal_approx(repeated.velocity), "repeated standalone samples remain deterministic")
	field.free()


func _test_meteorological_direction_and_speed_response() -> void:
	var field := WindField.new()
	var weather := _weather({
		"wind_mps": 20.0,
		"wind_from_degrees": 90.0,
		"gust_delta_mps": 0.0,
		"turbulence_mps": 0.0,
	})
	field.set_weather(weather)
	var point := Vector3(0.0, 1.0, 0.0)
	var settled := field.sample_at(point, 60.0)
	_expect(settled.base_velocity.normalized().dot(Vector3.LEFT) > 0.9999, "wind FROM east travels west")
	# 20 m/s sustained, sheared to 3 m above the water.
	_expect(absf(settled.base_velocity.length() - 19.679) < 0.001, "sustained weather speed drives the settled base wind")
	field.free()


func _test_shortest_arc_transition_and_continuity() -> void:
	var field := WindField.new()
	var point := Vector3(7.0, 1.0, -5.0)
	field.set_weather(_weather({"wind_from_degrees": 350.0}))
	field.sample_at(point, 60.0)
	var before := field.sample_at(point, 60.0)
	field.set_weather(_weather({
		"wind_mps": 22.0,
		"wind_from_degrees": 10.0,
		"gust_delta_mps": 11.0,
		"gust_period_seconds": 4.0,
		"direction_variation_degrees": 14.0,
		"turbulence_mps": 4.0,
	}))
	var at_change := field.sample_at(point, 60.0)
	_expect(before.base_velocity.is_equal_approx(at_change.base_velocity), "weather update cannot jump sustained wind at its application time")
	_expect(before.gust_velocity.is_equal_approx(at_change.gust_velocity), "weather update cannot jump gust wind at its application time")
	_expect(before.turbulence_velocity.is_equal_approx(at_change.turbulence_velocity), "weather update cannot jump turbulence at its application time")

	# The first fixed physics step after a sharp weather change must not create a sail-force spike.
	var step_input := SailingDynamics.StepInput.new()
	step_input.delta_seconds = 1.0 / 60.0
	step_input.board_forward = Vector3.FORWARD
	step_input.sail_chord = Vector3(-0.9659258, 0.0, -0.2588190)
	step_input.on_water = true
	var before_force := SailingDynamics.StepOutput.new()
	step_input.effective_true_wind = SailingDynamics.resolve_true_wind(before)
	SailingDynamics.step(step_input, before_force)
	var next_force := SailingDynamics.StepOutput.new()
	step_input.effective_true_wind = SailingDynamics.resolve_true_wind(field.sample_at(point, 60.0 + 1.0 / 60.0))
	SailingDynamics.step(step_input, next_force)
	_expect(absf(next_force.sail_force_n - before_force.sail_force_n) < maxf(before_force.sail_force_n * 0.05, 5.0), "first fixed step after a weather update stays bounded")

	var halfway := field.sample_at(point, 60.0 + WindField.WEATHER_RESPONSE_TAU_SECONDS * log(2.0))
	var halfway_from := _wind_from_degrees(halfway.base_velocity)
	_expect(_angle_distance_degrees(halfway_from, 0.0) < 0.05, "direction interpolation takes the short arc through north")
	var settled := field.sample_at(point, 120.0)
	_expect(_angle_distance_degrees(_wind_from_degrees(settled.base_velocity), 10.0) < 0.01, "direction settles on the weather target")
	field.free()


func _test_idempotency_and_frame_independence() -> void:
	var weather := _weather({
		"wind_mps": 24.0,
		"wind_from_degrees": 135.0,
		"gust_delta_mps": 10.0,
		"gust_period_seconds": 6.0,
		"direction_variation_degrees": 11.0,
		"turbulence_mps": 3.5,
	})
	var idempotent := WindField.new()
	var control := WindField.new()
	var point := Vector3(-11.0, 2.0, 19.0)
	for field in [idempotent, control]:
		field.sample_at(point, 0.0)
		field.set_weather(weather)
		field.sample_at(point, 4.0)
	idempotent.set_weather(weather)
	var idempotent_result := idempotent.sample_at(point, 9.0)
	var control_result := control.sample_at(point, 9.0)
	_expect(idempotent_result.velocity.is_equal_approx(control_result.velocity), "repeating identical weather does not restart its transition")

	var direct := WindField.new()
	var stepped := WindField.new()
	for field in [direct, stepped]:
		field.sample_at(point, 0.0)
		field.set_weather(weather)
	for index in range(1, 48):
		stepped.sample_at(point, float(index) * 0.25)
	var direct_result := direct.sample_at(point, 12.0)
	var stepped_result := stepped.sample_at(point, 12.0)
	_expect(direct_result.velocity.is_equal_approx(stepped_result.velocity), "weather transition depends on simulation time rather than sample frequency")
	idempotent.free()
	control.free()
	direct.free()
	stepped.free()


func _test_gust_and_turbulence_bounds() -> void:
	var field := WindField.new()
	field.set_weather(_weather({
		"wind_mps": 45.0,
		"wind_from_degrees": 220.0,
		"gust_delta_mps": 20.0,
		"gust_period_seconds": 2.0,
		"direction_variation_degrees": 35.0,
		"turbulence_mps": 8.0,
	}))
	for index in range(240):
		var point := Vector3(float(index) * 1.71 - 130.0, 2.0, float(index) * -0.93 + 80.0)
		var sample := field.sample_at(point, 60.0 + float(index) * 0.13)
		_expect(sample.gust_velocity.length() <= 20.0001, "weather gust stays inside its schema bound")
		_expect(sample.turbulence_velocity.length() <= 8.0001, "weather turbulence stays inside its schema bound")
		_expect(sample.gust_factor >= 0.0 and sample.gust_factor <= 1.0, "gust diagnostic remains normalized")
	field.free()


func _test_visible_gusts_follow_the_gust_band() -> void:
	var field := WindField.new()
	# A long weather transition keeps cycles, direction and strength in motion.
	field.set_weather(_weather({"wind_from_degrees": 200.0, "gust_delta_mps": 9.0, "gust_period_seconds": 5.0}))
	var material := ShaderMaterial.new()
	for time in [0.0, 3.7, 41.0, 3600.0]:
		field.apply_gusts_to(material, time)
		var along: Vector2 = material.get_shader_parameter("gust_along")
		var cycles: float = material.get_shader_parameter("gust_cycles")
		var wavelength: float = material.get_shader_parameter("gust_wavelength")
		var strength: float = material.get_shader_parameter("gust_strength")
		_expect(cycles >= 0.0 and cycles < 1.0, "visible gust phase stays shader-precise in long sessions")
		for x in range(-150, 151, 25):
			var point := Vector3(x, 0.0, x * -0.61 + 9.0)
			# Mirrors gust_presence in the ocean shader, without its edge wobble.
			var wave := 0.5 + 0.5 * sin(TAU * (cycles - Vector2(point.x, point.z).dot(along) / wavelength))
			var shaded := wave * wave * (3.0 - 2.0 * wave)
			var sample := field.sample_at(point, time)
			var felt := sample.gust_velocity.length() / maxf(field._parameters_at(time).gust_delta_mps, 0.001)
			_expect(absf(shaded - felt) < 0.002, "water darkens exactly where riders feel the gust (t=%.1f x=%d)" % [time, x])
		_expect(strength > 0.0 and strength <= 1.0, "a gusty regime shades the water")
	field.set_weather(_weather({"gust_delta_mps": 0.0}))
	field.apply_gusts_to(material, 7200.0)
	_expect(is_zero_approx(material.get_shader_parameter("gust_strength")), "gustless water carries no gust shading")
	field.free()


func _weather(overrides: Dictionary) -> Dictionary:
	var weather := WeatherContractScript.default_weather()
	weather.merge(overrides, true)
	return weather


func _wind_from_degrees(travel_velocity: Vector3) -> float:
	var travel := Vector3(travel_velocity.x, 0.0, travel_velocity.z).normalized()
	return fposmod(rad_to_deg(atan2(-travel.x, travel.z)), 360.0)


func _angle_distance_degrees(first: float, second: float) -> float:
	return absf(fposmod(first - second + 180.0, 360.0) - 180.0)


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append("FAIL weather_wind_field_test: " + message)
