class_name WeatherContract
extends RefCounted

## Provider-neutral presentation weather. A future opt-in live provider must
## return this same bounded snapshot and never become a sailing-physics input.

const WEATHER_SCHEMA_VERSION := 1
const CONDITION_SCHEMA_VERSION := 1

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
		"wind_mps": 8.0,
	}

static func sanitize_weather(snapshot: Dictionary) -> Dictionary:
	var fallback := default_weather()
	return {
		"schema_version": WEATHER_SCHEMA_VERSION,
		"source": str(snapshot.get("source", fallback.source)),
		"condition_name": str(snapshot.get("condition_name", fallback.condition_name)),
		"precipitation": clampf(float(snapshot.get("precipitation", fallback.precipitation)), 0.0, 1.0),
		"humidity": clampf(float(snapshot.get("humidity", fallback.humidity)), 0.0, 1.0),
		"sunlight": clampf(float(snapshot.get("sunlight", fallback.sunlight)), 0.0, 1.0),
		"uv_index": clampf(float(snapshot.get("uv_index", fallback.uv_index)), 0.0, 16.0),
		"salt_air": clampf(float(snapshot.get("salt_air", fallback.salt_air)), 0.0, 1.0),
		"temperature_c": clampf(float(snapshot.get("temperature_c", fallback.temperature_c)), -30.0, 55.0),
		"wind_mps": clampf(float(snapshot.get("wind_mps", fallback.wind_mps)), 0.0, 45.0),
	}

static func new_condition() -> Dictionary:
	return {
		"schema_version": CONDITION_SCHEMA_VERSION,
		"wetness": 0.0,
		"salt": 0.0,
		"sun_fade": 0.0,
		"abrasion": 0.0,
	}

static func sanitize_condition(snapshot: Dictionary) -> Dictionary:
	return {
		"schema_version": CONDITION_SCHEMA_VERSION,
		"wetness": clampf(float(snapshot.get("wetness", 0.0)), 0.0, 1.0),
		"salt": clampf(float(snapshot.get("salt", 0.0)), 0.0, 1.0),
		"sun_fade": clampf(float(snapshot.get("sun_fade", 0.0)), 0.0, 1.0),
		"abrasion": clampf(float(snapshot.get("abrasion", 0.0)), 0.0, 1.0),
	}
