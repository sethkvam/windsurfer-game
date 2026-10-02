class_name PlaytestDirector
extends Node

## Runtime adapter for anonymous, local first-session evidence. Presentation
## emits start/end intent; canonical gameplay events supply the observations.

const PlaytestSessionScript := preload("res://core/playtest_session.gd")
const DEFAULT_REPORT_DIRECTORY := "user://playtests"

var session: RefCounted

var _activity_hud: Node
var _activity_director: Node
var _report_directory := DEFAULT_REPORT_DIRECTORY
var _persistence_enabled := true
var _active := false
var _started_at_ms := 0
var _recovery_in_progress := false
var _last_report: Dictionary = {}
var _last_save_path := ""
var _last_save_succeeded := false


func configure(
	activity_hud: Node,
	activity_director: Node,
	report_directory: String = DEFAULT_REPORT_DIRECTORY,
	persistence_enabled: bool = true
) -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_activity_hud = activity_hud
	_activity_director = activity_director
	_report_directory = report_directory.trim_suffix("/")
	_persistence_enabled = persistence_enabled and not _report_directory.is_empty()
	_connect_intents()
	_connect_events()
	_activity_hud.set_playtest_status(false)


func is_active() -> bool:
	return _active


func snapshot() -> Dictionary:
	return {
		"active": _active,
		"report": session.report() if session != null else _last_report.duplicate(true),
		"last_report": _last_report.duplicate(true),
		"last_save_path": _last_save_path,
		"last_save_succeeded": _last_save_succeeded,
	}.duplicate(true)


func start_session(now_ms: int = Time.get_ticks_msec()) -> bool:
	if _active:
		return false
	_last_save_path = _make_report_path()
	session = PlaytestSessionScript.new(_last_save_path if _persistence_enabled else "")
	_started_at_ms = maxi(now_ms, 0)
	_recovery_in_progress = false
	_last_report = {}
	_last_save_succeeded = false
	_active = true
	_activity_hud.set_playtest_status(true, session.report())
	if _activity_director != null and _activity_director.has_method("start_first_ride"):
		_activity_director.start_first_ride()
	return true


func finish_session() -> bool:
	if not _active or session == null:
		return false
	_last_report = session.report()
	_last_save_succeeded = session.save() if _persistence_enabled else false
	_active = false
	_recovery_in_progress = false
	_activity_hud.set_playtest_status(false, _last_report)
	_activity_hud.show_playtest_result(_last_report, _last_save_succeeded)
	return true


func _connect_intents() -> void:
	if not _activity_hud.playtest_requested.is_connected(start_session):
		_activity_hud.playtest_requested.connect(start_session)
	if not _activity_hud.playtest_finish_requested.is_connected(finish_session):
		_activity_hud.playtest_finish_requested.connect(finish_session)


func _connect_events() -> void:
	var events := get_node_or_null("/root/GameEvents")
	if events == null:
		return
	if not events.telemetry_updated.is_connected(_on_telemetry_updated):
		events.telemetry_updated.connect(_on_telemetry_updated)
	if not events.maneuver_completed.is_connected(_on_maneuver_completed):
		events.maneuver_completed.connect(_on_maneuver_completed)
	if not events.wipeout_started.is_connected(_on_wipeout_started):
		events.wipeout_started.connect(_on_wipeout_started)
	if not events.recovery_phase_changed.is_connected(_on_recovery_phase_changed):
		events.recovery_phase_changed.connect(_on_recovery_phase_changed)
	if not events.gate_cleared.is_connected(_on_gate_cleared):
		events.gate_cleared.connect(_on_gate_cleared)
	if not events.lap_completed.is_connected(_on_lap_completed):
		events.lap_completed.connect(_on_lap_completed)
	if not events.trick_landed.is_connected(_on_trick_landed):
		events.trick_landed.connect(_on_trick_landed)


func _observe(milestone: String) -> void:
	if not _active or session == null:
		return
	if not session.observe(milestone, maxi(Time.get_ticks_msec() - _started_at_ms, 0)):
		return
	_activity_hud.set_playtest_status(true, session.report())
	if session.is_complete():
		finish_session()


func _on_telemetry_updated(data: Dictionary) -> void:
	if float(data.get("speed_mps", 0.0)) >= 2.5:
		_observe("accelerate")


func _on_maneuver_completed(kind: String, _to_tack: String) -> void:
	if kind == "tack":
		_observe("tack")


func _on_wipeout_started(reason: String, _sail_force_n: float) -> void:
	if _active:
		_recovery_in_progress = true
		if session != null:
			session.observe_wipeout(reason)


func _on_recovery_phase_changed(phase: String) -> void:
	if phase in ["catapult", "treading", "climbing"] and _active:
		_recovery_in_progress = true
	elif phase == "riding" and _recovery_in_progress:
		_recovery_in_progress = false
		_observe("recover")


func _on_gate_cleared(_gate_index: int, _gate_count: int, _split_seconds: float) -> void:
	_observe("gate")


func _on_lap_completed(_lap_number: int, _lap_seconds: float, _best_seconds: float, _personal_best: bool) -> void:
	_observe("event_finish")


func _on_trick_landed(_label: String, _score: int, _combo_count: int, _total_score: int) -> void:
	_observe("trick")


func _make_report_path() -> String:
	if not _persistence_enabled:
		return ""
	return "%s/playtest-%d-%d.json" % [
		_report_directory,
		int(Time.get_unix_time_from_system()),
		Time.get_ticks_msec(),
	]


func _exit_tree() -> void:
	if _active:
		finish_session()
