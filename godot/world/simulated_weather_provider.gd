class_name SimulatedWeatherProvider
extends Node

## Deterministic offline weather provider. It consumes only an explicit seed
## and caller-supplied time, while WindField owns all local physical variation.

## Emitted with a sanitized weather snapshot whenever the provider resets or advances.
signal weather_changed(snapshot: Dictionary)

const WeatherContractScript := preload("res://world/weather_contract.gd")

const DEFAULT_SEED := 17411
const PHASE_NAMES: Array[String] = ["clear", "overcast", "rain", "squall", "rain", "overcast"]
const PHASE_DURATIONS: Array[float] = [180.0, 120.0, 140.0, 70.0, 100.0, 110.0]
const CYCLE_SECONDS := 720.0

## Elapsed simulated weather clock in seconds.
var simulation_time_seconds := 0.0
var _seed := DEFAULT_SEED
var _snapshot := WeatherContractScript.default_weather()


func _init() -> void:
	_rebuild_snapshot()


## Sets `weather_seed` and resets the weather clock to `start_time_seconds`.
func configure(weather_seed: int, start_time_seconds: float = 0.0) -> Dictionary:
	_seed = weather_seed
	return reset(start_time_seconds)


## Resets the weather clock to `start_time_seconds`, emits the snapshot, and returns it.
func reset(start_time_seconds: float = 0.0) -> Dictionary:
	simulation_time_seconds = _bounded_time(start_time_seconds)
	_rebuild_snapshot()
	weather_changed.emit(get_snapshot())
	return get_snapshot()


## Advances the weather clock by `delta_seconds`, emitting and returning the new snapshot.
func advance(delta_seconds: float) -> Dictionary:
	if is_finite(delta_seconds) and delta_seconds > 0.0:
		simulation_time_seconds += delta_seconds
		_rebuild_snapshot()
		weather_changed.emit(get_snapshot())
	return get_snapshot()


## Returns a detached copy of the current sanitized weather snapshot.
func get_snapshot() -> Dictionary:
	return _snapshot.duplicate(true)


func _rebuild_snapshot() -> void:
	var phase_index := _phase_index(fposmod(simulation_time_seconds, CYCLE_SECONDS))
	var phase_name := PHASE_NAMES[phase_index]
	var base := _phase_values(phase_name)
	var slow_wave := sin(simulation_time_seconds * 0.031 + _seed_value(0) * TAU)
	var quick_wave := sin(simulation_time_seconds * 0.097 + _seed_value(1) * TAU)
	var directional_wave := sin(simulation_time_seconds * 0.017 + _seed_value(5) * TAU)
	base["schema_version"] = WeatherContractScript.WEATHER_SCHEMA_VERSION
	base["source"] = "simulated"
	base["condition_name"] = phase_name
	base["humidity"] = float(base.humidity) + (slow_wave * 0.035)
	base["sunlight"] = float(base.sunlight) + (slow_wave * 0.045)
	base["salt_air"] = float(base.salt_air) + ((_seed_value(2) - 0.5) * 0.12)
	base["temperature_c"] = float(base.temperature_c) + ((_seed_value(3) - 0.5) * 3.0) + (slow_wave * 0.7)
	base["wind_mps"] = float(base.wind_mps) + ((_seed_value(4) - 0.5) * 1.2) + (quick_wave * 0.45)
	base["wind_from_degrees"] = float(base.wind_from_degrees) + ((_seed_value(6) - 0.5) * 8.0) + (directional_wave * 3.0)
	_snapshot = WeatherContractScript.sanitize_weather(base)


func _phase_index(cycle_time: float) -> int:
	var cursor := cycle_time
	for index in PHASE_DURATIONS.size():
		if cursor < PHASE_DURATIONS[index]:
			return index
		cursor -= PHASE_DURATIONS[index]
	return 0


## The weather of `phase_name` (one of PHASE_NAMES) before the seeded
## variation: presentation values and its wind regime.
static func phase_values(phase_name: String) -> Dictionary:
	return _phase_values(phase_name)


## The lightest and strongest base wind (m/s) of the cycle's phases.
static func wind_range_mps() -> Vector2:
	var low := INF
	var high := 0.0
	for phase_name in PHASE_NAMES:
		var wind := float(_phase_values(phase_name).wind_mps)
		low = minf(low, wind)
		high = maxf(high, wind)
	return Vector2(low, high)


static func _phase_values(phase_name: String) -> Dictionary:
	match phase_name:
		"overcast":
			return {"precipitation": 0.04, "humidity": 0.74, "sunlight": 0.34, "uv_index": 1.8, "salt_air": 0.56, "temperature_c": 20.0, "wind_mps": 12.0, "wind_from_degrees": 304.0, "gust_delta_mps": 6.0, "gust_period_seconds": 9.0, "direction_variation_degrees": 6.0, "turbulence_mps": 2.0}
		"rain":
			return {"precipitation": 0.76, "humidity": 0.94, "sunlight": 0.12, "uv_index": 0.7, "salt_air": 0.38, "temperature_c": 17.5, "wind_mps": 14.0, "wind_from_degrees": 316.0, "gust_delta_mps": 8.0, "gust_period_seconds": 7.0, "direction_variation_degrees": 9.0, "turbulence_mps": 2.8}
		"squall":
			return {"precipitation": 1.0, "humidity": 1.0, "sunlight": 0.035, "uv_index": 0.0, "salt_air": 0.25, "temperature_c": 15.5, "wind_mps": 20.0, "wind_from_degrees": 336.0, "gust_delta_mps": 12.0, "gust_period_seconds": 4.5, "direction_variation_degrees": 16.0, "turbulence_mps": 4.8}
		_:
			return {"precipitation": 0.0, "humidity": 0.42, "sunlight": 0.9, "uv_index": 6.2, "salt_air": 0.48, "temperature_c": 24.0, "wind_mps": 10.5, "wind_from_degrees": 295.0, "gust_delta_mps": 4.2, "gust_period_seconds": 12.0, "direction_variation_degrees": 3.5, "turbulence_mps": 1.3}


func _seed_value(channel: int) -> float:
	var value := sin(float(_seed) * 12.9898 + float(channel + 1) * 78.233) * 43758.5453
	return fposmod(value, 1.0)


func _bounded_time(value: float) -> float:
	return maxf(value, 0.0) if is_finite(value) else 0.0
