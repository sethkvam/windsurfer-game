class_name ActivityController
extends RefCounted

## Pure activity-selection lifecycle. Runtime owners supply time and authoritative
## match snapshots. This controller never reads the scene tree, input, or network.

## Emitted whenever the observable activity lifecycle snapshot changes.
signal changed(snapshot: Dictionary)

const PersonalRecordsScript := preload("res://core/personal_records.gd")
const COUNTDOWN_MS := 3000
const PHASE_SELECTION := "selection"
const PHASE_COUNTDOWN := "countdown"
const PHASE_PLAY := "play"
const PHASE_RESULTS := "results"
const ActivityCatalogScript := preload("res://gameplay/activity_catalog.gd")
const PLAY_MODES := ["solo", "multiplayer"]

var _selected_activity_id := ""
var _play_mode := ""
var _phase := PHASE_SELECTION
var _countdown_ends_at_ms := -1
var _countdown_observed_at_ms := -1
# When the player paused a local countdown (Settings or photo mode), or -1 when not held.
var _countdown_held_at_ms := -1
# True when this player runs the room (solo or hosting), false on a joined client.
var _owns_room := true
var _result: Dictionary = {}
var _match: Dictionary = {}
var _authority_pending := false
var _rematch_requested := false
var _last_snapshot: Dictionary = {}


func _init() -> void:
	_last_snapshot = snapshot()


## Records whether the local player owns the active room (solo or host).
func set_owns_room(owns: bool) -> void:
	if _owns_room == owns:
		return
	_owns_room = owns
	_emit_if_changed()


## Returns fresh metadata each time so callers cannot mutate the catalog.
func catalog() -> Array:
	return ActivityCatalogScript.all()


## Selects an activity by id and returns to the selection phase.
func select(activity_id: String) -> bool:
	if _activity(activity_id).is_empty():
		return false
	if _selected_activity_id == activity_id and _phase == PHASE_SELECTION:
		return true
	_reset_selection(activity_id)
	return true


## Starts the selected activity in play_mode and enters the countdown phase.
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
	_countdown_held_at_ms = -1
	_result.clear()
	_match.clear()
	_authority_pending = bool(activity.get("authority_backed", false))
	_rematch_requested = false
	_emit_if_changed()
	return true


## Freezes a local countdown where it is. Calling resume_countdown carries on
## from the same remaining time. A host's countdown cannot be held.
func hold_countdown(now_ms: int) -> void:
	if _phase == PHASE_COUNTDOWN and _is_local_selected() and _countdown_held_at_ms < 0:
		_countdown_held_at_ms = now_ms


## Resumes a previously held local countdown, shifting its deadline by the paused span.
func resume_countdown(now_ms: int) -> void:
	if _countdown_held_at_ms < 0:
		return
	if _phase == PHASE_COUNTDOWN and _countdown_ends_at_ms >= 0:
		var held := maxi(now_ms - _countdown_held_at_ms, 0)
		_countdown_ends_at_ms += held
		_countdown_observed_at_ms += held
	_countdown_held_at_ms = -1


## Advances a local countdown to now_ms and enters play when it expires.
func tick(now_ms: int) -> void:
	if _phase != PHASE_COUNTDOWN or not _is_local_selected() or _countdown_held_at_ms >= 0:
		return
	_countdown_observed_at_ms = maxi(_countdown_observed_at_ms, now_ms)
	if now_ms >= _countdown_ends_at_ms:
		_phase = PHASE_PLAY
		_clear_countdown()
	_emit_if_changed()


## Ingests a detached server match snapshot. Only the currently selected
## authority mode can update this controller, preventing a stale snapshot from
## another activity from changing the player-facing lifecycle.
func observe_match(match_state: Dictionary, server_time_ms: int) -> void:
	if not _is_authority_selected() or _play_mode.is_empty():
		return
	var activity := _activity(_selected_activity_id)
	var host_mode := str(match_state.get("mode", ""))
	if host_mode != str(activity.get("match_mode", "")):
		# A client in a host's room plays what the host runs (owner's rule).
		# The room's owner ignores a stale snapshot from another activity.
		if _owns_room or _play_mode != "multiplayer":
			return
		var adopted := _multiplayer_activity_for_mode(host_mode)
		if adopted.is_empty():
			return
		_selected_activity_id = str(adopted.id)
		activity = adopted
		_result.clear()
	var match_phase := str(match_state.get("phase", ""))
	# The open world has no match of its own: its idle room is play.
	var open_world := not bool(activity.get("authority_backed", false))
	var mapped_phase := PHASE_PLAY if open_world and match_phase == "idle" else _map_authority_phase(match_phase)
	if mapped_phase.is_empty():
		return
	_match = match_state.duplicate(true)
	_phase = mapped_phase
	_authority_pending = false
	_rematch_requested = false
	if _phase == PHASE_COUNTDOWN:
		_countdown_ends_at_ms = int(_match.get("started_at_ms", server_time_ms + COUNTDOWN_MS))
		_countdown_observed_at_ms = server_time_ms
	elif _phase == PHASE_PLAY:
		_clear_countdown()
	elif _phase == PHASE_RESULTS:
		_clear_countdown()
		_result = _authority_result(_match)
	_emit_if_changed()


## Completes a local lap-timed course attempt and enters the results phase.
func observe_local_lap(lap_seconds: float, best_seconds: float, personal_best: bool) -> void:
	var activity := _activity(_selected_activity_id)
	if not bool(activity.get("lap_records", false)) or _phase != PHASE_PLAY:
		return
	if not is_finite(lap_seconds) or lap_seconds < 0.0 or not is_finite(best_seconds) or best_seconds < 0.0:
		return
	var time_label := PersonalRecordsScript.format_seconds(lap_seconds)
	var best_label := PersonalRecordsScript.format_seconds(best_seconds)
	var summary := "Finished in %s%s" % [time_label, " — new personal best!" if personal_best else "."]
	if bool(activity.get("records_per_day", false)):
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
	_clear_countdown()
	_emit_if_changed()


## Records a Skill trial verdict and ends its attempt in results. Retrying uses rematch.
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
	_clear_countdown()
	_emit_if_changed()


## Ends a local Freeride session with summary and enters the results phase.
## figures is the session's FreerideSession summary, and new_bests names the
## figures that set a profile best ({"top_speed": true}, say).
func finish_local(summary: String, figures: Dictionary = {}, new_bests: Dictionary = {}) -> void:
	if not bool(_activity(_selected_activity_id).get("freestyle", false)) or _phase != PHASE_PLAY:
		return
	var readable_summary := summary.strip_edges()
	if readable_summary.is_empty():
		readable_summary = "Freeride session complete."
	_result = {"kind": "freeride", "summary": readable_summary}
	if not figures.is_empty():
		_result.merge(_freeride_figures(figures, new_bests), true)
	_phase = PHASE_RESULTS
	_clear_countdown()
	_emit_if_changed()


## Restarts the current activity from results, or requests a host rematch online.
func rematch(now_ms: int) -> bool:
	if _phase != PHASE_RESULTS or _selected_activity_id.is_empty():
		return false
	if _is_local_selected():
		_phase = PHASE_COUNTDOWN
		_countdown_ends_at_ms = now_ms + COUNTDOWN_MS
		_countdown_observed_at_ms = now_ms
		_countdown_held_at_ms = -1
		_result.clear()
		_match.clear()
		_rematch_requested = false
		_emit_if_changed()
		return true
	if _is_authority_selected() and _owns_room and not _rematch_requested:
		_rematch_requested = true
		_authority_pending = true
		_emit_if_changed()
		return true
	return false


## Clears the active activity and returns to the selection phase.
func exit_to_selection() -> void:
	if _selected_activity_id.is_empty() and _phase == PHASE_SELECTION:
		return
	_reset_selection("")


## Returns a detached dictionary describing the current activity lifecycle state.
func snapshot() -> Dictionary:
	var activity := _activity(_selected_activity_id)
	var remaining_ms := 0
	if _phase == PHASE_COUNTDOWN and _countdown_ends_at_ms >= 0:
		remaining_ms = maxi(_countdown_ends_at_ms - _countdown_observed_at_ms, 0)
	var ratio := clampf(float(remaining_ms) / float(COUNTDOWN_MS), 0.0, 1.0)
	return {
		"catalog": ActivityCatalogScript.all(),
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
		# A joined client's room belongs to its host, who alone restarts it.
		# Results move on to the next round by themselves.
		"can_rematch": _phase == PHASE_RESULTS and not _selected_activity_id.is_empty() and not _rematch_requested and (_is_local_selected() or _owns_room),
		"can_exit": not _selected_activity_id.is_empty(),
	}


func _reset_selection(activity_id: String) -> void:
	_selected_activity_id = activity_id
	_play_mode = ""
	_phase = PHASE_SELECTION
	_clear_countdown()
	_result.clear()
	_match.clear()
	_authority_pending = false
	_rematch_requested = false
	_emit_if_changed()


func _clear_countdown() -> void:
	_countdown_ends_at_ms = -1
	_countdown_observed_at_ms = -1


func _emit_if_changed() -> void:
	var next := snapshot()
	if next == _last_snapshot:
		return
	_last_snapshot = next.duplicate(true)
	changed.emit(next.duplicate(true))


func _is_local_selected() -> bool:
	var activity := _activity(_selected_activity_id)
	return not activity.is_empty() and not bool(activity.get("authority_backed", false)) and _play_mode == "solo"


# True when a host match drives the lifecycle: always for a match activity, and
# online for an activity that follows the host's open world.
func _is_authority_selected() -> bool:
	var activity := _activity(_selected_activity_id)
	return bool(activity.get("authority_backed", false)) or (activity.has("match_mode") and _play_mode == "multiplayer")


# Returns the multiplayer activity that follows a host match mode ("open-world"
# is Freeride), or {} when none does.
func _multiplayer_activity_for_mode(mode: String) -> Dictionary:
	for entry: Dictionary in ActivityCatalogScript.all():
		if str(entry.get("match_mode", "")) == mode and bool(entry.get("multiplayer_supported", false)):
			return entry
	return {}


func _activity(activity_id: String) -> Dictionary:
	for entry: Dictionary in ActivityCatalogScript.all():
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


# A Freeride session's four figures in base units, plus the rows the results
# screen shows: distance in kilometres, speed in knots, and each new best
# called out.
func _freeride_figures(figures: Dictionary, new_bests: Dictionary) -> Dictionary:
	var distance_m := maxf(float(figures.get("distance_m", 0.0)), 0.0)
	var top_speed_mps := maxf(float(figures.get("top_speed_mps", 0.0)), 0.0)
	var longest_plane_seconds := maxf(float(figures.get("longest_plane_seconds", 0.0)), 0.0)
	var session_seconds := maxf(float(figures.get("session_seconds", 0.0)), 0.0)
	var top_speed_best := bool(new_bests.get("top_speed", false))
	var longest_plane_best := bool(new_bests.get("longest_plane", false))
	return {
		"distance_m": distance_m,
		"top_speed_mps": top_speed_mps,
		"longest_plane_seconds": longest_plane_seconds,
		"session_seconds": session_seconds,
		"new_top_speed_best": top_speed_best,
		"new_longest_plane_best": longest_plane_best,
		"stats": [
			{"label": "Distance", "value": PersonalRecordsScript.format_kilometres(distance_m), "new_best": false},
			{"label": "Top speed", "value": PersonalRecordsScript.format_knots(top_speed_mps), "new_best": top_speed_best},
			{"label": "Longest plane", "value": PersonalRecordsScript.format_duration(longest_plane_seconds), "new_best": longest_plane_best},
			{"label": "Session time", "value": PersonalRecordsScript.format_duration(session_seconds), "new_best": false},
		],
	}


func _authority_result(match_state: Dictionary) -> Dictionary:
	var winner_id := str(match_state.get("winner_id", ""))
	var summary := "Match complete."
	if not winner_id.is_empty():
		summary = "Winner: %s" % winner_id
	return {
		"kind": _selected_activity_id,
		"summary": summary,
		"winner_id": winner_id,
		"scores": (match_state.get("scores", {}) as Dictionary).duplicate(true),
	}
