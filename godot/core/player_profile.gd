class_name PlayerProfile
extends RefCounted

## Local-only progression and Rider Lab persistence. The schema intentionally
## contains no identity, account, network, or provider fields.

signal changed(snapshot: Dictionary)

const GameSettingsScript := preload("res://core/game_settings.gd")
const PersonalRecordsScript := preload("res://core/personal_records.gd")

const SCHEMA_VERSION := 1
const DEFAULT_PATH := "user://player_profile.json"
const TEMP_SUFFIX := ".tmp"
const BACKUP_SUFFIX := ".bak"
const REJECTED_SUFFIX := ".rejected"
## Days of Daily Circuit bests kept in `course_best_seconds`.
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
## The profile on disk could not be read and could not be copied aside, so
## this session must not overwrite it.
var _saves_blocked := false
## Set by _typed when a value being sanitized had the wrong type and fell back.
var _fell_back := false


func _init(path: String = DEFAULT_PATH, autosave := true) -> void:
	_path = path
	_autosave = autosave
	_profile = _default_profile()


func snapshot() -> Dictionary:
	return _profile.duplicate(true)


func reset() -> Dictionary:
	_profile = _default_profile()
	_publish_change()
	return snapshot()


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


## Path an unreadable profile (corrupt, newer schema, or holding wrong-typed
## values) is copied to before this session's data can be saved over it.
func rejected_path() -> String:
	return _path + REJECTED_SUFFIX


## A profile that exists but could not be read, or not all of it, is not a
## fresh start: keep a copy, and if even that fails, leave the original alone
## for this session.
func _keep_unreadable_profile() -> void:
	if _path.is_empty() or not FileAccess.file_exists(_path):
		return
	var copied := DirAccess.copy_absolute(ProjectSettings.globalize_path(_path), ProjectSettings.globalize_path(rejected_path()))
	_saves_blocked = copied != OK


func save() -> bool:
	if _path.is_empty() or _saves_blocked:
		return false
	var absolute_path := ProjectSettings.globalize_path(_path)
	var absolute_temp := ProjectSettings.globalize_path(_path + TEMP_SUFFIX)
	var absolute_backup := ProjectSettings.globalize_path(_path + BACKUP_SUFFIX)
	var directory := absolute_path.get_base_dir()
	if not directory.is_empty():
		var mkdir_error := DirAccess.make_dir_recursive_absolute(directory)
		if mkdir_error != OK and mkdir_error != ERR_ALREADY_EXISTS:
			return false

	var file := FileAccess.open(_path + TEMP_SUFFIX, FileAccess.WRITE)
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
	if FileAccess.file_exists(_path + BACKUP_SUFFIX):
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


func update_settings(settings: Dictionary) -> bool:
	var next_settings := _sanitize_settings(settings, _profile.settings)
	if next_settings == _profile.settings:
		return false
	_profile.settings = next_settings
	_publish_change()
	return true


## Also advances the lap challenge. Reports progress changes or a best change
## beyond is_equal_approx; the best-result comparison itself remains strict.
func observe_lap(course_id: String, lap_seconds: float) -> bool:
	var clean_id := course_id.strip_edges()
	if clean_id.is_empty() or not PersonalRecordsScript.is_valid_result(lap_seconds):
		return false
	var bests: Dictionary = _profile.records.course_best_seconds
	var old_best := float(bests.get(clean_id, 0.0))
	var challenge: Dictionary = _profile.challenges["first-three-laps"]
	var old_progress := int(challenge.progress)
	if PersonalRecordsScript.is_better(lap_seconds, old_best):
		bests[clean_id] = lap_seconds
		_drop_old_daily_records(bests, clean_id)
	_advance_challenge("first-three-laps", 1)
	if is_equal_approx(old_best, float(bests.get(clean_id, 0.0))) and old_progress == int(challenge.progress):
		return false
	_publish_change()
	return true


## Keeps a passed Skill trial's score when it beats the stored one. Returns
## true for a new best.
func observe_skill_trial(trial_id: String, score: float, higher_is_better: bool) -> bool:
	var clean_id := trial_id.strip_edges()
	if clean_id.is_empty() or not PersonalRecordsScript.is_valid_result(score):
		return false
	var bests: Dictionary = _profile.records.skill_trial_bests
	var old_best := float(bests.get(clean_id, 0.0))
	if not PersonalRecordsScript.is_better(score, old_best, higher_is_better):
		return false
	bests[clean_id] = score
	_publish_change()
	return true


func observe_trick_score(score: int) -> bool:
	if score <= 0:
		return false
	var old_high := int(_profile.records.freestyle_high_score)
	_profile.records.freestyle_high_score = maxi(int(_profile.records.freestyle_high_score), score)
	var challenge: Dictionary = _profile.challenges["freestyle-1500"]
	var old_progress := int(challenge.progress)
	challenge.progress = mini(int(challenge.target), maxi(int(challenge.progress), score))
	_complete_if_ready(challenge)
	if old_high == int(_profile.records.freestyle_high_score) and old_progress == int(challenge.progress):
		return false
	_publish_change()
	return true


func observe_recovery() -> bool:
	var challenge: Dictionary = _profile.challenges["recover-three-times"]
	var old_progress := int(challenge.progress)
	_advance_challenge("recover-three-times", 1)
	if old_progress == int(challenge.progress):
		return false
	_publish_change()
	return true


## Daily records (`<course>@<YYYY-MM-DD>`) keep only the most recent
## DAILY_RECORDS_KEPT days per course; ISO dates sort by day.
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
	_complete_if_ready(challenge)


func _complete_if_ready(challenge: Dictionary) -> void:
	if int(challenge.progress) < int(challenge.target):
		return
	challenge.completed = true
	var reward_id := str(challenge.reward_id)
	if reward_id not in _profile.cosmetic_unlock_ids:
		_profile.cosmetic_unlock_ids.append(reward_id)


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
	if typeof(candidate.get("schema_version")) not in [TYPE_INT, TYPE_FLOAT]:
		return {}
	if int(candidate.schema_version) != SCHEMA_VERSION:
		return {}
	return candidate


func _sanitize_profile(candidate: Dictionary) -> Dictionary:
	var clean := _default_profile()
	var records: Variant = candidate.get("records")
	if records is Dictionary:
		clean.records.freestyle_high_score = maxi(int(_typed(records.get("freestyle_high_score", 0), 0)), 0)
		var bests: Variant = records.get("course_best_seconds")
		if bests is Dictionary:
			for raw_course_id in bests:
				var course_id := str(raw_course_id).strip_edges()
				var seconds := float(_typed(bests[raw_course_id], 0.0))
				if not course_id.is_empty() and PersonalRecordsScript.is_valid_result(seconds):
					clean.records.course_best_seconds[course_id] = seconds
		# Profiles saved before Skill trials simply have no trial bests yet.
		var trial_bests: Variant = records.get("skill_trial_bests")
		if trial_bests is Dictionary:
			for raw_trial_id in trial_bests:
				var trial_id := str(raw_trial_id).strip_edges()
				var score := float(_typed(trial_bests[raw_trial_id], 0.0))
				if not trial_id.is_empty() and PersonalRecordsScript.is_valid_result(score):
					clean.records.skill_trial_bests[trial_id] = score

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
				_complete_loaded_challenge(clean, challenge)

	var unlocks: Variant = candidate.get("cosmetic_unlock_ids")
	if unlocks is Array:
		for value in unlocks:
			var cosmetic_id := str(value)
			if cosmetic_id in COSMETIC_IDS and cosmetic_id not in clean.cosmetic_unlock_ids:
				clean.cosmetic_unlock_ids.append(cosmetic_id)
	for challenge in clean.challenges.values():
		_complete_loaded_challenge(clean, challenge)
	return clean


func _complete_loaded_challenge(profile: Dictionary, challenge: Dictionary) -> void:
	if int(challenge.progress) < int(challenge.target):
		return
	challenge.completed = true
	var reward_id := str(challenge.reward_id)
	if reward_id not in profile.cosmetic_unlock_ids:
		profile.cosmetic_unlock_ids.append(reward_id)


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
	clean.reduced_motion = bool(clean.reduced_motion)
	clean.camera_shake = bool(clean.camera_shake)
	clean.controller_rumble = bool(clean.controller_rumble)
	clean.high_readability = bool(clean.high_readability)
	clean.instrumented_hud = bool(clean.instrumented_hud)
	var volume := float(clean.master_volume)
	clean.master_volume = 0.8 if is_nan(volume) or is_inf(volume) else clampf(volume, 0.0, 1.0)
	clean.outfit_style = clampi(int(clean.outfit_style), 0, GameSettingsScript.OUTFIT_NAMES.size() - 1)
	clean.helmet_style = clampi(int(clean.helmet_style), 0, GameSettingsScript.HELMET_NAMES.size() - 1)
	clean.skin_tone = clampi(int(clean.skin_tone), 0, GameSettingsScript.SKIN_TONE_NAMES.size() - 1)
	clean.board_livery = clampi(int(clean.board_livery), 0, GameSettingsScript.BOARD_LIVERY_NAMES.size() - 1)
	clean.sail_livery = clampi(int(clean.sail_livery), 0, GameSettingsScript.SAIL_LIVERY_NAMES.size() - 1)
	return clean


## `value` when it has `fallback`'s type (any number stands in for a number),
## else `fallback`, noting in _fell_back that a value was replaced.
func _typed(value: Variant, fallback: Variant) -> Variant:
	var numbers := [TYPE_INT, TYPE_FLOAT]
	if typeof(value) == typeof(fallback) or (typeof(value) in numbers and typeof(fallback) in numbers):
		return value
	_fell_back = true
	return fallback
