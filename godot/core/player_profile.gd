class_name PlayerProfile
extends RefCounted

## Local-only progression, records, settings, and Rider Lab persistence.
## The schema contains no identity, account, network, or provider fields.

## Emitted with a detached profile snapshot whenever records, settings, or challenges change.
signal changed(snapshot: Dictionary)

const GameSettingsScript := preload("res://core/game_settings.gd")

const SCHEMA_VERSION := 1
const DEFAULT_PATH := "user://player_profile.json"
const TEMP_SUFFIX := ".tmp"
const BACKUP_SUFFIX := ".bak"
const REJECTED_SUFFIX := ".rejected"
## Maximum number of Daily Circuit bests retained per course in `course_best_seconds`.
const DAILY_RECORDS_KEPT := 7

const SETTINGS_DEFAULTS := {
	"art_style": 0,
	"graphics_quality": 1,
	# The kit (see Kit).
	"sailing_realism": Kit.DEFAULT_REALISM,
	"sail_size": Kit.DEFAULT_SAIL_SIZE,
	"board_type": BoardTypes.DEFAULT_BOARD,
	"sea_condition": 2,
	"time_of_day": 0,
	"camera_view": 0,
	"reduced_motion": false,
	"camera_shake": true,
	"controller_rumble": true,
	"high_readability": true,
	"instrumented_hud": false,
	"master_volume": 0.8,
	"outfit_style": 0,
	"helmet_style": 0,
	"skin_tone": 1,
	"board_livery": 0,
	"sail_livery": 0,
	"control_strip": 0,
	"coaching_hints": true,
	"freeride_wind": FreerideWind.CHANGING,
}

const BASE_COSMETIC_IDS := [
	"outfit:ocean-pro",
	"outfit:sunset-heat",
	"outfit:storm-tech",
	"helmet:solar", "helmet:aqua", "helmet:carbon", "helmet:none",
	"skin-tone:deep", "skin-tone:warm", "skin-tone:tan", "skin-tone:light",
	"board:pearl-current", "board:coral-flash", "board:night-voltage",
	"sail:signal-coral", "sail:pacific-blue", "sail:solar-gold",
]

const COSMETIC_IDS := [
	"outfit:ocean-pro", "outfit:sunset-heat", "outfit:storm-tech", "outfit:retro-wave",
	"helmet:solar", "helmet:aqua", "helmet:carbon", "helmet:none",
	"skin-tone:deep", "skin-tone:warm", "skin-tone:tan", "skin-tone:light",
	"board:pearl-current", "board:coral-flash", "board:aqua-circuit", "board:night-voltage",
	"sail:signal-coral", "sail:pacific-blue", "sail:solar-gold", "sail:ultraviolet",
]

const CHALLENGE_DEFINITIONS := {
	"first-three-laps": {
		"description": "Complete three course laps.",
		"event": "lap_completed",
		"target": 3,
		"reward_id": "outfit:retro-wave",
	},
	"freestyle-1500": {
		"description": "Earn 1,500 total freestyle points.",
		"event": "trick_score",
		"target": 1500,
		"reward_id": "board:aqua-circuit",
	},
	"recover-three-times": {
		"description": "Recover the board three times.",
		"event": "recovery",
		"target": 3,
		"reward_id": "sail:ultraviolet",
	},
}

var _path: String
var _autosave: bool
var _profile: Dictionary
# True when the profile on disk could not be read or copied aside, so this session must not overwrite it.
var _saves_blocked := false
# Set by _typed() when a sanitized value had the wrong type and fell back.
var _fell_back := false


func _init(path: String = DEFAULT_PATH, autosave := true) -> void:
	_path = path
	_autosave = autosave
	_profile = _default_profile()


## Returns a deep copy of the current profile state.
func snapshot() -> Dictionary:
	return _profile.duplicate(true)


## Resets the profile to default records, settings, challenges, and base unlocks.
func reset() -> Dictionary:
	_profile = _default_profile()
	_publish_change()
	return snapshot()


## Loads the profile from disk (falling back to the backup copy), sanitizes all
## fields, and emits changed. Returns false when no readable profile was found.
func load() -> bool:
	_profile = _default_profile()
	_saves_blocked = false
	var loaded := _read_profile(_path)
	if loaded.is_empty():
		loaded = _read_profile(_path + BACKUP_SUFFIX)
	if loaded.is_empty():
		_keep_unreadable_profile()
		changed.emit(snapshot())
		return false
	_fell_back = false
	_profile = _sanitize_profile(loaded)
	if _fell_back:
		_keep_unreadable_profile()
	changed.emit(snapshot())
	return true


## Returns the path where an unreadable or partially rejected profile is copied
## before this session's data can overwrite the original file.
func rejected_path() -> String:
	return _path + REJECTED_SUFFIX


# Preserves an unreadable or partially fallback-loaded profile before any save
# can overwrite it. If copying fails, saves stay blocked for this session.
func _keep_unreadable_profile() -> void:
	if _path.is_empty() or not FileAccess.file_exists(_path):
		return
	var copied := DirAccess.copy_absolute(ProjectSettings.globalize_path(_path), ProjectSettings.globalize_path(rejected_path()))
	_saves_blocked = copied != OK


## Writes the profile atomically using a temporary file and backup swap.
func save() -> bool:
	if _path.is_empty() or _saves_blocked:
		return false
	var temp_path := _path + TEMP_SUFFIX
	var backup_path := _path + BACKUP_SUFFIX
	var absolute_path := ProjectSettings.globalize_path(_path)
	var absolute_temp := absolute_path + TEMP_SUFFIX
	var absolute_backup := absolute_path + BACKUP_SUFFIX
	var directory := absolute_path.get_base_dir()
	if not directory.is_empty():
		var mkdir_error := DirAccess.make_dir_recursive_absolute(directory)
		if mkdir_error != OK and mkdir_error != ERR_ALREADY_EXISTS:
			return false

	var file := FileAccess.open(temp_path, FileAccess.WRITE)
	if file == null:
		return false
	file.store_string(JSON.stringify(_profile, "\t"))
	file.flush()
	file.close()

	# Rename is atomic when the platform permits replacement. Otherwise keep the
	# old valid payload as a backup until the temporary payload is in place.
	if DirAccess.rename_absolute(absolute_temp, absolute_path) == OK:
		return true
	if not FileAccess.file_exists(_path):
		DirAccess.remove_absolute(absolute_temp)
		return false
	if FileAccess.file_exists(backup_path):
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


## Sanitizes and persists updated settings. Returns true if any setting changed.
func update_settings(settings: Dictionary) -> bool:
	var next_settings := _sanitize_settings(settings, _profile.settings)
	if next_settings == _profile.settings:
		return false
	_profile.settings = next_settings
	_publish_change()
	return true


## Records a completed course lap and advances the lap challenge.
## Reports true when challenge progress changes or the best time changes beyond is_equal_approx.
func observe_lap(course_id: String, lap_seconds: float) -> bool:
	var clean_id := course_id.strip_edges()
	if clean_id.is_empty() or not PersonalRecords.is_valid_result(lap_seconds):
		return false
	var bests: Dictionary = _profile.records.course_best_seconds
	var old_best := float(bests.get(clean_id, 0.0))
	var challenge: Dictionary = _profile.challenges["first-three-laps"]
	var old_progress := int(challenge.progress)
	if PersonalRecords.is_better(lap_seconds, old_best):
		bests[clean_id] = lap_seconds
		_drop_old_daily_records(bests, clean_id)
	_advance_challenge("first-three-laps", 1)
	if is_equal_approx(old_best, float(bests.get(clean_id, 0.0))) and old_progress == int(challenge.progress):
		return false
	_publish_change()
	return true


## Records a passing Skill trial score when it beats the stored best.
## Returns true when a new personal best is stored.
func observe_skill_trial(trial_id: String, score: float, higher_is_better: bool) -> bool:
	var clean_id := trial_id.strip_edges()
	if clean_id.is_empty() or not PersonalRecords.is_valid_result(score):
		return false
	var bests: Dictionary = _profile.records.skill_trial_bests
	var old_best := float(bests.get(clean_id, 0.0))
	if not PersonalRecords.is_better(score, old_best, higher_is_better):
		return false
	bests[clean_id] = score
	_publish_change()
	return true


## Records a freestyle session score and updates the freestyle high score and challenge.
func observe_trick_score(score: int) -> bool:
	if score <= 0:
		return false
	var old_high := int(_profile.records.freestyle_high_score)
	_profile.records.freestyle_high_score = maxi(int(_profile.records.freestyle_high_score), score)
	var challenge: Dictionary = _profile.challenges["freestyle-1500"]
	var old_progress := int(challenge.progress)
	challenge.progress = mini(int(challenge.target), maxi(int(challenge.progress), score))
	_complete_challenge(_profile, challenge)
	if old_high == int(_profile.records.freestyle_high_score) and old_progress == int(challenge.progress):
		return false
	_publish_change()
	return true


## Records a finished Freeride session's top speed (m/s) and longest plane
## (seconds). Returns which of them set a new best, as
## {"top_speed": bool, "longest_plane": bool}.
func observe_freeride_session(top_speed_mps: float, longest_plane_seconds: float) -> Dictionary:
	var records: Dictionary = _profile.records
	var new_bests := {"top_speed": false, "longest_plane": false}
	for entry in [["top_speed", "freeride_top_speed_mps", top_speed_mps], ["longest_plane", "freeride_longest_plane_seconds", longest_plane_seconds]]:
		var result := float(entry[2])
		if PersonalRecords.is_valid_result(result) and PersonalRecords.is_better(result, float(records[entry[1]]), true):
			records[entry[1]] = result
			new_bests[entry[0]] = true
	if new_bests.values().has(true):
		_publish_change()
	return new_bests


## Records the named moves (TrickController.NAMED_MOVES) in a landed trick's
## label, such as "Forward Loop + Sail Grab". Returns true when one is new.
func observe_landed_trick(label: String) -> bool:
	var landed: Array = _profile.records.landed_moves
	var added := false
	for move_label in _named_moves_in(label):
		if move_label not in landed:
			landed.append(move_label)
			added = true
	if added:
		_publish_change()
	return added


## Records a completed wipeout recovery and advances the recovery challenge.
func observe_recovery() -> bool:
	var challenge: Dictionary = _profile.challenges["recover-three-times"]
	var old_progress := int(challenge.progress)
	_advance_challenge("recover-three-times", 1)
	if old_progress == int(challenge.progress):
		return false
	_publish_change()
	return true


# Daily records (`<course>@<YYYY-MM-DD>`) keep only the most recent
# DAILY_RECORDS_KEPT days per course, relying on ISO date sorting.
func _drop_old_daily_records(bests: Dictionary, record_id: String) -> void:
	if not "@" in record_id:
		return
	var prefix := record_id.get_slice("@", 0) + "@"
	var days: Array = bests.keys().filter(func(key: Variant) -> bool: return str(key).begins_with(prefix))
	days.sort()
	for index in maxi(days.size() - DAILY_RECORDS_KEPT, 0):
		bests.erase(days[index])


func _publish_change() -> void:
	if _autosave:
		save()
	changed.emit(snapshot())


func _advance_challenge(challenge_id: String, amount: int) -> void:
	var challenge: Dictionary = _profile.challenges[challenge_id]
	challenge.progress = mini(int(challenge.target), int(challenge.progress) + maxi(amount, 0))
	_complete_challenge(_profile, challenge)


func _complete_challenge(profile: Dictionary, challenge: Dictionary) -> void:
	if int(challenge.progress) < int(challenge.target):
		return
	challenge.completed = true
	var reward_id := str(challenge.reward_id)
	if reward_id not in profile.cosmetic_unlock_ids:
		profile.cosmetic_unlock_ids.append(reward_id)


func _default_profile() -> Dictionary:
	var challenges := {}
	for challenge_id in CHALLENGE_DEFINITIONS:
		var challenge: Dictionary = CHALLENGE_DEFINITIONS[challenge_id].duplicate(true)
		challenge.progress = 0
		challenge.completed = false
		challenges[challenge_id] = challenge
	return {
		"schema_version": SCHEMA_VERSION,
		"records": {
			"course_best_seconds": {},
			"freestyle_high_score": 0,
			# Best passing score per Skill trial id: exit speed in m/s or seconds.
			"skill_trial_bests": {},
			# Freeride session bests: top speed in m/s and longest plane in seconds.
			"freeride_top_speed_mps": 0.0,
			"freeride_longest_plane_seconds": 0.0,
			# Named freestyle moves landed at least once, which retire their
			# coaching prompts (MoveCoach).
			"landed_moves": [],
		},
		"settings": SETTINGS_DEFAULTS.duplicate(true),
		"challenges": challenges,
		"cosmetic_unlock_ids": BASE_COSMETIC_IDS.duplicate(),
	}


func _read_profile(path: String) -> Dictionary:
	if path.is_empty() or not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var parser := JSON.new()
	var parse_error := parser.parse(file.get_as_text())
	file.close()
	if parse_error != OK or not parser.data is Dictionary:
		return {}
	var candidate := parser.data as Dictionary
	var version: Variant = candidate.get("schema_version")
	if not (version is int or version is float):
		return {}
	if int(version) != SCHEMA_VERSION:
		return {}
	return candidate


func _sanitize_record_map(raw_map: Variant) -> Dictionary:
	var clean := {}
	if raw_map is Dictionary:
		for raw_id in raw_map:
			var record_id := str(raw_id).strip_edges()
			var value := float(_typed(raw_map[raw_id], 0.0))
			if not record_id.is_empty() and PersonalRecords.is_valid_result(value):
				clean[record_id] = value
	return clean


func _sanitize_profile(candidate: Dictionary) -> Dictionary:
	var clean := _default_profile()
	var records: Variant = candidate.get("records")
	if records is Dictionary:
		clean.records.freestyle_high_score = maxi(int(_typed(records.get("freestyle_high_score", 0), 0)), 0)
		clean.records.course_best_seconds = _sanitize_record_map(records.get("course_best_seconds"))
		# Profiles saved before Skill trials simply have no trial bests yet.
		clean.records.skill_trial_bests = _sanitize_record_map(records.get("skill_trial_bests"))
		# Profiles saved before Freeride session bests load them at zero.
		for key in ["freeride_top_speed_mps", "freeride_longest_plane_seconds"]:
			var best := float(_typed(records.get(key, 0.0), 0.0))
			clean.records[key] = best if PersonalRecords.is_valid_result(best) else 0.0
		# Profiles saved before move prompts have landed no moves yet.
		var landed: Variant = records.get("landed_moves")
		if landed is Array:
			for value in landed:
				for move_label in _named_moves_in(str(value)):
					if move_label not in clean.records.landed_moves:
						clean.records.landed_moves.append(move_label)

	var settings: Variant = candidate.get("settings")
	if settings is Dictionary:
		clean.settings = _sanitize_settings(settings, clean.settings)

	var challenges: Variant = candidate.get("challenges")
	if challenges is Dictionary:
		for challenge_id in clean.challenges:
			var saved: Variant = challenges.get(challenge_id)
			if saved is Dictionary:
				var challenge: Dictionary = clean.challenges[challenge_id]
				challenge.progress = clampi(int(_typed(saved.get("progress", 0), 0)), 0, int(challenge.target))

	var unlocks: Variant = candidate.get("cosmetic_unlock_ids")
	if unlocks is Array:
		for value in unlocks:
			var cosmetic_id := str(value)
			if cosmetic_id in COSMETIC_IDS and cosmetic_id not in clean.cosmetic_unlock_ids:
				clean.cosmetic_unlock_ids.append(cosmetic_id)
	for challenge in clean.challenges.values():
		_complete_challenge(clean, challenge)
	return clean


func _sanitize_settings(candidate: Dictionary, fallback: Dictionary) -> Dictionary:
	var clean: Dictionary = fallback.duplicate(true)
	for key in SETTINGS_DEFAULTS:
		if candidate.has(key):
			clean[key] = _typed(candidate[key], clean[key])
	clean.art_style = clampi(int(clean.art_style), 0, GameSettingsScript.ART_STYLE_NAMES.size() - 1)
	clean.graphics_quality = clampi(int(clean.graphics_quality), 0, GameSettingsScript.GRAPHICS_NAMES.size() - 1)
	clean.sea_condition = clampi(int(clean.sea_condition), 0, WaveSurface.SEA_GAINS.size() - 1)
	clean.camera_view = clampi(int(clean.camera_view), 0, GameSettingsScript.CAMERA_NAMES.size() - 1)
	clean.time_of_day = TimeOfDay.clamp_preset(int(clean.time_of_day))
	clean.merge(Kit.from_dict(clean).to_dict(), true)
	var volume := float(clean.master_volume)
	clean.master_volume = clampf(volume, 0.0, 1.0) if is_finite(volume) else 0.8
	clean.outfit_style = clampi(int(clean.outfit_style), 0, GameSettingsScript.OUTFIT_NAMES.size() - 1)
	clean.helmet_style = clampi(int(clean.helmet_style), 0, GameSettingsScript.HELMET_NAMES.size() - 1)
	clean.skin_tone = clampi(int(clean.skin_tone), 0, GameSettingsScript.SKIN_TONE_NAMES.size() - 1)
	clean.board_livery = clampi(int(clean.board_livery), 0, GameSettingsScript.BOARD_LIVERY_NAMES.size() - 1)
	clean.sail_livery = clampi(int(clean.sail_livery), 0, GameSettingsScript.SAIL_LIVERY_NAMES.size() - 1)
	clean.control_strip = clampi(int(clean.control_strip), 0, GameSettingsScript.CONTROL_STRIP_NAMES.size() - 1)
	clean.freeride_wind = FreerideWind.clamp_choice(int(clean.freeride_wind))
	return clean


# The TrickController.NAMED_MOVES labels among a trick label's " + " parts.
static func _named_moves_in(label: String) -> Array[String]:
	var moves: Array[String] = []
	for part in label.split(" + ", false):
		for move: Dictionary in TrickController.NAMED_MOVES:
			var move_label := str(move.label)
			if part.strip_edges() == move_label and move_label not in moves:
				moves.append(move_label)
	return moves


# Returns value when it matches fallback's type (treating int and float as
# interchangeable numbers), else returns fallback and sets _fell_back.
func _typed(value: Variant, fallback: Variant) -> Variant:
	if typeof(value) == typeof(fallback) or ((value is int or value is float) and (fallback is int or fallback is float)):
		return value
	_fell_back = true
	return fallback
