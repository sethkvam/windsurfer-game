class_name ProfileDirector
extends Node

## Runtime adapter between the local-only profile, canonical gameplay events,
## GameSettings, cosmetic selection, and the presentation-only progress HUD.

const PlayerProfileScript := preload("res://core/player_profile.gd")
const DailyCircuitScript := preload("res://gameplay/daily_circuit.gd")
const SkillTrialDirectorScript := preload("res://gameplay/skill_trial_director.gd")

const COSMETIC_OPTIONS := {
	"outfit": ["outfit:ocean-pro", "outfit:sunset-heat", "outfit:storm-tech", "outfit:retro-wave"],
	"board": ["board:pearl-current", "board:coral-flash", "board:aqua-circuit", "board:night-voltage"],
	"sail": ["sail:signal-coral", "sail:pacific-blue", "sail:solar-gold", "sail:ultraviolet"],
}
const SETTING_KEYS := {"outfit": "outfit_style", "board": "board_livery", "sail": "sail_livery"}
const CHALLENGE_TITLES := {
	"first-three-laps": "Circuit Regular",
	"freestyle-1500": "Flow Builder",
	"recover-three-times": "Back On Board",
}

var profile: RefCounted

var _profile_hud: Node
var _activity_hud: Node
var _course_director: Node
var _persistence_enabled := true
var _restoring := false
var _recovery_in_progress := false


func configure(
	profile_hud: Node,
	activity_hud: Node,
	course_director: Node,
	save_path: String = PlayerProfileScript.DEFAULT_PATH,
	persistence_enabled: bool = true
) -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_profile_hud = profile_hud
	_activity_hud = activity_hud
	_course_director = course_director
	_persistence_enabled = persistence_enabled and not save_path.is_empty()
	profile = PlayerProfileScript.new(save_path, _persistence_enabled)
	profile.changed.connect(_on_profile_changed)
	if _persistence_enabled:
		profile.load()
	_restore_runtime(profile.snapshot())
	_connect_runtime()
	_refresh_activity_notes(profile.snapshot())


func snapshot() -> Dictionary:
	return profile.snapshot() if profile != null else {}


func cycle_cosmetic(kind: String) -> bool:
	if profile == null or not COSMETIC_OPTIONS.has(kind):
		return false
	var settings := _settings()
	if settings == null:
		return false
	var options: Array = COSMETIC_OPTIONS[kind]
	var setting_key := str(SETTING_KEYS[kind])
	var current := clampi(int(settings.get(setting_key)), 0, options.size() - 1)
	var unlocked: Array = profile.snapshot().cosmetic_unlock_ids
	for offset in range(1, options.size() + 1):
		var next := wrapi(current + offset, 0, options.size())
		if str(options[next]) in unlocked:
			_set_cosmetic_index(settings, kind, next)
			return true
	return false


## Saves a passed Skill trial's score; true when it is a new best.
func observe_skill_trial(trial_id: String, score: float) -> bool:
	if profile == null:
		return false
	var higher_is_better := str(SkillTrialDirectorScript.trial(trial_id).get("score", "")) == "exit_speed"
	return profile.observe_skill_trial(trial_id, score, higher_is_better)


## The best passing score for a Skill trial, or 0 before its first pass.
func skill_trial_best(trial_id: String) -> float:
	if profile == null:
		return 0.0
	return float(profile.snapshot().records.skill_trial_bests.get(trial_id, 0.0))


func show_progress() -> void:
	if profile != null:
		_profile_hud.show_progress(_presentation_snapshot(profile.snapshot()))


func _connect_runtime() -> void:
	if not _activity_hud.profile_requested.is_connected(show_progress):
		_activity_hud.profile_requested.connect(show_progress)
	if not _profile_hud.reset_requested.is_connected(_on_reset_requested):
		_profile_hud.reset_requested.connect(_on_reset_requested)
	var settings := _settings()
	if settings != null and not settings.settings_changed.is_connected(_on_settings_changed):
		settings.settings_changed.connect(_on_settings_changed)
	if _course_director != null and _course_director.has_signal("record_changed") and not _course_director.record_changed.is_connected(_restore_course_best):
		_course_director.record_changed.connect(_restore_course_best)
	var events := get_node_or_null("/root/GameEvents")
	if events == null:
		return
	if not events.lap_completed.is_connected(_on_lap_completed):
		events.lap_completed.connect(_on_lap_completed)
	if not events.trick_state_updated.is_connected(_on_trick_state_updated):
		events.trick_state_updated.connect(_on_trick_state_updated)
	if not events.recovery_phase_changed.is_connected(_on_recovery_phase_changed):
		events.recovery_phase_changed.connect(_on_recovery_phase_changed)


func _restore_runtime(profile_snapshot: Dictionary) -> void:
	var settings := _settings()
	if settings == null:
		return
	var restored: Dictionary = (profile_snapshot.get("settings", {}) as Dictionary).duplicate(true)
	var unlocked: Array = profile_snapshot.get("cosmetic_unlock_ids", []) as Array
	for kind in COSMETIC_OPTIONS:
		var setting_key := str(SETTING_KEYS[kind])
		var options: Array = COSMETIC_OPTIONS[kind]
		var selected := clampi(int(restored.get(setting_key, 0)), 0, options.size() - 1)
		if str(options[selected]) not in unlocked:
			restored[setting_key] = 0
	_restoring = true
	settings.apply_persisted(restored)
	_restoring = false
	profile.update_settings(settings.snapshot())
	_restore_course_best()


## The course's live best follows whichever record it times: the course's own
## or a Daily Circuit day.
func _restore_course_best(_record_id: String = "") -> void:
	if _course_director == null or profile == null:
		return
	var bests: Dictionary = profile.snapshot().records.course_best_seconds
	_course_director.best_seconds = maxf(0.0, float(bests.get(_course_director.course_id, 0.0)))


func _on_settings_changed(settings_snapshot: Dictionary) -> void:
	if not _restoring and profile != null:
		profile.update_settings(settings_snapshot)


func _on_lap_completed(_lap_number: int, lap_seconds: float, _best_seconds: float, _personal_best: bool) -> void:
	if profile != null and _course_director != null:
		profile.observe_lap(_course_director.course_id, lap_seconds)


func _on_trick_state_updated(data: Dictionary) -> void:
	if profile != null:
		profile.observe_trick_score(int(data.get("total_score", data.get("score", 0))))


func _on_recovery_phase_changed(phase: String) -> void:
	if phase in ["catapult", "treading", "climbing"]:
		_recovery_in_progress = true
	elif phase == "riding" and _recovery_in_progress:
		_recovery_in_progress = false
		if profile != null:
			profile.observe_recovery()


func _on_reset_requested() -> void:
	if profile == null:
		return
	var defaults: Dictionary = profile.reset()
	_restore_runtime(defaults)
	show_progress()


func _on_profile_changed(next: Dictionary) -> void:
	if _profile_hud != null and _profile_hud.visible:
		_profile_hud.show_progress(_presentation_snapshot(next))
	_refresh_activity_notes(next)


## Activity selection shows today's Daily Circuit best and each Skill trial's.
func _refresh_activity_notes(source: Dictionary) -> void:
	if _activity_hud == null or not _activity_hud.has_method("set_activity_note"):
		return
	var bests: Dictionary = source.records.course_best_seconds
	var today_best := float(bests.get(DailyCircuitScript.record_id(DailyCircuitScript.today()), 0.0))
	_activity_hud.set_activity_note(DailyCircuitScript.ACTIVITY_ID, "Today's best %s" % _format_time(today_best) if today_best > 0.0 else "")
	var trial_bests: Dictionary = source.records.skill_trial_bests
	for trial: Dictionary in SkillTrialDirectorScript.TRIALS:
		var best := float(trial_bests.get(trial.id, 0.0))
		_activity_hud.set_activity_note(trial.id, "Best %s" % SkillTrialDirectorScript.format_score(trial.id, best) if best > 0.0 else "Not passed yet")


static func _format_time(seconds: float) -> String:
	return "%02d:%05.2f" % [int(seconds / 60.0), fmod(seconds, 60.0)]


func _presentation_snapshot(source: Dictionary) -> Dictionary:
	var records: Dictionary = source.get("records", {}) as Dictionary
	var challenge_rows: Array = []
	var challenges: Dictionary = source.get("challenges", {}) as Dictionary
	var challenge_ids := challenges.keys()
	challenge_ids.sort()
	for raw_id in challenge_ids:
		var challenge_id := str(raw_id)
		var data: Dictionary = challenges[raw_id] as Dictionary
		challenge_rows.append({
			"id": challenge_id,
			"name": str(CHALLENGE_TITLES.get(challenge_id, challenge_id.replace("-", " ").capitalize())),
			"objective": str(data.get("description", "")),
			"progress": int(data.get("progress", 0)),
			"target": int(data.get("target", 1)),
			"completed": bool(data.get("completed", false)),
			"reward_label": _cosmetic_label(str(data.get("reward_id", ""))),
		})
	var cosmetic_labels: Array = []
	for cosmetic_id in source.get("cosmetic_unlock_ids", []):
		cosmetic_labels.append(_cosmetic_label(str(cosmetic_id)))
	# Daily Circuit days show on activity selection, not among course bests.
	var course_bests := {}
	var all_bests: Dictionary = records.get("course_best_seconds", {}) as Dictionary
	for record_id in all_bests:
		if not "@" in str(record_id):
			course_bests[record_id] = all_bests[record_id]
	return {
		"course_personal_bests": course_bests,
		"highest_freestyle_score": int(records.get("freestyle_high_score", 0)),
		"challenges": challenge_rows,
		"unlocked_cosmetics": cosmetic_labels,
	}


func _cosmetic_label(cosmetic_id: String) -> String:
	var parts := cosmetic_id.split(":", false, 1)
	if parts.size() != 2:
		return cosmetic_id
	var category := str(parts[0]).replace("-", " ").capitalize()
	var name := str(parts[1]).replace("-", " ").capitalize()
	return "%s %s" % [name, category]


func _set_cosmetic_index(settings: Node, kind: String, index: int) -> void:
	match kind:
		"outfit": settings.set_outfit_style(index)
		"board": settings.set_board_livery(index)
		"sail": settings.set_sail_livery(index)


func _settings() -> Node:
	return get_node_or_null("/root/GameSettings")


func _exit_tree() -> void:
	if _persistence_enabled and profile != null:
		profile.save()
