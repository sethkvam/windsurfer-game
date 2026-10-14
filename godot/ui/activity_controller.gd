class_name ActivityController
extends RefCounted

## Pure activity-selection lifecycle. Runtime owners supply time and authoritative
## match snapshots; this controller never reads the scene tree, input, or network.

signal changed(snapshot: Dictionary)

const PersonalRecordsScript := preload("res://core/personal_records.gd")
const COUNTDOWN_MS := 3000
const PHASE_SELECTION := "selection"
const PHASE_COUNTDOWN := "countdown"
const PHASE_PLAY := "play"
const PHASE_RESULTS := "results"
const SkillTrialDirectorScript := preload("res://gameplay/skill_trial_director.gd")
## Local alongside every Skill trial (ids start with "trial-").
const LOCAL_ACTIVITIES := ["freeride", "windward-circuit", "downwind-slalom", "daily-circuit"]
const CIRCUIT_ACTIVITIES := ["windward-circuit", "downwind-slalom", "daily-circuit"]
const AUTHORITY_ACTIVITIES := ["gale-run", "storm-crown", "warboard"]
const PLAY_MODES := ["solo", "multiplayer"]

var _selected_activity_id := ""
var _play_mode := ""
var _phase := PHASE_SELECTION
var _countdown_ends_at_ms := -1
var _countdown_observed_at_ms := -1
var _result: Dictionary = {}
var _match: Dictionary = {}
var _authority_pending := false
var _rematch_requested := false
var _last_snapshot: Dictionary = {}


func _init() -> void:
	_last_snapshot = snapshot()


## Returns fresh metadata each time so callers cannot mutate the catalog.
func catalog() -> Array:
	return _catalog()


func select(activity_id: String) -> bool:
	if _activity(activity_id).is_empty():
		return false
	if _selected_activity_id == activity_id and _phase == PHASE_SELECTION:
		return true
	_selected_activity_id = activity_id
	_play_mode = ""
	_phase = PHASE_SELECTION
	_countdown_ends_at_ms = -1
	_countdown_observed_at_ms = -1
	_result.clear()
	_match.clear()
	_authority_pending = false
	_rematch_requested = false
	_emit_if_changed()
	return true


func start_selected(play_mode: String, now_ms: int) -> bool:
	var activity := _activity(_selected_activity_id)
	if activity.is_empty() or play_mode not in PLAY_MODES:
		return false
	if play_mode == "solo" and not bool(activity.get("solo_supported", false)):
		return false
	if play_mode == "multiplayer" and not bool(activity.get("multiplayer_supported", false)):
		return false
	if _phase != PHASE_SELECTION:
		return false
	_play_mode = play_mode
	_phase = PHASE_COUNTDOWN
	_countdown_ends_at_ms = now_ms + COUNTDOWN_MS
	_countdown_observed_at_ms = now_ms
	_result.clear()
	_match.clear()
	_authority_pending = bool(activity.get("authority_backed", false))
	_rematch_requested = false
	_emit_if_changed()
	return true


func tick(now_ms: int) -> void:
	if _phase != PHASE_COUNTDOWN or not _is_local_selected():
		return
	_countdown_observed_at_ms = maxi(_countdown_observed_at_ms, now_ms)
	if now_ms >= _countdown_ends_at_ms:
		_phase = PHASE_PLAY
		_countdown_ends_at_ms = -1
		_countdown_observed_at_ms = -1
	_emit_if_changed()


## Ingests a detached server match. Only the currently selected authority mode
## can update this controller, preventing a stale snapshot from another activity
## from changing the player-facing lifecycle.
func observe_match(match: Dictionary, server_time_ms: int) -> void:
	if not _is_authority_selected() or _play_mode.is_empty():
		return
	var expected_mode := "open-world" if _selected_activity_id == "freeride" else _selected_activity_id
	if str(match.get("mode", "")) != expected_mode:
		return
	var match_phase := str(match.get("phase", ""))
	var mapped_phase := PHASE_PLAY if _selected_activity_id == "freeride" and match_phase == "idle" else _map_authority_phase(match_phase)
	if mapped_phase.is_empty():
		return
	_match = match.duplicate(true)
	_phase = mapped_phase
	_authority_pending = false
	_rematch_requested = false
	if _phase == PHASE_COUNTDOWN:
		_countdown_ends_at_ms = int(_match.get("started_at_ms", server_time_ms + COUNTDOWN_MS))
		_countdown_observed_at_ms = server_time_ms
	elif _phase == PHASE_PLAY:
		_countdown_ends_at_ms = -1
		_countdown_observed_at_ms = -1
	elif _phase == PHASE_RESULTS:
		_countdown_ends_at_ms = -1
		_countdown_observed_at_ms = -1
		_result = _authority_result(_match)
	_emit_if_changed()


func observe_local_lap(lap_seconds: float, best_seconds: float, personal_best: bool) -> void:
	if _selected_activity_id not in CIRCUIT_ACTIVITIES or _phase != PHASE_PLAY:
		return
	if not _finite_nonnegative(lap_seconds) or not _finite_nonnegative(best_seconds):
		return
	var time_label := PersonalRecordsScript.format_seconds(lap_seconds)
	var best_label := PersonalRecordsScript.format_seconds(best_seconds)
	var summary := "Finished in %s%s" % [time_label, " — new personal best!" if personal_best else "."]
	if _selected_activity_id == "daily-circuit":
		summary = "Finished in %s%s" % [time_label, " — new best for today!" if personal_best else ". Today's best: %s." % best_label]
	_result = {
		"kind": _selected_activity_id,
		"summary": summary,
		"lap_seconds": lap_seconds,
		"best_seconds": best_seconds,
		"lap_label": time_label,
		"best_label": best_label,
		"personal_best": personal_best,
	}
	_phase = PHASE_RESULTS
	_countdown_ends_at_ms = -1
	_countdown_observed_at_ms = -1
	_emit_if_changed()


## A Skill trial's verdict ends its attempt in results; retry is a rematch.
func observe_trial_result(trial_id: String, passed: bool, summary: String) -> void:
	if _selected_activity_id != trial_id or _phase != PHASE_PLAY:
		return
	_result = {
		"kind": "skill-trial",
		"title": "%s — %s" % [str(_activity(trial_id).title), "passed" if passed else "not passed"],
		"summary": summary,
		"passed": passed,
	}
	_phase = PHASE_RESULTS
	_countdown_ends_at_ms = -1
	_countdown_observed_at_ms = -1
	_emit_if_changed()


func finish_local(summary: String) -> void:
	if _selected_activity_id != "freeride" or _phase != PHASE_PLAY:
		return
	var readable_summary := summary.strip_edges()
	if readable_summary.is_empty():
		readable_summary = "Freeride session complete."
	_result = {"kind": "freeride", "summary": readable_summary}
	_phase = PHASE_RESULTS
	_countdown_ends_at_ms = -1
	_countdown_observed_at_ms = -1
	_emit_if_changed()


func rematch(now_ms: int) -> bool:
	if _phase != PHASE_RESULTS or _selected_activity_id.is_empty():
		return false
	if _is_local_selected():
		_phase = PHASE_COUNTDOWN
		_countdown_ends_at_ms = now_ms + COUNTDOWN_MS
		_countdown_observed_at_ms = now_ms
		_result.clear()
		_match.clear()
		_rematch_requested = false
		_emit_if_changed()
		return true
	if _is_authority_selected() and not _rematch_requested:
		_rematch_requested = true
		_authority_pending = true
		_emit_if_changed()
		return true
	return false


func exit_to_selection() -> void:
	if _selected_activity_id.is_empty() and _phase == PHASE_SELECTION:
		return
	_selected_activity_id = ""
	_play_mode = ""
	_phase = PHASE_SELECTION
	_countdown_ends_at_ms = -1
	_countdown_observed_at_ms = -1
	_result.clear()
	_match.clear()
	_authority_pending = false
	_rematch_requested = false
	_emit_if_changed()


func snapshot() -> Dictionary:
	var activity := _activity(_selected_activity_id)
	var remaining_ms := 0
	if _phase == PHASE_COUNTDOWN and _countdown_ends_at_ms >= 0:
		remaining_ms = maxi(_countdown_ends_at_ms - _countdown_observed_at_ms, 0)
	var ratio := clampf(float(remaining_ms) / float(COUNTDOWN_MS), 0.0, 1.0)
	return {
		"catalog": _catalog(),
		"selected_activity": activity.duplicate(true),
		"selected_activity_id": _selected_activity_id,
		"phase": _phase,
		"play_mode": _play_mode,
		"countdown_remaining_ms": remaining_ms,
		"countdown_ratio": ratio,
		"result": _result.duplicate(true),
		"match": _match.duplicate(true),
		"authority_pending": _authority_pending,
		"rematch_requested": _rematch_requested,
		"can_rematch": _phase == PHASE_RESULTS and not _selected_activity_id.is_empty() and not _rematch_requested,
		"can_exit": not _selected_activity_id.is_empty(),
	}


func _emit_if_changed() -> void:
	var next := snapshot()
	if next == _last_snapshot:
		return
	_last_snapshot = next.duplicate(true)
	changed.emit(next.duplicate(true))


func _is_local_selected() -> bool:
	return (_selected_activity_id in LOCAL_ACTIVITIES or _selected_activity_id.begins_with("trial-")) and _play_mode == "solo"


func _is_authority_selected() -> bool:
	return _selected_activity_id in AUTHORITY_ACTIVITIES or (_selected_activity_id == "freeride" and _play_mode == "multiplayer")


func _activity(activity_id: String) -> Dictionary:
	for entry: Dictionary in _catalog():
		if str(entry.get("id", "")) == activity_id:
			return entry
	return {}


func _map_authority_phase(match_phase: String) -> String:
	match match_phase:
		"countdown":
			return PHASE_COUNTDOWN
		"active":
			return PHASE_PLAY
		"results":
			return PHASE_RESULTS
	return ""


func _authority_result(match: Dictionary) -> Dictionary:
	var winner_id := str(match.get("winner_id", ""))
	var summary := "Match complete."
	if not winner_id.is_empty():
		summary = "Winner: %s" % winner_id
	return {
		"kind": _selected_activity_id,
		"summary": summary,
		"winner_id": winner_id,
		"scores": (match.get("scores", {}) as Dictionary).duplicate(true),
	}


static func _catalog() -> Array:
	var skill_trials: Array = []
	for trial: Dictionary in SkillTrialDirectorScript.TRIALS:
		skill_trials.append({
			"id": trial.id,
			"title": trial.title,
			"short_objective": trial.objective,
			"player_requirement_label": "Skill trial · %d s limit" % int(trial.limit_seconds),
			"solo_supported": true,
			"multiplayer_supported": false,
			"authority_backed": false,
			"group": "skill-trial",
			"start_label": "Start",
		})
	return _activities() + skill_trials


static func _activities() -> Array:
	return [
		{
			"id": "freeride",
			"title": "Freeride",
			"short_objective": "Sail and explore with no time limit.",
			"player_requirement_label": "1–8 riders",
			"solo_supported": true,
			"multiplayer_supported": true,
			"authority_backed": false,
		},
		{
			"id": "windward-circuit",
			"title": "Windward Circuit",
			"short_objective": "Clear the course and set a faster lap.",
			"player_requirement_label": "Solo time trial",
			"solo_supported": true,
			"multiplayer_supported": false,
			"authority_backed": false,
			"daily_activity_id": "daily-circuit",
		},
		{
			"id": "downwind-slalom",
			"title": "Downwind Slalom",
			"short_objective": "Blast down the broad reaches and gybe at every gate.",
			"player_requirement_label": "Solo time trial",
			"solo_supported": true,
			"multiplayer_supported": false,
			"authority_backed": false,
		},
		# Started from the Windward Circuit card rather than listed on its own.
		{
			"id": "daily-circuit",
			"title": "Daily Circuit",
			"short_objective": "Today's course in today's wind and sea, the same for every rider.",
			"player_requirement_label": "Solo time trial",
			"solo_supported": true,
			"multiplayer_supported": false,
			"authority_backed": false,
			"listed": false,
		},
		{
			"id": "gale-run",
			"title": "Gale Run",
			"short_objective": "Race the wind through a competitive run.",
			"player_requirement_label": "1+ riders; bots supported",
			"solo_supported": true,
			"multiplayer_supported": true,
			"authority_backed": true,
		},
		{
			"id": "storm-crown",
			"title": "Storm Crown",
			"short_objective": "Hold the crown zone through shifting storms.",
			"player_requirement_label": "1+ riders; bots supported",
			"solo_supported": true,
			"multiplayer_supported": true,
			"authority_backed": true,
		},
		{
			"id": "warboard",
			"title": "Warboard",
			"short_objective": "Outmaneuver a rival on the tactical board.",
			"player_requirement_label": "2 seats; bot opponent supported",
			"solo_supported": true,
			"multiplayer_supported": true,
			"authority_backed": true,
		},
	]


static func _finite_nonnegative(value: float) -> bool:
	return not is_nan(value) and not is_inf(value) and value >= 0.0
