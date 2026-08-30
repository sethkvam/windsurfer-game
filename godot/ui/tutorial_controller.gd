class_name TutorialController
extends RefCounted

## Pure first-session tutorial progression. The HUD supplies observed gameplay
## facts and renders detached snapshots; this class never reads Input or a tree.

signal changed(snapshot: Dictionary)

const SPEED_THRESHOLD_MPS := 2.5
const TRIM_DELTA_THRESHOLD := 0.12
const HEADING_DELTA_THRESHOLD_DEGREES := 15.0
const FACT_STEP_IDS: Array[String] = ["accelerate", "trim", "turn", "tack", "recover", "gate", "trick"]
const COMPLETE_STEP_ID := "complete"

var _step_index := 0
var _visible := true
var _advanced := false
var _complete := false
var _device := "keyboard_mouse"
var _control_labels := {"keyboard_mouse": {}, "controller": {}}
var _realism := "Balanced"
var _facts := {}
var _has_trim_sample := false
var _last_trim := 0.0
var _has_heading_sample := false
var _last_heading_degrees := 0.0
var _wipeout_observed := false
var _last_emitted_snapshot: Dictionary = {}


func _init() -> void:
	_clear_progress()
	_last_emitted_snapshot = snapshot()


func reset() -> void:
	_clear_progress()
	_visible = true
	_emit_if_changed()


func skip() -> void:
	if not _visible:
		return
	_visible = false
	_emit_if_changed()


func set_device(device: String) -> void:
	var normalized := device.strip_edges().to_lower()
	var next_device := "controller" if normalized in ["controller", "gamepad", "joypad", "pad"] else "keyboard_mouse"
	if _device == next_device:
		return
	_device = next_device
	_emit_if_changed()


func set_control_labels(device: String, labels: Dictionary) -> void:
	var normalized := device.strip_edges().to_lower()
	var target := "controller" if normalized in ["controller", "gamepad", "joypad", "pad"] else "keyboard_mouse"
	var detached := labels.duplicate(true)
	if _control_labels.get(target, {}) == detached:
		return
	_control_labels[target] = detached
	_emit_if_changed()


func set_realism(realism: String) -> void:
	var normalized := realism.strip_edges().to_lower()
	var next_realism := "Balanced"
	if normalized == "accessible":
		next_realism = "Accessible"
	elif normalized == "simulation":
		next_realism = "Simulation"
	if _realism == next_realism:
		return
	_realism = next_realism
	_emit_if_changed()


func set_advanced(enabled: bool) -> void:
	if _advanced == enabled:
		return
	_advanced = enabled
	_emit_if_changed()


func observe_telemetry(data: Dictionary) -> void:
	var changed_facts := false
	var speed := _number(data, ["speed_mps", "board_speed_mps", "speed"])
	if speed >= SPEED_THRESHOLD_MPS:
		changed_facts = _record_fact("accelerate") or changed_facts

	var trim := clampf(_number(data, ["sail_trim", "trim", "trim_ratio"]), 0.0, 1.0)
	if _has_trim_sample:
		if absf(trim - _last_trim) >= TRIM_DELTA_THRESHOLD - 0.0001:
			changed_facts = _record_fact("trim") or changed_facts
	else:
		_last_trim = trim
		_has_trim_sample = true

	if _has_heading(data):
		var heading := wrapf(_heading_degrees(data), 0.0, 360.0)
		if _has_heading_sample:
			var delta := absf(wrapf(heading - _last_heading_degrees, -180.0, 180.0))
			if delta >= HEADING_DELTA_THRESHOLD_DEGREES - 0.0001:
				changed_facts = _record_fact("turn") or changed_facts
		else:
			_last_heading_degrees = heading
			_has_heading_sample = true

	if _advance_from_cached_facts() or changed_facts:
		_emit_if_changed()


func observe_maneuver_completed(kind: String) -> void:
	var changed_facts := false
	if kind.strip_edges().to_lower().contains("tack"):
		changed_facts = _record_fact("tack")
	if _advance_from_cached_facts() or changed_facts:
		_emit_if_changed()


func observe_wipeout_started() -> void:
	if _wipeout_observed:
		return
	_wipeout_observed = true
	_emit_if_changed()


func observe_recovery_phase(phase: String) -> void:
	var changed_facts := false
	if _wipeout_observed and phase.strip_edges().to_lower() == "riding":
		changed_facts = _record_fact("recover")
	if _advance_from_cached_facts() or changed_facts:
		_emit_if_changed()


func observe_gate_cleared() -> void:
	var changed_facts := _record_fact("gate")
	if _advance_from_cached_facts() or changed_facts:
		_emit_if_changed()


func observe_trick_landed() -> void:
	var changed_facts := _record_fact("trick")
	if _advance_from_cached_facts() or changed_facts:
		_emit_if_changed()


func snapshot() -> Dictionary:
	var step_id := _current_step_id()
	var copy := {
		"step_index": _step_index,
		"step_id": step_id,
		"title": _title_for(step_id),
		"instruction": _instruction_for(step_id),
		"detail": _detail_for(step_id),
		"advanced_detail": _advanced_detail_for(step_id),
		"show_advanced_detail": _advanced,
		"progress_ratio": clampf(float(_step_index) / float(FACT_STEP_IDS.size()), 0.0, 1.0),
		"visible": _visible,
		"advanced": _advanced,
		"complete": _complete,
		"device": _device,
		"realism": _realism,
	}
	return copy.duplicate(true)


func _clear_progress() -> void:
	_step_index = 0
	_complete = false
	_facts = {}
	for step_id in FACT_STEP_IDS:
		_facts[step_id] = false
	_has_trim_sample = false
	_last_trim = 0.0
	_has_heading_sample = false
	_last_heading_degrees = 0.0
	_wipeout_observed = false


func _record_fact(step_id: String) -> bool:
	if bool(_facts.get(step_id, false)):
		return false
	_facts[step_id] = true
	return true


func _advance_from_cached_facts() -> bool:
	var progressed := false
	while not _complete and _step_index < FACT_STEP_IDS.size() and bool(_facts.get(FACT_STEP_IDS[_step_index], false)):
		_step_index += 1
		progressed = true
	if _step_index >= FACT_STEP_IDS.size() and not _complete:
		_complete = true
		progressed = true
	return progressed


func _current_step_id() -> String:
	if _complete:
		return COMPLETE_STEP_ID
	return FACT_STEP_IDS[_step_index]


func _title_for(step_id: String) -> String:
	match step_id:
		"accelerate": return "BUILD SPEED"
		"trim": return "TRIM THE SAIL"
		"turn": return "CARVE A TURN"
		"tack": return "CHANGE TACK"
		"recover": return "RECOVER FROM A WIPEOUT"
		"gate": return "CLEAR A GATE"
		"trick": return "LAND A TRICK"
		_: return "READY TO RIDE"


func _instruction_for(step_id: String) -> String:
	var controls := _controls()
	match step_id:
		"accelerate": return "Use %s to move the sail until the wind starts the board." % controls.trim
		"trim": return "%s pushes the sail away; %s pulls it toward you. Try both." % [controls.sail_away, controls.sail_toward]
		"turn": return "%s pivots the board left; %s pivots it right. Turn at least 15 degrees." % [controls.pivot_left, controls.pivot_right]
		"tack": return "Use %s to pivot through the wind and tack." % controls.steer
		"recover": return "Wipe out once, then return to riding."
		"gate": return "Sail through the highlighted course gate."
		"trick": return "Use %s to jump, then land cleanly." % controls.jump
		_: return "Tutorial complete. Keep sailing, or dismiss this card."


func _detail_for(step_id: String) -> String:
	if step_id == "tack":
		match _realism:
			"Accessible": return "Pivot across the wind; handling assist will settle the sail."
			"Simulation": return "Carry speed, push the sail away before the eye of the wind, then pull it toward you on the new tack."
			_: return "Build speed, push the sail away, then pivot through the wind."
	match step_id:
		"accelerate": return "Watch the side map: wind direction, sail angle, and board pivot combine into drive."
		"trim": return "The keys move the sail; wind angle and strength decide whether it powers up or luffs."
		"turn": return "You pivot the board underfoot; water, momentum, and sail load determine the turn."
		"recover": return "Recovery is automatic after you return to the board."
		"gate": return "The active gate is the next course objective."
		"trick": return "A basic jump is enough; style can come later."
		_: return "All core actions are now available in open water and events."


func _advanced_detail_for(step_id: String) -> String:
	match step_id:
		"accelerate": return "Advanced: apparent wind and sail drive increase together as the board planes."
		"trim": return "Advanced: use telemetry to balance drive force against heel."
		"turn": return "Advanced: preserve speed by loading the rail progressively."
		"tack": return "Advanced: keep momentum through the no-go zone and pull the sail toward you only after it fills on the new tack."
		"recover": return "Advanced: a wipeout resets your board state but not the lesson sequence."
		"gate": return "Advanced: gate clears are emitted by the course director, not proximity alone."
		"trick": return "Advanced: landed tricks are confirmed after recovery and scoring resolve."
		_: return "Advanced: enable instrumented telemetry from settings when you want more detail."


func _controls() -> Dictionary:
	var controls: Dictionary
	if _device == "controller":
		controls = {
			"sail_away": "right stick ↑",
			"sail_toward": "right stick ↓",
			"trim": "right stick",
			"pivot_left": "left stick ←",
			"pivot_right": "left stick →",
			"steer": "left stick",
			"jump": "A",
		}
	else:
		controls = {
			"sail_away": "W",
			"sail_toward": "S",
			"trim": "W / S",
			"pivot_left": "A",
			"pivot_right": "D",
			"steer": "A / D",
			"jump": "SPACE",
		}
	controls.merge(_control_labels.get(_device, {}) as Dictionary, true)
	return controls


func _number(data: Dictionary, keys: Array[String]) -> float:
	for key in keys:
		var value: Variant = data.get(key)
		if value is float or value is int:
			var number := float(value)
			if not is_nan(number) and not is_inf(number):
				return number
	return 0.0


func _has_heading(data: Dictionary) -> bool:
	return data.has("heading_degrees") or data.has("heading_radians") or data.has("heading") or data.has("yaw")


func _heading_degrees(data: Dictionary) -> float:
	if data.has("heading_degrees"):
		return _number(data, ["heading_degrees"])
	return rad_to_deg(_number(data, ["heading_radians", "heading", "yaw"]))


func _emit_if_changed() -> void:
	var next_snapshot := snapshot()
	if next_snapshot == _last_emitted_snapshot:
		return
	_last_emitted_snapshot = next_snapshot.duplicate(true)
	changed.emit(next_snapshot.duplicate(true))
