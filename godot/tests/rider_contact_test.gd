extends "res://tests/test_case.gd"

const Presentation := preload("res://player/rider_presentation.gd")
const DT := 1.0 / 60.0
# Millimetre contact tolerances catch sliding; continuity allows fast human motion
# up to 12 m/s, while rejecting a visible 20+ cm one-frame teleport.
const CONTACT_EPS := 0.003
const FRAME_TRAVEL_LIMIT := 0.20
var _failures: Array[String] = []
var _maxima: Dictionary = {}
var _where: Dictionary = {}
var _previous: Dictionary = {}
var _lifted: Dictionary = {}
var _replanted: Dictionary = {}
var _released: Dictionary = {}
var _wave_time := 0.0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var started := Time.get_ticks_msec()
	for side in [-1.0, 1.0]:
		for maneuver in [&"tack", &"gybe"]:
			await _exercise(side, maneuver)
	for key in _maxima:
		print("CONTACT METRIC %s=%.6f at %s" % [key, _maxima[key], _where[key]])
	print("rider_contact_test runtime: %.2fs" % ((Time.get_ticks_msec() - started) / 1000.0))
	if _failures.is_empty():
		print("PASS rider_contact_test: both-side maneuvers, cancellation, reversal, recovery, mesh contacts and physical isolation")
		quit(0)
	else:
		for failure in _failures:
			push_error(failure)
		quit(1)

func _exercise(wind_side: float, maneuver: StringName) -> void:
	var body := CharacterBody3D.new()
	root.add_child(body)
	body.position = Vector3(12.0, 0.52, -8.0)
	body.rotation = Vector3(0.05, 0.7, -0.04)
	body.velocity = Vector3(3.0, 0.0, 4.0)
	var visual := Presentation.new()
	body.add_child(visual)
	await process_frame
	var label := "%s side %+.0f" % [maneuver, wind_side]
	_expect(visual.uses_authored_visuals(), label + " requires the imported authored rider")
	for side in ["Left", "Right"]:
		for part in ["Thigh", "Shin", "Foot", "UpperArm", "Forearm", "Hand"]:
			if not visual._sailing_parts.has(side + part):
				_expect(false, "missing visible mesh " + side + part)
				body.queue_free()
				await process_frame
				return
	var original_transform := body.transform
	var original_velocity := body.velocity
	var frame := Presentation.Frame.new()
	frame.sail_rotation_angle = wind_side * 0.66
	frame.maneuver_start_wind_side = wind_side
	frame.apparent_wind = Vector3.RIGHT * wind_side * 8.0
	frame.true_wind = frame.apparent_wind
	for tick in 120:
		visual.advance(frame, DT)
	_previous.clear()
	_lifted.clear()
	_replanted.clear()
	_released.clear()
	for tick in 180:
		frame.rider_lean_ratio = sin(tick * DT * 2.0) * 0.8
		frame.heel_angle = sin(tick * DT) * 0.16
		frame.water_pitch = cos(tick * DT * 1.2) * 0.06
		frame.sail_rotation_angle = wind_side * (0.66 + sin(tick * DT) * 0.40)
		_advance(visual, frame, label + " steady %d" % tick)
	var starting_feet: Dictionary = {}
	for side in ["Left", "Right"]:
		starting_feet[side] = visual.to_local(_point(visual, side + "Foot", side + "Foot"))
	frame.maneuver = maneuver
	for tick in 181:
		var p := tick / 180.0
		frame.maneuver_progress = p
		frame.sail_rotation_angle = lerpf(wind_side * 0.66, -wind_side * 0.66, smoothstep(0.2, 0.8, p))
		_advance(visual, frame, label + " crossing %d" % tick)
	frame.maneuver = &"none"
	for tick in 300:
		_advance(visual, frame, label + " settling %d" % tick)
	for side in ["Left", "Right"]:
		var settled_foot := visual.to_local(_point(visual, side + "Foot", side + "Foot"))
		_expect(absf(settled_foot.z - starting_feet[side].z) > 0.30, label + " " + side + " foot changes fore-aft stance across the turn")
		_expect(_lifted.get(side, false), label + " " + side + " foot visibly lifts while released")
		_expect(_replanted.get(side, false), label + " " + side + " foot replants after stepping")
		_expect(_released.get(side, false), label + " " + side + " hand releases during boom transfer")
		_expect(bool(visual.stance.foot_support[side]) and bool(visual.stance.hand_gripping[side]), label + " ends with both feet and hands supported")
	# Cross the side-selection region, cancel while a transfer is in flight,
	# then immediately reverse. Include the exact cancellation frame in metrics.
	for cancel_progress in [0.42, 0.54, 0.66]:
		frame.maneuver = maneuver
		frame.maneuver_start_wind_side = -wind_side
		for tick in 61:
			frame.maneuver_progress = tick / 60.0 * cancel_progress
			frame.sail_rotation_angle = lerpf(-wind_side * 0.66, wind_side * 0.66, frame.maneuver_progress)
			_advance(visual, frame, label + " pre-cancel %.2f/%d" % [cancel_progress, tick])
		frame.maneuver = &"none"
		for tick in 90:
			frame.sail_rotation_angle = -wind_side * 0.66
			_advance(visual, frame, label + " reversal %.2f/%d" % [cancel_progress, tick])
	# Recovery progresses on the same presentation without an artificial reset.
	frame.wipeout_push_local = Vector3(wind_side, 0.0, 0.25).normalized()
	for phase in [&"catapult", &"treading", &"climbing"]:
		frame.recovery_phase = phase
		var duration: float = {&"catapult": WindSurfer.CATAPULT_DURATION_SECONDS, &"treading": WindSurfer.TREADING_DURATION_SECONDS, &"climbing": WindSurfer.CLIMB_DURATION_SECONDS}[phase]
		var ticks := roundi(duration / DT)
		for tick in range(ticks + 1):
			frame.recovery_progress = float(tick) / ticks
			frame.recovery_elapsed_seconds = tick * DT
			_advance(visual, frame, label + " %s %d" % [phase, tick])
	frame.recovery_phase = &"riding"
	for tick in 120:
		_advance(visual, frame, label + " recovery return %d" % tick)
	for side in ["Left", "Right"]:
		_expect(bool(visual.stance.foot_support[side]) and bool(visual.stance.hand_gripping[side]), label + " recovery settles into supported sailing")
	_expect(body.transform.is_equal_approx(original_transform) and body.velocity == original_velocity, label + " presentation preserves body transform and velocity")
	# Respawn during a released reach must discard old world-space contacts.
	frame.sail_rotation_angle *= -1.0
	for tick in 12:
		visual.advance(frame, DT)
	body.position += Vector3(40.0, 0.0, -30.0)
	visual.reset_pose(0.0, frame.sail_rotation_angle)
	_previous.clear()
	for tick in 60:
		_advance(visual, frame, label + " respawn %d" % tick)
		_expect(visual._rider_rig.position.length() < 2.0, "respawn discards stale world-space hand contacts")
	body.queue_free()
	await process_frame

# Convert an authored joint into the mesh's local coordinates once via its
# original transform, then observe that point through the actual posed mesh.
func _point(visual: Presentation, part_key: String, joint_key: String) -> Vector3:
	var part: Node3D = visual._sailing_parts[part_key]
	var rest: Transform3D = visual._rider_part_base_rig_transforms[part]
	return part.to_global(rest.affine_inverse() * visual._sailing_joints[joint_key])

func _advance(visual: Presentation, frame: Presentation.Frame, label: String) -> void:
	# Keep the sea moving throughout transfers, reversals and recovery, not just
	# during steady sailing. Exercise the full-swell pitch envelope and support.
	_wave_time += DT
	frame.water_pitch = sin(_wave_time * 1.6) * 0.24
	frame.water_pitch_rate = cos(_wave_time * 1.6) * 0.384
	frame.water_acceleration = sin(_wave_time * 2.0) * 4.0
	visual.advance(frame, DT)
	_bound("board pitch follows water", absf(visual.rotation.x - frame.water_pitch), 0.00001, label)
	var current: Dictionary = {}
	for side in ["Left", "Right"]:
		var foot := _point(visual, side + "Foot", side + "Foot")
		var hand := _point(visual, side + "Hand", side + "Hand")
		var deck_foot := visual.to_local(foot)
		var supported: bool = visual.stance.foot_support[side]
		current[side + "Foot"] = deck_foot
		current[side + "Supported"] = supported
		current[side + "Hand"] = visual.to_local(hand)
		if supported:
			_bound("support height error", absf(deck_foot.y - 0.19), CONTACT_EPS, label + side)
			if _previous.get(side + "Supported", false):
				_bound("supported foot drift", deck_foot.distance_to(_previous[side + "Foot"]), CONTACT_EPS, label + side)
			if _lifted.get(side, false):
				_replanted[side] = true
			# Check actual boot geometry stays deck aligned, including under heel.
			var boot := visual._sailing_parts[side + "Foot"] as MeshInstance3D
			if boot != null:
				var sole := INF
				for corner in 8:
					sole = minf(sole, visual.to_local(boot.to_global(boot.get_aabb().get_endpoint(corner))).y)
				_bound("sole height error", absf(sole - 0.10), 0.015, label + side)
			else:
				# Skinned rider: the ankle bone rides at the planted foot height.
				var skeleton: Skeleton3D = visual._skeleton
				var ankle := skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone("foot_l" if side == "Left" else "foot_r")).origin
				_bound("ankle height error", absf(visual.to_local(ankle).y - 0.19), 0.03, label + side)
		elif frame.recovery_phase == &"riding" and deck_foot.y > 0.24:
			_lifted[side] = true
		var gripping: bool = visual.stance.hand_gripping[side]
		if not gripping and frame.recovery_phase == &"riding":
			_released[side] = true
		if gripping and (frame.recovery_phase == &"riding" or visual.get_meta(side.to_lower() + "_hand_hold", "") == "boom"):
			# Independent imported boom anchors; never compare with _grip_target,
			# which could agree with a misplaced hand by construction.
			var rail: float = visual.stance.hand_rails[side]
			var grip := ("Front" if side == "Left" else "Back") if rail > 0.0 else ("Back" if side == "Left" else "Front")
			var anchor := visual.find_child("Boom" + ("Port" if rail > 0.0 else "Starboard") + grip + "Target", true, false) as Node3D
			_bound("boom grip error", hand.distance_to(anchor.global_position), CONTACT_EPS, label + side)
		var joints: Dictionary = {}
		for chain in [["Thigh", "Hip", "Knee"], ["Shin", "Knee", "Foot"], ["UpperArm", "Shoulder", "Elbow"], ["Forearm", "Elbow", "Hand"]]:
			var start := _point(visual, side + chain[0], side + chain[1])
			var finish := _point(visual, side + chain[0], side + chain[2])
			var rest_start: Vector3 = visual._sailing_joints[side + chain[1]]
			var rest_finish: Vector3 = visual._sailing_joints[side + chain[2]]
			_bound("segment length error", absf(start.distance_to(finish) - rest_start.distance_to(rest_finish)), CONTACT_EPS, label + side + chain[0])
			if joints.has(chain[1]):
				_bound("joint gap", start.distance_to(joints[chain[1]]), CONTACT_EPS, label + side + chain[1])
			joints[chain[2]] = finish
			current[side + chain[0]] = visual.to_local(finish)
		_bound("boot shin gap", foot.distance_to(joints["Foot"]), CONTACT_EPS, label + side)
		_bound("hand forearm gap", hand.distance_to(joints["Hand"]), CONTACT_EPS, label + side)
	current["Torso"] = visual.to_local(visual._rider_rig.global_position)
	for key in current:
		if current[key] is Vector3:
			var point: Vector3 = current[key]
			_expect(point.is_finite(), label + " finite " + key)
			if _previous.has(key):
				_bound(String(frame.recovery_phase) + " frame travel", point.distance_to(_previous[key]), FRAME_TRAVEL_LIMIT, label + key)
	_previous = current

func _bound(metric: String, value: float, limit: float, label: String) -> void:
	if value > float(_maxima.get(metric, -1.0)):
		_maxima[metric] = value
		_where[metric] = label
	if value > limit:
		var key := "FAIL rider_contact_test: " + metric
		for index in _failures.size():
			if _failures[index].begins_with(key):
				_failures[index] = "%s max %.6f > %.6f at %s" % [key, _maxima[metric], limit, _where[metric]]
				return
		_failures.append("%s %.6f > %.6f at %s" % [key, value, limit, label])

func _expect(condition: bool, message: String) -> void:
	if not condition and not _failures.has(message):
		_failures.append(message)
