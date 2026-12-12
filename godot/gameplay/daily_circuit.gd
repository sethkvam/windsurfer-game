class_name DailyCircuit
extends RefCounted

## The Daily Circuit: one of the courses, sailed in conditions chosen by the
## UTC date, so every rider gets the same course, wind and sea on a given day.
## The courses take turns day by day, and the date seeds the weather provider
## and picks its start time and sea condition.

const CourseCatalogScript := preload("res://gameplay/courses/course_catalog.gd")
## Activity identifier used by ActivityCatalog and ActivityDirector.
const ACTIVITY_ID := "daily-circuit"
## Starts of the clear, overcast and after-squall rain phases of
## SimulatedWeatherProvider's cycle, so a lap never runs into the squall.
const WEATHER_START_SECONDS: Array[float] = [0.0, 180.0, 510.0]
## Flat Water, Gentle Chop and Rolling Swell. Big Wave Sets stays a choice
## riders make for themselves.
const SEA_CONDITIONS: Array[int] = [0, 1, 2]
## Dawn, golden hour and dusk: the day's session never sails at plain midday.
const TIMES_OF_DAY: Array[int] = [1, 2, 3]


## Returns the UTC date string (YYYY-MM-DD) for `unix_seconds`.
static func date_key(unix_seconds: int) -> String:
	return Time.get_date_string_from_unix_time(unix_seconds)


## Returns today's UTC date string (YYYY-MM-DD).
static func today() -> String:
	return date_key(int(Time.get_unix_time_from_system()))


## The day's course: the catalog's courses in turn, one per UTC day.
static func course(date: String) -> CourseDefinition:
	var day := int(Time.get_unix_time_from_datetime_string(date) / 86400)
	return CourseCatalogScript.ALL[posmod(day, CourseCatalogScript.ALL.size())]


## Keys the day's best time and ghost, e.g. `windward-circuit@2026-10-05`.
static func record_id(date: String) -> String:
	return "%s@%s" % [course(date).id, date]


## Returns the day's weather seed, weather start time, sea condition, time of
## day, and wind-shift pattern (one of WindField.SHIFT_PATTERNS, never steady).
static func conditions(date: String) -> Dictionary:
	var weather_seed := int(date.replace("-", ""))
	var random := RandomNumberGenerator.new()
	random.seed = weather_seed
	var weather_start: float = WEATHER_START_SECONDS[random.randi_range(0, WEATHER_START_SECONDS.size() - 1)]
	var sea: int = SEA_CONDITIONS[random.randi_range(0, SEA_CONDITIONS.size() - 1)]
	var result := {
		"weather_seed": weather_seed,
		"weather_start_seconds": weather_start,
		"weather": {},
		"sea_condition": sea,
	}
	# Drawn after the wind and sea, in the order they were added, so each
	# addition left every earlier day's conditions unchanged.
	result.time_of_day = TIMES_OF_DAY[random.randi_range(0, TIMES_OF_DAY.size() - 1)]
	result.shift_pattern = random.randi_range(WindField.SHIFT_OSCILLATING, WindField.SHIFT_PATTERNS.size() - 1)
	return result
