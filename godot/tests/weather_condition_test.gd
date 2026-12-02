extends "res://tests/test_case.gd"

const TestTemp := preload("res://tests/test_temp.gd")

const WeatherContractScript := preload("res://world/weather_contract.gd")
const SimulatedWeatherProviderScript := preload("res://world/simulated_weather_provider.gd")
const EquipmentConditionScript := preload("res://world/equipment_condition.gd")
const WeatherDirectorScript := preload("res://world/weather_director.gd")


class StubWeatherProvider:
	extends Node

	signal weather_changed(snapshot: Dictionary)

	var _snapshot: Dictionary

	func _init(snapshot: Dictionary) -> void:
		_snapshot = snapshot.duplicate(true)

	func get_snapshot() -> Dictionary:
		return _snapshot.duplicate(true)

	func publish(snapshot: Dictionary) -> void:
		_snapshot = snapshot.duplicate(true)
		weather_changed.emit(get_snapshot())


class MalformedWeatherProvider:
	extends Node

	signal weather_changed(snapshot: Dictionary)

	func get_snapshot() -> Variant:
		return "provider unavailable"


class RecordingWindField:
	extends WindField

	var publication_order: Array[String]
	var snapshots: Array[Dictionary] = []

	func _init(shared_order: Array[String]) -> void:
		publication_order = shared_order

	func set_weather(snapshot: Dictionary) -> void:
		publication_order.append("wind")
		snapshots.append(snapshot.duplicate(true))
		super.set_weather(snapshot)


class RecordingPresentation:
	extends RefCounted

	var publication_order: Array[String]
	var snapshots: Array[Dictionary] = []

	func _init(shared_order: Array[String]) -> void:
		publication_order = shared_order

	func apply_weather(weather: Dictionary, condition: Dictionary) -> void:
		publication_order.append("presentation")
		snapshots.append({
			"weather": weather.duplicate(true),
			"condition": condition.duplicate(true),
		})


var _failures: Array[String] = []
var _updates: Array[Dictionary] = []
var _publication_order: Array[String] = []


func _initialize() -> void:
	call_deferred("_run")


func _run() -> void:
	_test_provider_contract_and_deterministic_simulation()
	_test_equipment_condition_behavior()
	_test_persistence_recovery()
	await _test_director_substitution_and_coalescing()

	if _failures.is_empty():
		print("PASS weather_condition_test: deterministic offline weather, recoverable equipment condition and provider substitution")
		quit(0)
	else:
		for failure in _failures:
			push_error(failure)
		quit(1)


func _test_provider_contract_and_deterministic_simulation() -> void:
	var default_weather := WeatherContractScript.default_weather()
	_expect(int(default_weather.schema_version) == 2, "weather uses the shared schema-v2 physics contract")
	for key in ["wind_mps", "wind_from_degrees", "gust_delta_mps", "gust_period_seconds", "direction_variation_degrees", "turbulence_mps"]:
		_expect(default_weather.has(key), "schema-v2 weather includes %s" % key)
	var sanitized := WeatherContractScript.sanitize_weather({
		"wind_mps": "not a number",
		"wind_from_degrees": -65.0,
		"gust_delta_mps": 80.0,
		"gust_period_seconds": -4.0,
		"direction_variation_degrees": 90.0,
		"turbulence_mps": INF,
	})
	_expect(is_equal_approx(float(sanitized.wind_mps), float(default_weather.wind_mps)), "malformed sustained wind falls back safely")
	_expect(is_equal_approx(float(sanitized.wind_from_degrees), 295.0), "meteorological direction normalizes into [0, 360)")
	_expect(is_equal_approx(float(sanitized.gust_delta_mps), 20.0), "gust delta is bounded")
	_expect(is_equal_approx(float(sanitized.gust_period_seconds), 2.0), "gust period is bounded")
	_expect(is_equal_approx(float(sanitized.direction_variation_degrees), 35.0), "direction variation is bounded")
	_expect(is_equal_approx(float(sanitized.turbulence_mps), float(default_weather.turbulence_mps)), "non-finite turbulence falls back safely")
	var wrong_typed := WeatherContractScript.sanitize_condition({"wetness": [1.0], "salt": "0.5", "sun_fade": null, "abrasion": {"value": 1.0}})
	_expect(wrong_typed == WeatherContractScript.new_condition(), "wrong-typed condition values fall back to pristine without a script error")

	var first := SimulatedWeatherProviderScript.new()
	var second := SimulatedWeatherProviderScript.new()
	first.configure(9127, 0.0)
	second.configure(9127, 0.0)
	for delta in [12.5, 47.0, 91.25, 180.0, 333.0]:
		var first_snapshot: Dictionary = first.advance(delta)
		var second_snapshot: Dictionary = second.advance(delta)
		_expect(first_snapshot == second_snapshot, "same seed and supplied deltas produce identical weather")
		_expect(_weather_is_bounded(first_snapshot), "simulated weather stays inside WeatherContract bounds")
		_expect(str(first_snapshot.get("source", "")) == "simulated", "simulated snapshots identify their source")

	first.configure(9127, 0.0)
	var phase_snapshots: Array[Dictionary] = [first.get_snapshot()]
	for delta in [181.0, 121.0, 141.0]:
		first.advance(delta)
		phase_snapshots.append(first.get_snapshot())
	var phase_names: Array[String] = []
	for snapshot in phase_snapshots:
		phase_names.append(str(snapshot.condition_name))
	_expect(phase_names == ["clear", "overcast", "rain", "squall"], "the deterministic cycle has readable clear, overcast, rain and squall phases")
	_expect(float(phase_snapshots[0].wind_mps) < float(phase_snapshots[1].wind_mps), "overcast is windier than clear")
	_expect(float(phase_snapshots[1].wind_mps) < float(phase_snapshots[2].wind_mps), "rain is windier than overcast")
	_expect(float(phase_snapshots[2].wind_mps) < float(phase_snapshots[3].wind_mps), "squalls are windier than rain")
	_expect(float(phase_snapshots[0].gust_delta_mps) < float(phase_snapshots[3].gust_delta_mps), "gust strength rises with weather severity")
	_expect(float(phase_snapshots[0].turbulence_mps) < float(phase_snapshots[3].turbulence_mps), "turbulence rises with weather severity")

	var other_seed := SimulatedWeatherProviderScript.new()
	other_seed.configure(44, 0.0)
	first.reset(0.0)
	_expect(other_seed.get_snapshot() != first.get_snapshot(), "the explicit seed participates in the generated weather")
	var seeded_initial := first.get_snapshot()
	first.advance(250.0)
	first.reset(0.0)
	_expect(first.get_snapshot() == seeded_initial, "reset returns the configured seed to a reproducible supplied time")
	first.free()
	second.free()
	other_seed.free()


func _test_equipment_condition_behavior() -> void:
	var equipment := EquipmentConditionScript.new()
	_expect(equipment.get_snapshot() == WeatherContractScript.new_condition(), "new equipment starts exactly pristine")

	var rain := {
		"precipitation": 1.0,
		"humidity": 1.0,
		"sunlight": 0.05,
		"uv_index": 0.0,
		"salt_air": 0.8,
	}
	equipment.update(rain, 0.7, 20.0)
	var wet: Dictionary = equipment.get_snapshot()
	_expect(float(wet.wetness) > 0.65, "steady rain wets equipment quickly")

	var clear := {
		"precipitation": 0.0,
		"humidity": 0.25,
		"sunlight": 1.0,
		"uv_index": 12.0,
		"salt_air": 1.0,
	}
	equipment.update(clear, 1.0, 900.0)
	var seasoned: Dictionary = equipment.get_snapshot()
	_expect(float(seasoned.wetness) < float(wet.wetness), "dry sunny weather reduces wetness")
	_expect(float(seasoned.salt) > 0.05, "salt air and activity visibly accumulate salt over an accelerated session")
	_expect(float(seasoned.sun_fade) > 0.0, "sun and UV slowly accumulate fading")
	_expect(float(seasoned.abrasion) > 0.0, "bounded activity slowly accumulates abrasion")

	var pre_wash_salt := float(seasoned.salt)
	var pre_dark_fade := float(seasoned.sun_fade)
	var pre_rest_abrasion := float(seasoned.abrasion)
	equipment.update(rain, 0.0, 600.0)
	var washed: Dictionary = equipment.get_snapshot()
	_expect(float(washed.salt) < pre_wash_salt, "rain washes accumulated salt")
	_expect(float(washed.sun_fade) >= pre_dark_fade, "sun fading never reverses")
	_expect(float(washed.abrasion) >= pre_rest_abrasion, "abrasion never reverses")
	_expect(_condition_is_bounded(washed), "equipment condition remains bounded")

	var bounded := EquipmentConditionScript.new()
	var excessive := EquipmentConditionScript.new()
	bounded.update(clear, 1.0, 900.0)
	excessive.update(clear, 1000.0, 900.0)
	_expect(_conditions_are_approx_equal(bounded.get_snapshot(), excessive.get_snapshot()), "activity is bounded before it affects wear")


func _test_persistence_recovery() -> void:
	var save_path := TestTemp.path("windfall-weather-condition-%d.json") % OS.get_process_id()
	_cleanup_save_files(save_path)
	var equipment := EquipmentConditionScript.new()
	equipment.update({
		"precipitation": 0.0,
		"humidity": 0.2,
		"sunlight": 1.0,
		"uv_index": 10.0,
		"salt_air": 0.9,
	}, 0.8, 1200.0)
	_expect(equipment.save(save_path), "condition save succeeds through the injectable path")
	equipment.update({"precipitation": 1.0, "humidity": 1.0}, 0.2, 30.0)
	_expect(equipment.save(save_path), "an existing save is safely replaced through the recovery path")

	var persisted_text := _read_text(save_path)
	_expect(not persisted_text.is_empty(), "condition save writes a JSON payload")
	_expect("location" not in persisted_text.to_lower(), "condition persistence never stores location data")
	_expect("source" not in persisted_text.to_lower(), "condition persistence never stores provider-specific weather data")

	var loaded := EquipmentConditionScript.new()
	_expect(loaded.load(save_path), "schema-1 condition loads successfully")
	_expect(_conditions_are_approx_equal(loaded.get_snapshot(), equipment.get_snapshot()), "condition round-trips without losing bounded values")

	_write_text(save_path, "{ definitely not json")
	loaded.update({"sunlight": 1.0, "uv_index": 16.0}, 1.0, 3000.0)
	_expect(not loaded.load(save_path), "corrupt condition JSON is rejected without crashing")
	_expect(loaded.get_snapshot() == WeatherContractScript.new_condition(), "corrupt condition JSON recovers to pristine")

	_write_text(save_path, JSON.stringify({
		"schema_version": 2,
		"condition": {"wetness": 1.0, "salt": 1.0, "sun_fade": 1.0, "abrasion": 1.0},
	}))
	loaded.update({"sunlight": 1.0, "uv_index": 16.0}, 1.0, 3000.0)
	_expect(not loaded.load(save_path), "future condition schemas are rejected without crashing")
	_expect(loaded.get_snapshot() == WeatherContractScript.new_condition(), "future condition schemas recover to pristine")
	_expect(FileAccess.get_file_as_string(save_path + ".rejected").contains("\"schema_version\":2"), "a rejected condition save is kept aside before it is overwritten")
	if FileAccess.file_exists(save_path + ".rejected"):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path + ".rejected"))

	for bad_schema: Variant in [[1], {"v": 1}, "1", null]:
		_write_text(save_path, JSON.stringify({
			"schema_version": bad_schema,
			"condition": {"schema_version": bad_schema, "wetness": 1.0, "salt": 1.0, "sun_fade": 1.0, "abrasion": 1.0},
		}))
		loaded.update({"sunlight": 1.0, "uv_index": 16.0}, 1.0, 3000.0)
		_expect(not loaded.load(save_path), "a condition save whose schema is %s is rejected without crashing" % type_string(typeof(bad_schema)))
	if FileAccess.file_exists(save_path + ".rejected"):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(save_path + ".rejected"))

	_cleanup_save_files(save_path)
	var missing := EquipmentConditionScript.new()
	missing.update({"precipitation": 1.0}, 0.0, 20.0)
	_expect(not missing.load(save_path), "a missing save is handled without crashing")
	_expect(missing.get_snapshot() == WeatherContractScript.new_condition(), "a missing save recovers to pristine")


func _test_director_substitution_and_coalescing() -> void:
	var test_path := TestTemp.path("windfall-weather-director-%d.json") % OS.get_process_id()
	_cleanup_save_files(test_path)
	var director := WeatherDirectorScript.new()
	director.configure(31415, test_path, false)
	director.weather_updated.connect(_on_weather_updated)
	root.add_child(director)
	# Godot enables a script's declared _physics_process() when it enters the
	# tree, so disable it after add_child to keep this substitution test fixed.
	director.set_physics_process(false)
	await process_frame
	_updates.clear()
	_publication_order.clear()

	_expect(director.is_in_group("weather_director"), "weather director exposes its composition group")
	_expect(director.condition_snapshot() == WeatherContractScript.new_condition(), "disabled test persistence cannot import user condition")

	var wind_field := RecordingWindField.new(_publication_order)
	wind_field.name = "RecordingWindField"
	root.add_child(wind_field)
	var presentation := RecordingPresentation.new(_publication_order)
	director.bind_runtime(wind_field, Callable(presentation, "apply_weather"))
	_expect(
		_publication_order == ["wind", "presentation", "signal"],
		"binding immediately replays physical wind, presentation, then passive signal observers"
	)
	_expect(wind_field.snapshots.size() == 1, "immediate replay gives WindField the canonical weather")
	_expect(presentation.snapshots.size() == 1, "immediate replay gives presentation the canonical pair")
	_expect(_updates.size() == 1, "immediate signal observation sees the same canonical pair")
	if not _updates.is_empty():
		_expect(_weather_is_bounded(_updates[0].weather), "director replay weather is canonical and bounded")
		_expect(_condition_is_bounded(_updates[0].condition), "director replay condition is canonical and bounded")

	_updates.clear()
	_publication_order.clear()
	wind_field.snapshots.clear()
	presentation.snapshots.clear()

	var stub := StubWeatherProvider.new({
		"source": "test-provider",
		"condition_name": "overcast",
		"precipitation": 0.2,
		"humidity": 0.8,
		"sunlight": 0.3,
		"uv_index": 1.0,
		"salt_air": 0.5,
		"temperature_c": 16.0,
		"wind_mps": 500.0,
		"wind_from_degrees": -65.0,
		"gust_delta_mps": 80.0,
	})
	director.set_provider(stub)
	_expect(is_equal_approx(float(director.weather_snapshot().wind_mps), 45.0), "director bounds replacement-adapter sustained wind")
	_expect(is_equal_approx(float(director.weather_snapshot().wind_from_degrees), 295.0), "director canonicalizes replacement-adapter wind direction")
	_expect(is_equal_approx(float(director.weather_snapshot().gust_delta_mps), 20.0), "director bounds replacement-adapter gust strength")

	for precipitation in [0.3, 0.5, 0.9]:
		var next_snapshot: Dictionary = stub.get_snapshot()
		next_snapshot.precipitation = precipitation
		stub.publish(next_snapshot)
	director._physics_process(0.10)
	_expect(_updates.is_empty(), "rapid provider changes are held inside the bounded update interval")
	director._physics_process(0.16)
	_expect(
		_publication_order == ["wind", "presentation", "signal"],
		"one coalesced update reaches WindField and presentation before signal observation"
	)
	_expect(_updates.size() == 1, "rapid provider changes coalesce into one director update")
	if not _updates.is_empty():
		_expect(is_equal_approx(float(_updates[0].weather.precipitation), 0.9), "the coalesced update carries the newest weather")
		_expect(
			wind_field.snapshots[-1] == _updates[0].weather
			and presentation.snapshots[-1].weather == _updates[0].weather
			and presentation.snapshots[-1].condition == _updates[0].condition,
			"physical and presentation consumers receive the signal-observed canonical pair"
		)
		_expect(
			_weather_is_bounded(_updates[0].weather) and _condition_is_bounded(_updates[0].condition),
			"the coalesced canonical pair remains bounded"
		)

	_updates.clear()
	_publication_order.clear()
	var simulated := SimulatedWeatherProviderScript.new()
	simulated.configure(31415, 180.0)
	director.set_provider(simulated)
	_expect(str(director.weather_snapshot().source) == "simulated", "the structural provider seam accepts the offline simulated adapter")
	director._physics_process(0.26)
	_expect(_updates.size() == 1, "the simulated adapter publishes through the same deep module interface")

	var malformed := MalformedWeatherProvider.new()
	director.set_provider(malformed)
	_expect(str(director.weather_snapshot().source) == "simulated", "an unavailable provider snapshot falls back through the same API")
	director.reset_new_equipment()
	_expect(director.condition_snapshot() == WeatherContractScript.new_condition(), "director can restore a pristine equipment state")

	director.queue_free()
	wind_field.queue_free()
	await process_frame
	_cleanup_save_files(test_path)


func _weather_is_bounded(snapshot: Dictionary) -> bool:
	return (
		float(snapshot.precipitation) >= 0.0 and float(snapshot.precipitation) <= 1.0
		and float(snapshot.humidity) >= 0.0 and float(snapshot.humidity) <= 1.0
		and float(snapshot.sunlight) >= 0.0 and float(snapshot.sunlight) <= 1.0
		and float(snapshot.uv_index) >= 0.0 and float(snapshot.uv_index) <= 16.0
		and float(snapshot.salt_air) >= 0.0 and float(snapshot.salt_air) <= 1.0
		and float(snapshot.temperature_c) >= -30.0 and float(snapshot.temperature_c) <= 55.0
		and float(snapshot.wind_mps) >= 0.0 and float(snapshot.wind_mps) <= 45.0
		and float(snapshot.wind_from_degrees) >= 0.0 and float(snapshot.wind_from_degrees) < 360.0
		and float(snapshot.gust_delta_mps) >= 0.0 and float(snapshot.gust_delta_mps) <= 20.0
		and float(snapshot.gust_period_seconds) >= 2.0 and float(snapshot.gust_period_seconds) <= 60.0
		and float(snapshot.direction_variation_degrees) >= 0.0 and float(snapshot.direction_variation_degrees) <= 35.0
		and float(snapshot.turbulence_mps) >= 0.0 and float(snapshot.turbulence_mps) <= 8.0
	)


func _condition_is_bounded(snapshot: Dictionary) -> bool:
	for key in ["wetness", "salt", "sun_fade", "abrasion"]:
		if float(snapshot[key]) < 0.0 or float(snapshot[key]) > 1.0:
			return false
	return true


func _conditions_are_approx_equal(first: Dictionary, second: Dictionary) -> bool:
	if int(first.get("schema_version", -1)) != int(second.get("schema_version", -2)):
		return false
	for key in ["wetness", "salt", "sun_fade", "abrasion"]:
		if not is_equal_approx(float(first.get(key, -1.0)), float(second.get(key, -2.0))):
			return false
	return true


func _on_weather_updated(weather: Dictionary, condition: Dictionary) -> void:
	_publication_order.append("signal")
	_updates.append({"weather": weather.duplicate(true), "condition": condition.duplicate(true)})


func _read_text(path: String) -> String:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return ""
	return file.get_as_text()


func _write_text(path: String, contents: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		_failures.append("FAIL weather_condition_test: could not write test fixture %s" % path)
		return
	file.store_string(contents)
	file.close()


func _cleanup_save_files(path: String) -> void:
	for candidate in [path, path + ".tmp", path + ".bak"]:
		if FileAccess.file_exists(candidate):
			DirAccess.remove_absolute(ProjectSettings.globalize_path(candidate))


func _expect(condition: bool, message: String) -> void:
	if condition:
		print("  ok: ", message)
	else:
		_failures.append("FAIL weather_condition_test: " + message)
