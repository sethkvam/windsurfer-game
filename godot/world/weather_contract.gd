class_name WeatherContract
extends RefCounted

## Provider-neutral weather shared by presentation and sailing physics. A
## future opt-in live provider must return this same bounded snapshot.

const WEATHER_SCHEMA_VERSION := 2
const CONDITION_SCHEMA_VERSION := 1

const DEFAULT_WIND_MPS := 11.5
const DEFAULT_WIND_FROM_DEGREES := 294.77514056883194
const DEFAULT_GUST_DELTA_MPS := 5.5
const DEFAULT_GUST_PERIOD_SECONDS := 8.5
const DEFAULT_DIRECTION_VARIATION_DEGREES := 4.573921
const DEFAULT_TURBULENCE_MPS := 1.85

## Returns the default clear-weather snapshot using the current weather schema.
static func default_weather() -> Dictionary:
	return {
		"schema_version": WEATHER_SCHEMA_VERSION,
		"source": "simulated",
		"condition_name": "clear",
		"precipitation": 0.0,
		"humidity": 0.52,
		"sunlight": 0.78,
		"uv_index": 4.0,
		"salt_air": 0.45,
		"temperature_c": 21.0,
		"wind_mps": DEFAULT_WIND_MPS,
		"wind_from_degrees": DEFAULT_WIND_FROM_DEGREES,
		"gust_delta_mps": DEFAULT_GUST_DELTA_MPS,
		"gust_period_seconds": DEFAULT_GUST_PERIOD_SECONDS,
		"direction_variation_degrees": DEFAULT_DIRECTION_VARIATION_DEGREES,
		"turbulence_mps": DEFAULT_TURBULENCE_MPS,
	}

## Returns a bounded, schema-valid weather snapshot copied from `snapshot`.
static func sanitize_weather(snapshot: Dictionary) -> Dictionary:
	var fallback := default_weather()
	return {
		"schema_version": WEATHER_SCHEMA_VERSION,
		"source": str(snapshot.get("source", fallback.source)),
		"condition_name": str(snapshot.get("condition_name", fallback.condition_name)),
		"precipitation": _bounded_number(snapshot, "precipitation", fallback.precipitation, 0.0, 1.0),
		"humidity": _bounded_number(snapshot, "humidity", fallback.humidity, 0.0, 1.0),
		"sunlight": _bounded_number(snapshot, "sunlight", fallback.sunlight, 0.0, 1.0),
		"uv_index": _bounded_number(snapshot, "uv_index", fallback.uv_index, 0.0, 16.0),
		"salt_air": _bounded_number(snapshot, "salt_air", fallback.salt_air, 0.0, 1.0),
		"temperature_c": _bounded_number(snapshot, "temperature_c", fallback.temperature_c, -30.0, 55.0),
		"wind_mps": _bounded_number(snapshot, "wind_mps", fallback.wind_mps, 0.0, 45.0),
		"wind_from_degrees": _normalized_degrees(snapshot, "wind_from_degrees", fallback.wind_from_degrees),
		"gust_delta_mps": _bounded_number(snapshot, "gust_delta_mps", fallback.gust_delta_mps, 0.0, 20.0),
		"gust_period_seconds": _bounded_number(snapshot, "gust_period_seconds", fallback.gust_period_seconds, 2.0, 60.0),
		"direction_variation_degrees": _bounded_number(snapshot, "direction_variation_degrees", fallback.direction_variation_degrees, 0.0, 35.0),
		"turbulence_mps": _bounded_number(snapshot, "turbulence_mps", fallback.turbulence_mps, 0.0, 8.0),
	}


static func _finite_number(snapshot: Dictionary, key: String, fallback: float) -> float:
	var candidate: Variant = snapshot.get(key, fallback)
	if typeof(candidate) != TYPE_FLOAT and typeof(candidate) != TYPE_INT:
		return fallback
	var value := float(candidate)
	return value if is_finite(value) else fallback


static func _bounded_number(snapshot: Dictionary, key: String, fallback: float, minimum: float, maximum: float) -> float:
	return clampf(_finite_number(snapshot, key, fallback), minimum, maximum)


static func _normalized_degrees(snapshot: Dictionary, key: String, fallback: float) -> float:
	return fposmod(_finite_number(snapshot, key, fallback), 360.0)


## Returns a pristine equipment condition snapshot with all wear channels at zero.
static func new_condition() -> Dictionary:
	return {
		"schema_version": CONDITION_SCHEMA_VERSION,
		"wetness": 0.0,
		"salt": 0.0,
		"sun_fade": 0.0,
		"abrasion": 0.0,
	}

## Returns a bounded, schema-valid equipment condition snapshot copied from `snapshot`.
static func sanitize_condition(snapshot: Dictionary) -> Dictionary:
	return {
		"schema_version": CONDITION_SCHEMA_VERSION,
		"wetness": _bounded_number(snapshot, "wetness", 0.0, 0.0, 1.0),
		"salt": _bounded_number(snapshot, "salt", 0.0, 0.0, 1.0),
		"sun_fade": _bounded_number(snapshot, "sun_fade", 0.0, 0.0, 1.0),
		"abrasion": _bounded_number(snapshot, "abrasion", 0.0, 0.0, 1.0),
	}
