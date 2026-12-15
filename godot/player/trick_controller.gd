class_name TrickController
extends RefCounted

## Deterministic trick, combo, flow, and rail state. RiderSim owns input and
## physical movement, while this controller owns scoring and produces rider
## presentation and rail-motion snapshots.

## Emitted whenever the observable freestyle state dictionary changes.
signal state_updated(data: Dictionary)
## Emitted when a clean water landing banks at least one air trick.
signal landed(label: String, score: int, combo_count: int, total_score: int)
## Emitted when an unsafe landing, unfinished signature, wipeout, or lost rail
## balance cancels pending points.
signal bailed(reason: String, lost_score: int)
## Emitted when the board locks onto a grind rail.
signal grind_started(label: String)
## Emitted when a grind finishes cleanly or ends in a balance bail.
signal grind_ended(label: String, score: int)
## Emitted when the rider commits to the full-flow signature move.
signal signature_started(label: String)
## Emitted when a banked trick or grind grants a bounded boost recharge.
signal boost_reward_requested(amount: float)

const SPIN_RATE_DEGREES := 360.0
const FLIP_RATE_DEGREES := 300.0
const MIN_GRAB_SECONDS := 0.18
const SPIN_LANDING_TOLERANCE_DEGREES := 55.0
const FLIP_LANDING_TOLERANCE_DEGREES := 62.0
const SIGNATURE_MIN_COMMIT_SECONDS := 0.20
const SIGNATURE_DURATION_SECONDS := 0.82
const SIGNATURE_SCORE := 2400
const MIN_GRIND_SPEED_MPS := 2.8
const MAX_GRIND_SPEED_MPS := 20.0
const GRIND_POP_IMPULSE_MPS := 5.8
const MIN_RAIL_ALIGNMENT := 0.58
## Named freestyle moves recognised from the air's rotation and takeoff facts
## (see begin_airborne). Each entry states its rule. The same rotation from the
## wrong entry scores as a plain spin or flip, and `entry_note` explains what
## the named move needed. Flips are signed by board pitch (forward is negative),
## and spins are signed by yaw ("downwind" turns the bow away from the wind).
const NAMED_MOVES: Array[Dictionary] = [
	{"label": "Double Forward Loop", "flip": -720, "spin": 0, "score": 2600, "rule": "two forward rotations off a crest or ramp at speed"},
	{"label": "Forward Loop", "flip": -360, "spin": 0, "score": 1100, "rule": "a forward rotation off a crest or ramp at speed"},
	{"label": "Backloop", "flip": 360, "spin": 0, "score": 900, "rule": "a backward rotation at speed"},
	{"label": "Spock", "flip": 0, "spin": 360, "score": 1300, "rule": "a full downwind spin popped from the plane on a reach"},
	{"label": "Vulcan", "flip": 0, "spin": 180, "score": 800, "rule": "a half downwind spin popped from the plane on a reach"},
	{"label": "Air Jibe", "flip": 0, "spin": 180, "score": 700, "rule": "a half downwind spin off the wind"},
	{"label": "Table Top", "flip": 0, "spin": 0, "score": 600, "rule": "a held Fin Reach in big air at speed"},
]
## Entry thresholds: "at speed" for loops and table tops, the backloop's
## speed, planing for a pop, and the wind angles of a reach and off the wind.
const LOOP_SPEED_MPS := 9.0
const BACKLOOP_SPEED_MPS := 6.0
const TABLE_TOP_SPEED_MPS := 7.0
const TABLE_TOP_AIR_SECONDS := 0.9
const TABLE_TOP_HOLD_SECONDS := 0.4
const POP_PLANING := 0.6
const REACH_DEGREES := Vector2(60.0, 110.0)
const OFF_THE_WIND_DEGREES := 110.0

## How fast spins and flips rotate on the rider's board (BoardTypes `spin`).
var rotation_scale := 1.0
## Cumulative banked freestyle score for the current run.
var total_score := 0
## Unbanked points from the active air or rail grind.
var pending_score := 0
## Number of consecutive banked trick or grind elements without a bail.
var combo_count := 0
## Normalized freestyle Flow meter in 0..1 that unlocks the signature move at 1.
var flow := 0.0
## Display label describing the active or most recently landed trick or grind.
var current_label := ""
## After a landing, what a named move the air resembled needed but missed.
var entry_note := ""
## Takeoff conditions recorded when this air began (see begin_airborne).
var takeoff: Dictionary = {}
## Whether the board is currently locked onto a grind rail.
var grinding := false
## Signed rail balance offset in -1..1. Exceeding 1 triggers a balance bail.
var grind_balance := 0.0
## Short machine-readable summary of the latest trick lifecycle outcome.
var last_result := "idle"

## Whether an airborne trick opportunity is currently open.
var opportunity_active := false
## Accumulated yaw spin angle in degrees during the active air.
var spin_degrees := 0.0
## Accumulated pitch flip angle in degrees during the active air.
var flip_degrees := 0.0
## Elapsed seconds since the active air began.
var air_time := 0.0
## Name of the grab currently held, or empty if none.
var current_grab := ""
## Whether the Storm Orbit signature move is currently executing.
var signature_active := false
## Whether the active signature move has completed its required duration.
var signature_complete := false

var _grab_elapsed := 0.0
var _signature_elapsed := 0.0
var _completed_grabs: Dictionary = {}
var _landed_counts: Dictionary = {}
# Pending elements since the last water landing, in order: an air trick
# carried onto a rail ({kind "air", label, base_score, signature}) and each
# clean grind ({kind "rail", label, base_score}). A clean water landing banks
# them, and a bail loses them.
var _chain: Array[Dictionary] = []
# Just off a rail with the balance keys still held (see update_airborne).
var _rail_controls_held := false
var _last_state: Dictionary = {}
var _rail_label := ""
var _rail_start := Vector3.ZERO
var _rail_end := Vector3.ZERO
var _rail_direction := Vector3.FORWARD
var _rail_length := 0.0
var _rail_progress := 0.0
var _rail_travel_sign := 1.0
var _rail_speed := 0.0
var _rail_ride_height := 0.56
var _rail_multiplier := 1.0
var _grind_score_float := 0.0
var _grind_time := 0.0
var _grind_drift_phase := 0.0

## Starts an air. `takeoff_facts` describes how it began, for named moves:
## `speed_mps`, `planing`, `wind_off_bow_degrees`, `downwind_spin` (+1 when a
## positive spin turns the bow downwind, -1 the other way), `kicker` (left a
## crest, a ramp or a rising wave face) and `source` ("pop", "launch", "rail").
## Without it the air scores plain spins, flips and grabs.
func begin_airborne(preserve_last_result: bool = false, takeoff_facts: Dictionary = {}) -> void:
	if opportunity_active or grinding:
		return
	_clear_air()
	takeoff = takeoff_facts.duplicate()
	entry_note = ""
	_rail_controls_held = str(takeoff.get("source", "")) == "rail"
	opportunity_active = true
	pending_score = 0
	current_label = ""
	if not preserve_last_result:
		last_result = "airborne"
	_publish_state(true)

## Advances airborne spin, flip, grab, and signature trick progress for one tick.
func update_airborne(
	delta: float,
	spin_input: float,
	flip_input: float,
	grab_left: bool,
	grab_right: bool,
	signature_pressed: bool
) -> void:
	if not opportunity_active or grinding:
		return
	var step := maxf(delta, 0.0)
	air_time += step
	# Off a rail, A/D (and W/S) were balancing it: they spin and flip only once
	# released, so a held correction does not turn into an under-rotation.
	if _rail_controls_held:
		if absf(spin_input) < 0.2 and absf(flip_input) < 0.2:
			_rail_controls_held = false
		else:
			spin_input = 0.0
			flip_input = 0.0
	var signature_started_now := false
	if (
		signature_pressed
		and not signature_active
		and flow >= 0.999
		and air_time >= SIGNATURE_MIN_COMMIT_SECONDS
	):
		_finalize_current_grab()
		signature_active = true
		signature_complete = false
		_signature_elapsed = 0.0
		# The orbit replaces the free rotation and ends on a whole turn, so a
		# spin or flip begun before it must not be judged at landing.
		spin_degrees = 0.0
		flip_degrees = 0.0
		flow = 0.0
		current_label = "Storm Orbit"
		last_result = "signature"
		signature_started.emit("Storm Orbit")
		signature_started_now = true
	if signature_active:
		if not signature_started_now:
			_signature_elapsed += step
		signature_complete = _signature_elapsed >= SIGNATURE_DURATION_SECONDS
		pending_score = SIGNATURE_SCORE
		current_label = "Storm Orbit"
		_publish_state()
		return
	spin_degrees += clampf(spin_input, -1.0, 1.0) * SPIN_RATE_DEGREES * rotation_scale * step
	flip_degrees += clampf(flip_input, -1.0, 1.0) * FLIP_RATE_DEGREES * rotation_scale * step
	var next_grab := _grab_from_input(grab_left, grab_right)
	if next_grab != current_grab:
		_finalize_current_grab()
		current_grab = next_grab
		_grab_elapsed = 0.0
	if not current_grab.is_empty():
		_grab_elapsed += step
	_refresh_airborne_preview()
	_publish_state()

## Evaluates touchdown safety and either banks the pending trick chain or bails.
func resolve_landing() -> Dictionary:
	if not opportunity_active:
		return {}
	_finalize_current_grab()
	if signature_active and not signature_complete:
		return bail("Unfinished Storm Orbit")
	var safety := _landing_safety()
	if not bool(safety.safe):
		return bail(String(safety.reason))
	var scored := _score_airborne()
	entry_note = str(scored.get("note", ""))
	var was_signature := signature_complete
	_clear_air()
	# A rail is part of the air: what was carried onto a rail, and each clean
	# grind, banks with this landing, in order.
	var elements := _chain.duplicate()
	_chain.clear()
	if not scored.label.is_empty() and int(scored.base_score) > 0:
		elements.append({"kind": "air", "label": scored.label, "base_score": int(scored.base_score), "signature": was_signature})
	if elements.is_empty():
		pending_score = 0
		current_label = ""
		last_result = "no_trick"
		_publish_state(true)
		return {"landed": true, "label": "", "score": 0, "boost_reward": 0.0}
	var banked_total := 0
	var boost_total := 0.0
	var variety_multiplier := 1.0
	var labels := PackedStringArray()
	var has_air := false
	for element in elements:
		var banked := _bank(element)
		banked_total += banked.score
		boost_total += banked.boost_reward
		if element.kind == "air":
			variety_multiplier = banked.variety_multiplier
			has_air = true
		labels.append(element.label)
	pending_score = 0
	current_label = " + ".join(labels)
	last_result = "landed"
	# One announcement for the whole chain. A grind alone was already announced
	# by grind_ended at the rail, so it is not a landed trick.
	if has_air:
		landed.emit(current_label, banked_total, combo_count, total_score)
	_publish_state(true)
	return {
		"landed": true,
		"label": current_label,
		"score": banked_total,
		"boost_reward": boost_total,
		"variety_multiplier": variety_multiplier,
		"entry_note": entry_note,
	}


# Banks one landed element: an air trick, with the variety and combo
# multipliers, or a clean grind at its rail score.
func _bank(element: Dictionary) -> Dictionary:
	var label: String = element.label
	var base := int(element.base_score)
	var banked := base
	var variety_multiplier := 1.0
	var boost_reward := 0.0
	if element.kind == "rail":
		combo_count += 1
		total_score += banked
		flow = clampf(flow + 0.08 + minf(float(banked) / 5000.0, 0.25), 0.0, 1.0)
		if banked > 0:
			boost_reward = minf(0.10, 0.03 + float(banked) / 15000.0)
	else:
		var repetition_count := int(_landed_counts.get(label, 0))
		variety_multiplier = maxf(0.35, pow(0.72, repetition_count))
		var combo_multiplier := 1.0 + minf(float(combo_count), 5.0) * 0.12
		banked = maxi(1, int(round(float(base) * variety_multiplier * combo_multiplier)))
		_landed_counts[label] = repetition_count + 1
		combo_count += 1
		total_score += banked
		flow = clampf(flow + 0.14 + minf(float(banked) / 4200.0, 0.34), 0.0, 1.0)
		boost_reward = 0.30 if bool(element.get("signature", false)) else minf(0.16, 0.045 + float(banked) / 12000.0)
	if boost_reward > 0.0:
		boost_reward_requested.emit(boost_reward)
	return {"score": banked, "boost_reward": boost_reward, "variety_multiplier": variety_multiplier}


# Reaching a rail ends the air without landing it. A trick that was safe to
# land is carried onto the rail as pending, while an unsafe rotation or an
# unfinished Storm Orbit is saved by the rail and scores nothing without bailing.
func _carry_air_onto_rail() -> void:
	_finalize_current_grab()
	var safety := _landing_safety()
	if (signature_active and not signature_complete) or not bool(safety.safe):
		entry_note = "Saved on the rail"
	else:
		var scored := _score_airborne()
		entry_note = str(scored.get("note", ""))
		if not scored.label.is_empty() and int(scored.base_score) > 0:
			_chain.append({"kind": "air", "label": scored.label, "base_score": int(scored.base_score), "signature": signature_complete})
	_clear_air()


func _clear_air() -> void:
	opportunity_active = false
	spin_degrees = 0.0
	flip_degrees = 0.0
	air_time = 0.0
	current_grab = ""
	_grab_elapsed = 0.0
	_completed_grabs.clear()
	signature_active = false
	signature_complete = false
	_signature_elapsed = 0.0


func _chain_score() -> int:
	var total := 0
	for element in _chain:
		total += int(element.base_score)
	return total

## Cancels the active air or rail chain, penalizes Flow, resets combo count,
## and emits bail notifications.
func bail(reason: String) -> Dictionary:
	if not opportunity_active and not grinding:
		return {"landed": false, "bailed": false, "reason": reason, "lost_score": 0}
	# A bail loses the whole chain: the air and every rail since the last
	# water landing.
	var lost := pending_score + _chain_score()
	var was_grinding := grinding
	var bailed_rail_label := _rail_label
	var had_trick := opportunity_active and (lost > 0 or _has_rotation_attempt() or signature_active)
	_clear_active_state()
	combo_count = 0
	flow = maxf(0.0, flow - 0.28)
	last_result = "bailed: " + reason
	if had_trick:
		bailed.emit(reason, lost)
	elif was_grinding:
		bailed.emit(reason, lost)
		grind_ended.emit(bailed_rail_label, 0)
	_publish_state(true)
	return {"landed": false, "bailed": true, "reason": reason, "lost_score": lost}

## Resets all freestyle totals, combo, Flow, variety tracking, and active state.
func reset() -> void:
	total_score = 0
	combo_count = 0
	flow = 0.0
	_landed_counts.clear()
	_clear_active_state()
	last_result = "reset"
	_publish_state(true)

## Clears active air and grind state without wiping banked totals or Flow.
func clear_active_state() -> void:
	_clear_active_state()
	last_result = "cleared"
	_publish_state(true)

## Tests candidate `rails` and locks onto the closest aligned rail within snap
## range when eligible.
func try_begin_grind(
	player_position: Vector3,
	player_velocity: Vector3,
	rails: Array,
	eligible: bool
) -> Dictionary:
	if not eligible or grinding:
		return {"acquired": false}
	var horizontal_velocity := Vector3(player_velocity.x, 0.0, player_velocity.z)
	var horizontal_speed := horizontal_velocity.length()
	if horizontal_speed < MIN_GRIND_SPEED_MPS:
		return {"acquired": false}
	var best: Dictionary = {}
	var best_distance := INF
	for rail_variant in rails:
		var rail := rail_variant as Node3D
		if not is_instance_valid(rail):
			continue
		var local_start_variant: Variant = rail.get_meta("rail_start", false)
		var local_end_variant: Variant = rail.get_meta("rail_end", false)
		if not local_start_variant is Vector3 or not local_end_variant is Vector3:
			continue
		var start := rail.to_global(local_start_variant as Vector3)
		var finish := rail.to_global(local_end_variant as Vector3)
		var segment := finish - start
		var length := segment.length()
		if length < 0.25:
			continue
		var direction := segment / length
		var flat_direction := Vector3(direction.x, 0.0, direction.z)
		if flat_direction.length_squared() < 0.01:
			continue
		flat_direction = flat_direction.normalized()
		var alignment := absf(horizontal_velocity.normalized().dot(flat_direction))
		if alignment < MIN_RAIL_ALIGNMENT:
			continue
		var aligned_speed := absf(horizontal_velocity.dot(flat_direction))
		if aligned_speed < MIN_GRIND_SPEED_MPS:
			continue
		var progress := clampf((player_position - start).dot(segment) / segment.length_squared(), 0.0, 1.0)
		var closest := start + segment * progress
		var distance := player_position.distance_to(closest)
		var snap_radius := maxf(0.1, float(rail.get_meta("snap_radius", 1.25)))
		if distance > snap_radius or distance >= best_distance:
			continue
		best_distance = distance
		best = {
			"rail": rail,
			"start": start,
			"end": finish,
			"direction": direction,
			"length": length,
			"progress": progress,
			"travel_sign": 1.0 if horizontal_velocity.dot(flat_direction) >= 0.0 else -1.0,
			"speed": clampf(aligned_speed, MIN_GRIND_SPEED_MPS, MAX_GRIND_SPEED_MPS),
			"ride_height": maxf(0.0, float(rail.get_meta("ride_height", 0.56))),
			"multiplier": clampf(float(rail.get_meta("score_multiplier", 1.0)), 0.1, 8.0),
			"label": String(rail.get_meta("rail_label", rail.name)),
		}
	if best.is_empty():
		return {"acquired": false}
	if opportunity_active:
		_carry_air_onto_rail()
	_rail_start = best.start
	_rail_end = best.end
	_rail_direction = best.direction
	_rail_length = best.length
	_rail_progress = best.progress
	_rail_travel_sign = best.travel_sign
	_rail_speed = best.speed
	_rail_ride_height = best.ride_height
	_rail_multiplier = best.multiplier
	_rail_label = best.label
	_grind_score_float = 0.0
	_grind_time = 0.0
	_grind_drift_phase = _label_phase(_rail_label)
	grind_balance = 0.0
	grinding = true
	pending_score = 0
	current_label = _rail_label + " • Centered Carve"
	last_result = "grinding"
	grind_started.emit(_rail_label)
	_publish_state(true)
	return {
		"acquired": true,
		"position": _rail_position(),
		"velocity": _rail_velocity(),
		"direction": _rail_direction * _rail_travel_sign,
		"label": _rail_label,
	}

## Advances rail travel, balance drift, score accrual, and pop or endpoint exit.
func update_grind(delta: float, steer_input: float, pop_pressed: bool) -> Dictionary:
	if not grinding:
		return {"active": false}
	var step := maxf(delta, 0.0)
	_grind_time += step
	var drift_rate := sin(_grind_time * 1.85 + _grind_drift_phase) * 0.22
	grind_balance += (clampf(steer_input, -1.0, 1.0) * 1.18 + drift_rate) * step
	var balance_quality := 1.0 - clampf(absf(grind_balance), 0.0, 1.0)
	var score_rate := (80.0 + _rail_speed * 12.0) * (0.45 + balance_quality * 0.55) * _rail_multiplier
	_grind_score_float += score_rate * step
	pending_score = maxi(0, int(round(_grind_score_float)))
	current_label = _rail_label + " • " + _grind_pose_label()
	if absf(grind_balance) > 1.0:
		return _finish_grind(false, "balance")
	if pop_pressed:
		return _finish_grind(true, "pop")
	_rail_progress += _rail_travel_sign * _rail_speed * step / _rail_length
	if _rail_progress <= 0.0 or _rail_progress >= 1.0:
		_rail_progress = clampf(_rail_progress, 0.0, 1.0)
		return _finish_grind(true, "endpoint")
	_publish_state()
	return {
		"active": true,
		"position": _rail_position(),
		"velocity": _rail_velocity(),
		"direction": _rail_direction * _rail_travel_sign,
		"label": current_label,
	}

## Returns a snapshot dictionary of the current freestyle score, combo, Flow,
## and grind state for HUD and telemetry consumers.
func get_state() -> Dictionary:
	return {
		"total_score": total_score,
		# Everything at stake: this air or grind, plus the chain behind it.
		"pending_score": pending_score + _chain_score(),
		"chain_count": _chain.size(),
		"combo_count": combo_count,
		"flow": flow,
		"current_label": current_label,
		"grinding": grinding,
		"grind_balance": grind_balance,
		"last_result": last_result,
		"entry_note": entry_note,
	}

## Returns the active trick's Euler presentation rotation in radians.
func get_presentation_rotation() -> Vector3:
	if not opportunity_active:
		return Vector3.ZERO
	if signature_active:
		var progress := clampf(_signature_elapsed / SIGNATURE_DURATION_SECONDS, 0.0, 1.0)
		return Vector3(progress * TAU, progress * TAU * 1.25, sin(progress * PI) * 0.22)
	return Vector3(deg_to_rad(flip_degrees), deg_to_rad(spin_degrees), 0.0)

func _clear_active_state() -> void:
	_clear_air()
	_chain.clear()
	grinding = false
	grind_balance = 0.0
	pending_score = 0
	current_label = ""
	entry_note = ""
	_clear_rail_data()

func _finish_grind(clean: bool, reason: String) -> Dictionary:
	var label := _rail_label
	var position := _rail_position()
	var direction := _rail_direction * _rail_travel_sign
	var exit_velocity := direction * _rail_speed
	var score := pending_score
	if reason == "pop":
		exit_velocity.y += GRIND_POP_IMPULSE_MPS
	elif not clean:
		exit_velocity += Vector3.UP * 1.2
		var side := direction.cross(Vector3.UP).normalized()
		exit_velocity += side * signf(grind_balance) * 2.2
	grinding = false
	grind_balance = 0.0
	pending_score = 0
	if clean:
		# A rail is part of the air: the grind stays pending, with whatever was
		# carried onto it, until the next clean water landing banks the chain.
		_chain.append({"kind": "rail", "label": label, "base_score": score})
		current_label = label
		last_result = "grind " + reason
		grind_ended.emit(label, score)
	else:
		var lost := score + _chain_score()
		_chain.clear()
		combo_count = 0
		flow = maxf(0.0, flow - 0.28)
		current_label = ""
		last_result = "bailed: Lost rail balance"
		bailed.emit("Lost rail balance", lost)
		grind_ended.emit(label, 0)
	_clear_rail_data()
	_publish_state(true)
	return {
		"active": false,
		"ended": true,
		"clean": clean,
		"exit_reason": reason,
		"position": position,
		"velocity": exit_velocity,
		"direction": direction,
		"label": label,
		"score": score if clean else 0,
		"lost_score": 0 if clean else score,
	}

func _clear_rail_data() -> void:
	_rail_label = ""
	_rail_start = Vector3.ZERO
	_rail_end = Vector3.ZERO
	_rail_direction = Vector3.FORWARD
	_rail_length = 0.0
	_rail_progress = 0.0
	_rail_travel_sign = 1.0
	_rail_speed = 0.0
	_rail_ride_height = 0.56
	_rail_multiplier = 1.0
	_grind_score_float = 0.0
	_grind_time = 0.0
	_grind_drift_phase = 0.0

func _rail_position() -> Vector3:
	return _rail_start.lerp(_rail_end, clampf(_rail_progress, 0.0, 1.0)) + Vector3.UP * _rail_ride_height

func _rail_velocity() -> Vector3:
	return _rail_direction * _rail_travel_sign * _rail_speed

func _grind_pose_label() -> String:
	if absf(grind_balance) <= 0.35:
		return "Centered Carve"
	return "Nose Balance" if grind_balance > 0.0 else "Tail Balance"

func _label_phase(label: String) -> float:
	var accumulator := 0
	for index in label.length():
		accumulator = (accumulator + label.unicode_at(index) * (index + 1)) % 6283
	return float(accumulator) / 1000.0

func _grab_from_input(left: bool, right: bool) -> String:
	if left and right:
		return "Rig Transfer"
	if left:
		return "Sail Grab"
	if right:
		return "Fin Reach"
	return ""

func _finalize_current_grab() -> void:
	if current_grab.is_empty():
		_grab_elapsed = 0.0
		return
	if _grab_elapsed >= MIN_GRAB_SECONDS:
		_completed_grabs[current_grab] = maxf(float(_completed_grabs.get(current_grab, 0.0)), _grab_elapsed)
	current_grab = ""
	_grab_elapsed = 0.0

func _has_rotation_attempt() -> bool:
	return absf(spin_degrees) >= 45.0 or absf(flip_degrees) >= 70.0

func _landing_safety() -> Dictionary:
	var spin_abs := absf(spin_degrees)
	if spin_abs >= 45.0:
		var spin_target := maxi(180, int(round(spin_abs / 180.0)) * 180)
		if absf(spin_abs - float(spin_target)) > SPIN_LANDING_TOLERANCE_DEGREES:
			return {"safe": false, "reason": "Under-rotated spin" if spin_abs < spin_target else "Over-rotated spin"}
	var flip_abs := absf(flip_degrees)
	if flip_abs >= 70.0:
		var flip_target := maxi(360, int(round(flip_abs / 360.0)) * 360)
		if absf(flip_abs - float(flip_target)) > FLIP_LANDING_TOLERANCE_DEGREES:
			return {"safe": false, "reason": "Under-rotated flip" if flip_abs < flip_target else "Over-rotated flip"}
	return {"safe": true, "reason": ""}

func _score_airborne() -> Dictionary:
	if signature_complete:
		return {"label": "Storm Orbit", "base_score": SIGNATURE_SCORE}
	var parts: Array[String] = []
	var score := 0
	var spin_target := 0
	if absf(spin_degrees) >= 90.0:
		spin_target = maxi(180, int(round(absf(spin_degrees) / 180.0)) * 180)
		score += int(float(spin_target) / 180.0 * 220.0)
	var flip_target := 0
	if absf(flip_degrees) >= 150.0:
		flip_target = maxi(360, int(round(absf(flip_degrees) / 360.0)) * 360)
		score += int(float(flip_target) / 360.0 * 520.0)
	var named := _named_move(spin_target, flip_target)
	if named.has("label"):
		# A named move replaces the plain rotation's name and score.
		score = int(named.score)
		parts.append(str(named.label))
	else:
		if spin_target > 0 and flip_target == 0:
			parts.append("%d°" % spin_target)
		elif spin_target > 0:
			parts.append("%d° Spin" % spin_target)
		if flip_target > 0:
			parts.append("%d° Flip" % flip_target)
	for grab_name in ["Sail Grab", "Fin Reach", "Rig Transfer"]:
		if not _completed_grabs.has(grab_name):
			continue
		var held := float(_completed_grabs[grab_name])
		var base := 650 if grab_name == "Rig Transfer" else (300 if grab_name == "Fin Reach" else 260)
		score += base + int(round(minf(held, 1.2) * 150.0))
		# A Table Top is a held Fin Reach, so it is not named twice.
		if not (grab_name == "Fin Reach" and named.get("label", "") == "Table Top"):
			parts.append(grab_name)
	return {"label": " + ".join(parts), "base_score": score, "note": str(named.get("note", ""))}

# The named move this air's rotation and takeoff make, as {label, score}, or
# {note} when the rotation matches one whose entry was missed, or {}.
func _named_move(spin_target: int, flip_target: int) -> Dictionary:
	if takeoff.is_empty():
		return {}
	var flip := int(signf(flip_degrees)) * flip_target
	var downwind := int(signf(spin_degrees) * signf(float(takeoff.get("downwind_spin", 0.0)))) > 0
	var note := ""
	for move: Dictionary in NAMED_MOVES:
		var shape := false
		if int(move.flip) != 0:
			shape = flip == int(move.flip) and spin_target == 0
		elif int(move.spin) != 0:
			shape = flip_target == 0 and spin_target == int(move.spin) and downwind
		else:
			shape = flip_target == 0 and spin_target == 0 and float(_completed_grabs.get("Fin Reach", 0.0)) >= TABLE_TOP_HOLD_SECONDS
		if not shape:
			continue
		if _entry_met(str(move.label)):
			return {"label": move.label, "score": move.score}
		if note.is_empty():
			note = "%s needs %s" % [move.label, move.rule]
	return {"note": note} if not note.is_empty() else {}

func _entry_met(label: String) -> bool:
	return entry_met(label, takeoff, air_time)

## Whether `takeoff_facts` (see begin_airborne) meet the named move `label`'s
## entry for an air of `air_seconds`. Landings are judged with it, and
## MoveCoach's prompts read it, so a prompt never promises what scoring refuses.
static func entry_met(label: String, takeoff_facts: Dictionary, air_seconds: float) -> bool:
	var speed := float(takeoff_facts.get("speed_mps", 0.0))
	var off_bow := float(takeoff_facts.get("wind_off_bow_degrees", 0.0))
	match label:
		"Double Forward Loop", "Forward Loop":
			return bool(takeoff_facts.get("kicker", false)) and speed >= LOOP_SPEED_MPS
		"Backloop":
			return speed >= BACKLOOP_SPEED_MPS
		"Spock", "Vulcan":
			return (
				str(takeoff_facts.get("source", "")) == "pop"
				and not bool(takeoff_facts.get("kicker", false))
				and float(takeoff_facts.get("planing", 0.0)) >= POP_PLANING
				and off_bow >= REACH_DEGREES.x and off_bow <= REACH_DEGREES.y
			)
		"Air Jibe":
			return off_bow >= OFF_THE_WIND_DEGREES
		"Table Top":
			return speed >= TABLE_TOP_SPEED_MPS and air_seconds >= TABLE_TOP_AIR_SECONDS
	return false

func _refresh_airborne_preview() -> void:
	var preview_grabs := _completed_grabs.duplicate()
	if not current_grab.is_empty() and _grab_elapsed >= MIN_GRAB_SECONDS:
		preview_grabs[current_grab] = _grab_elapsed
	var saved := _completed_grabs
	_completed_grabs = preview_grabs
	var scored := _score_airborne()
	_completed_grabs = saved
	current_label = String(scored.label)
	pending_score = int(scored.base_score)

func _publish_state(force: bool = false) -> void:
	var state := get_state()
	if force or state != _last_state:
		_last_state = state.duplicate(true)
		state_updated.emit(state)
