extends "res://tests/test_case.gd"

const WeatherPresentationScript := preload("res://world/weather_presentation.gd")
const VisualProfilesScript := preload("res://styles/visual_profiles.gd")

var _failures: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	var presentation := WeatherPresentationScript.new()
	presentation.name = "WeatherPresentationUnderTest"
	root.add_child(presentation)
	await process_frame

	_expect(presentation.is_in_group("weather_presentation"), "presentation node exposes its composition group")
	_expect(bool(presentation.get_meta("presentation_effect", false)), "global scenery styling can identify the presentation effect")
	var rain := presentation.get_node_or_null("WeatherRain") as GPUParticles3D
	_expect(rain != null, "presentation builds one discoverable rain emitter")
	if rain == null:
		await _finish(presentation)
		return

	var natural: Dictionary = VisualProfilesScript.get_profile(1)
	presentation.apply_weather({"precipitation": 0.0}, natural, 1, false)
	var state: Dictionary = presentation.get_state()
	_expect(not bool(state.emitting), "clear weather stops rain emission")
	_expect(int(state.amount) == 1, "clear weather keeps a valid dormant particle allocation")

	for quality in 3:
		presentation.apply_weather({"precipitation": 1.0}, natural, quality, false)
		state = presentation.get_state()
		# Performance draws shader-scattered streaks; the others simulate particles.
		_expect(bool(state.emitting) != (quality == 0) and bool(state.scattered) == (quality == 0), "rain falls as %s at quality level %d" % ["scattered streaks" if quality == 0 else "particles", quality])
		_expect(int(state.amount) == [150, 300, 520][quality], "quality level %d applies its rain-particle budget" % quality)
	presentation.apply_weather({"precipitation": 0.0}, natural, 0, false)
	_expect(not bool(presentation.get_state().scattered), "clear weather hides the scattered rain")

	presentation.apply_weather({"precipitation": 1.0}, natural, 2, true)
	state = presentation.get_state()
	_expect(int(state.amount) == 180, "reduced motion caps the high-quality particle budget")
	_expect(bool(state.reduced_motion), "reduced-motion state remains observable")
	var rain_quad := rain.draw_pass_1 as QuadMesh
	_expect(rain_quad != null and is_equal_approx(rain_quad.size.y, 0.34), "reduced motion shortens rain streak travel")

	var storm: Dictionary = VisualProfilesScript.get_profile(2)
	presentation.apply_weather({"precipitation": 1.0}, storm, 2, false)
	var rain_material := rain_quad.surface_get_material(0) as StandardMaterial3D if rain_quad != null else null
	var expected_tint: Color = storm.wind
	_expect(rain_material != null, "rain emitter owns a tintable material")
	if rain_material != null:
		var actual_tint := rain_material.albedo_color
		_expect(
			is_equal_approx(actual_tint.r, expected_tint.r)
			and is_equal_approx(actual_tint.g, expected_tint.g)
			and is_equal_approx(actual_tint.b, expected_tint.b),
			"rain tint follows the active visual profile"
		)
		_expect(is_equal_approx(actual_tint.a, 0.62), "heavy rain raises the profile tint to its readable opacity")
	_expect(rain_quad != null and is_equal_approx(rain_quad.size.y, 0.92), "standard motion restores full heavy-rain streak length")

	presentation.apply_weather({"precipitation": 5.0}, storm, 99, false)
	state = presentation.get_state()
	_expect(is_equal_approx(float(state.precipitation), 1.0), "weather input is bounded before presentation")
	_expect(int(state.quality) == 2 and int(state.amount) == 520, "quality input is bounded before allocating particles")

	var source := _read_text("res://world/weather_presentation.gd").to_lower()
	_expect("windfield" not in source and "wind_field" not in source, "presentation has no WindField dependency")
	_expect("_physics_process" not in source and "game_events" not in source, "presentation has no gameplay-loop dependency")

	await _finish(presentation)


func _finish(presentation: Node) -> void:
	presentation.queue_free()
	await process_frame
	if _failures.is_empty():
		print("PASS weather_presentation_test: clear/rain emission, quality budgets, reduced motion, tint and isolation")
		quit(0)
	else:
		for failure in _failures:
			push_error(failure)
		quit(1)


func _read_text(path: String) -> String:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return ""
	return file.get_as_text()


func _expect(condition: bool, message: String) -> void:
	if condition:
		print("  ok: ", message)
	else:
		_failures.append("FAIL weather_presentation_test: " + message)
