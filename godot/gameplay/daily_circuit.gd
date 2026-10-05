class_name DailyCircuit
extends RefCounted

## The Daily Circuit: the Windward Circuit sailed in conditions chosen by the
## UTC date, so every rider gets the same wind and sea on a given day. The
## date seeds the weather provider and picks its start time and the sea.

const ACTIVITY_ID := "daily-circuit"
const COURSE_ID := "windward-circuit"
## Starts of the clear, overcast and after-squall rain phases of
## SimulatedWeatherProvider's cycle, so a lap never runs into the squall.
const WEATHER_START_SECONDS: Array[float] = [0.0, 180.0, 510.0]
## Flat Water, Gentle Chop and Rolling Swell. Big Wave Sets stays a choice
## riders make for themselves.
const SEA_CONDITIONS: Array[int] = [0, 1, 2]


## The UTC date, as YYYY-MM-DD, of a Unix time.
static func date_key(unix_seconds: int) -> String:
	return Time.get_date_string_from_unix_time(unix_seconds)


static func today() -> String:
	return date_key(int(Time.get_unix_time_from_system()))


## Keys the day's best time and ghost, e.g. `windward-circuit@2026-10-05`.
static func record_id(date: String) -> String:
	return "%s@%s" % [COURSE_ID, date]


## The day's weather seed, weather start time and sea condition.
static func conditions(date: String) -> Dictionary:
	var seed := int(date.replace("-", ""))
	var random := RandomNumberGenerator.new()
	random.seed = seed
	return {
		"weather_seed": seed,
		"weather_start_seconds": WEATHER_START_SECONDS[random.randi_range(0, WEATHER_START_SECONDS.size() - 1)],
		"weather": {},
		"sea_condition": SEA_CONDITIONS[random.randi_range(0, SEA_CONDITIONS.size() - 1)],
	}
