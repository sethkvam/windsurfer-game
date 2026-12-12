class_name EquipmentCondition
extends RefCounted

## Tracks gradual board and rig wear across four bounded channels: wetness,
## salt, sun fade, and abrasion. Persists only equipment condition values
## without location or weather-provider data.

const WeatherContractScript := preload("res://world/weather_contract.gd")
const DEFAULT_SAVE_PATH := "user://equipment_condition.json"
const TEMP_SUFFIX := ".tmp"
const BACKUP_SUFFIX := ".bak"

const WET_RISE_BASE_PER_SECOND := 0.025
const WET_RISE_RAIN_PER_SECOND := 0.045
const DRY_BASE_PER_SECOND := 0.0008
const SALT_DEPOSIT_BASE_PER_SECOND := 0.000045
const SALT_DEPOSIT_ACTIVITY_PER_SECOND := 0.00008
const SALT_WASH_BASE_PER_SECOND := 0.0005
const SUN_FADE_BASE_PER_SECOND := 0.000004
const ABRASION_BASE_PER_SECOND := 0.000004

var _condition := WeatherContractScript.new_condition()
# The save on disk could not be read or copied aside, so avoid overwriting it.
var _saves_blocked := false


## Returns a detached copy of the current equipment condition snapshot.
func get_snapshot() -> Dictionary:
	return _condition.duplicate(true)


## Restores all wear channels to pristine zero values and returns the snapshot.
func reset() -> Dictionary:
	_condition = WeatherContractScript.new_condition()
	return get_snapshot()


## Advances wetness, salt, sun fade, and abrasion from `weather` and `activity` over `delta_seconds`.
func update(weather: Dictionary, activity: float, delta_seconds: float) -> Dictionary:
	var delta := maxf(delta_seconds, 0.0) if is_finite(delta_seconds) else 0.0
	if is_zero_approx(delta):
		return get_snapshot()
	var current_weather := WeatherContractScript.sanitize_weather(weather)
	var bounded_activity := clampf(activity, 0.0, 1.0) if is_finite(activity) else 0.0
	var precipitation := float(current_weather.precipitation)
	var humidity := float(current_weather.humidity)
	var sunlight := float(current_weather.sunlight)
	var uv_ratio := float(current_weather.uv_index) / 16.0
	var salt_air := float(current_weather.salt_air)
	var temperature_c := float(current_weather.temperature_c)
	var wind_mps := float(current_weather.wind_mps)

	# Rain saturates the board and rig within seconds. Drying is deliberately
	# slower and responds to warmth, sunlight, air movement, and humidity.
	var wet_target := clampf(precipitation * 1.08 + maxf(humidity - 0.8, 0.0) * 0.4, 0.0, 1.0)
	var wetness := float(_condition.wetness)
	if wet_target > wetness:
		var wet_rate := WET_RISE_BASE_PER_SECOND + precipitation * WET_RISE_RAIN_PER_SECOND + bounded_activity * 0.01
		wetness = move_toward(wetness, wet_target, wet_rate * delta)
	else:
		var drying_weather := (
			DRY_BASE_PER_SECOND
			+ sunlight * 0.0022
			+ maxf(temperature_c - 5.0, 0.0) * 0.00003
			+ wind_mps * 0.000035
		)
		var dry_rate := drying_weather * (1.0 - humidity * 0.65)
		wetness = move_toward(wetness, wet_target, dry_rate * delta)

	# Salt spray and handling leave a slow deposit. Precipitation both suppresses
	# new deposition and washes existing salt, making salt the one wear channel
	# that can recover naturally.
	var salt := float(_condition.salt)
	var deposition_rate := salt_air * (
		SALT_DEPOSIT_BASE_PER_SECOND
		+ bounded_activity * SALT_DEPOSIT_ACTIVITY_PER_SECOND
	) * (1.0 - precipitation * 0.85)
	var wash_rate := precipitation * (SALT_WASH_BASE_PER_SECOND + wetness * 0.001)
	salt = clampf(salt + (deposition_rate - wash_rate) * delta, 0.0, 1.0)

	# UV fading and abrasion are cumulative long-term history. Production rates
	# become noticeable across sessions, and tests can safely accelerate supplied time.
	var dryness := 1.0 - wetness
	var sun_fade_rate := sunlight * uv_ratio * (SUN_FADE_BASE_PER_SECOND + bounded_activity * 0.000004) * (0.5 + dryness * 0.5)
	var abrasion_rate := bounded_activity * (ABRASION_BASE_PER_SECOND + dryness * 0.000004 + salt * 0.000002)
	_condition["wetness"] = wetness
	_condition["salt"] = salt
	_condition["sun_fade"] = clampf(float(_condition.sun_fade) + sun_fade_rate * delta, 0.0, 1.0)
	_condition["abrasion"] = clampf(float(_condition.abrasion) + abrasion_rate * delta, 0.0, 1.0)
	return get_snapshot()


## Atomically writes the sanitized equipment condition to `path`.
func save(path: String = DEFAULT_SAVE_PATH) -> bool:
	if path.is_empty() or _saves_blocked:
		return false
	var absolute_path := ProjectSettings.globalize_path(path)
	var absolute_temp := ProjectSettings.globalize_path(path + TEMP_SUFFIX)
	var absolute_backup := ProjectSettings.globalize_path(path + BACKUP_SUFFIX)
	var directory := absolute_path.get_base_dir()
	if not directory.is_empty():
		var mkdir_error := DirAccess.make_dir_recursive_absolute(directory)
		if mkdir_error != OK and mkdir_error != ERR_ALREADY_EXISTS:
			return false

	var file := FileAccess.open(path + TEMP_SUFFIX, FileAccess.WRITE)
	if file == null:
		return false
	var payload := {
		"schema_version": WeatherContractScript.CONDITION_SCHEMA_VERSION,
		"condition": WeatherContractScript.sanitize_condition(_condition),
	}
	file.store_string(JSON.stringify(payload))
	file.flush()
	file.close()

	# On platforms whose rename replaces an existing file, this is the atomic
	# fast path. The backup path below preserves the old valid file otherwise.
	var rename_error := DirAccess.rename_absolute(absolute_temp, absolute_path)
	if rename_error == OK:
		return true
	if not FileAccess.file_exists(path):
		DirAccess.remove_absolute(absolute_temp)
		return false

	if FileAccess.file_exists(path + BACKUP_SUFFIX):
		DirAccess.remove_absolute(absolute_backup)
	if DirAccess.rename_absolute(absolute_path, absolute_backup) != OK:
		DirAccess.remove_absolute(absolute_temp)
		return false
	if DirAccess.rename_absolute(absolute_temp, absolute_path) != OK:
		DirAccess.rename_absolute(absolute_backup, absolute_path)
		DirAccess.remove_absolute(absolute_temp)
		return false
	DirAccess.remove_absolute(absolute_backup)
	return true


## Loads equipment condition from `path`, resetting to pristine and setting aside unreadable saves.
func load(path: String = DEFAULT_SAVE_PATH) -> bool:
	reset()
	_saves_blocked = false
	if path.is_empty() or not FileAccess.file_exists(path):
		return false
	if _load_existing(path):
		return true
	# The file exists but is unreadable (corrupt, newer schema): keep a copy
	# before the next autosave writes pristine equipment over it, and if even
	# that fails, leave the original alone for this session.
	var copied := DirAccess.copy_absolute(ProjectSettings.globalize_path(path), ProjectSettings.globalize_path(path + ".rejected"))
	_saves_blocked = copied != OK
	return false


func _load_existing(path: String) -> bool:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return false
	var parser := JSON.new()
	var parse_error := parser.parse(file.get_as_text())
	file.close()
	if parse_error != OK:
		return false
	var parsed: Variant = parser.data
	if not parsed is Dictionary:
		return false
	var payload := parsed as Dictionary
	if not _is_schema(payload.get("schema_version")):
		return false
	var raw_condition: Variant = payload.get("condition")
	if not raw_condition is Dictionary or not _is_valid_condition(raw_condition as Dictionary):
		return false
	_condition = WeatherContractScript.sanitize_condition(raw_condition as Dictionary)
	return true


# Reads a save schema number without trusting its JSON value type.
static func _is_schema(value: Variant) -> bool:
	return typeof(value) in [TYPE_INT, TYPE_FLOAT] and int(value) == WeatherContractScript.CONDITION_SCHEMA_VERSION


func _is_valid_condition(candidate: Dictionary) -> bool:
	if not _is_schema(candidate.get("schema_version")):
		return false
	for key in ["wetness", "salt", "sun_fade", "abrasion"]:
		if not candidate.has(key) or typeof(candidate[key]) not in [TYPE_INT, TYPE_FLOAT]:
			return false
		if not is_finite(float(candidate[key])):
			return false
	return true
