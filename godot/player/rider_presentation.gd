class_name RiderPresentation
extends Node3D

## Local rider visuals. Frame facts are borrowed only during advance(); this module
## never reads input, changes physical state, or owns recovery timing.
const MastWindsockScript := preload("res://player/mast_windsock.gd")
const SailSurfaceMaterialScript := preload("res://player/sail_surface_material.gd")
const HERO_ASSET_PATH := "res://assets/models/windsurfer_hero.glb"

class Frame extends RefCounted:
	var apparent_wind := Vector3.ZERO
	var true_wind := Vector3.ZERO
	var gust_factor := 0.0
	var sail_force_n := 0.0
	var sheet_tension := 0.0
	var sail_rotation_angle := 0.66
	var landing_compression := 0.0
	var water_pitch := 0.0
	var heel_angle := 0.0
	var rider_lean_ratio := 0.0
	var steering := 0.0
	var planing_factor := 0.0
	var forward_acceleration := 0.0
	var sail_force_world := Vector3.ZERO
	var maneuver: StringName = &"none"
	var maneuver_progress := 0.0
	var maneuver_start_wind_side := 1.0
	var recovery_phase: StringName = &"riding"
	var recovery_elapsed_seconds := 0.0
	var recovery_progress := 0.0
	var wipeout_push_local := Vector3.RIGHT
	var trick_active := false
	var trick_rotation := Vector3.ZERO
	var grinding := false
	var grind_balance := 0.0
	var signature_active := false
	var current_grab := ""
	var current_label := ""

var _hero_asset_path: String
var _sail_pivot: Node3D
var _mast_windsock: MastWindsockScript
var _rider_rig: Node3D
var _sail_surface_material: ShaderMaterial
var _visual_wind_pressure := 0.0
var _visual_gust_strength := 0.0
var _uses_authored_visuals := false
var _rider_base_position := Vector3.ZERO
var _rider_base_rotation := Vector3.ZERO
var _rider_pose_parts: Dictionary = {}
var _rider_part_base_transforms: Dictionary = {}
var _rider_part_base_rig_transforms: Dictionary = {}
var _rider_role_anchors: Dictionary = {}
var _visual_snap_yaw_offset := 0.0
var _sailing_joints: Dictionary = {}
var _sailing_parts: Dictionary = {}
var _sailing_grips: Dictionary = {}


## Empty or unavailable assets select the same procedural fallback used at runtime.
func _init(hero_asset_path: String = HERO_ASSET_PATH) -> void:
	_hero_asset_path = hero_asset_path


func _ready() -> void:
	if not _try_build_authored_rig():
		_build_procedural_rig()
	_build_mast_windsock()
	if _rider_rig != null:
		_rider_base_position = _rider_rig.position
		_rider_base_rotation = _rider_rig.rotation
		_cache_rider_part_transforms()
		_cache_sailing_joints()
	var settings := get_node_or_null("/root/GameSettings")
	if settings != null and not settings.settings_changed.is_connected(_on_visual_settings_changed):
		settings.settings_changed.connect(_on_visual_settings_changed)


## A landing, activity exit or wipeout clears trick offsets without snapping the sail.
func clear_trick_pose(heel_angle: float) -> void:
	_visual_snap_yaw_offset = 0.0
	position = Vector3.ZERO
	rotation = Vector3(0.0, 0.0, heel_angle)
	if _rider_rig != null:
		_rider_rig.position = _rider_base_position
		_rider_rig.rotation = _rider_base_rotation
	_restore_rider_part_transforms()


## A respawn or completed recovery also settles the sail immediately.
func reset_pose(heel_angle: float, sail_rotation_angle: float) -> void:
	clear_trick_pose(heel_angle)
	if _sail_pivot != null:
		_sail_pivot.rotation.y = sail_rotation_angle
		_sail_pivot.rotation.z = 0.0


## Keep visible continuity when the physical board snaps onto a grind rail.
func smooth_snap(local_offset: Vector3, yaw_offset: float) -> void:
	position = local_offset
	_visual_snap_yaw_offset = yaw_offset
	_restore_rider_part_transforms()


## Recovery contact expressed in the board parent's coordinates.
func water_contact_position() -> Vector3:
	var contact := Vector3(0.0, 0.08, 0.44)
	if is_instance_valid(_rider_rig):
		contact = transform * to_local(_rider_rig.global_position)
		contact.y = 0.08
	return contact


func uses_authored_visuals() -> bool:
	return _uses_authored_visuals


func get_sail_surface_material() -> ShaderMaterial:
	return _sail_surface_material


func advance(frame: Frame, delta: float) -> void:
	var apparent := frame.apparent_wind
	var gust_factor := frame.gust_factor
	_apply_trick_visual_pose(delta, frame)
	if _sail_pivot != null:
		if frame.recovery_phase != &"riding":
			var slam_side := signf(frame.wipeout_push_local.x)
			if is_zero_approx(slam_side):
				slam_side = 1.0
			var knocked_down_weight := 1.0
			var water_roll := -slam_side * deg_to_rad(62.0)
			if frame.recovery_phase == &"treading":
				water_roll += sin(frame.recovery_elapsed_seconds * TAU * 0.72) * deg_to_rad(3.5)
			elif frame.recovery_phase == &"climbing":
				var climb_progress := clampf(frame.recovery_progress, 0.0, 1.0)
				knocked_down_weight = 1.0 - smoothstep(0.08, 0.90, climb_progress)
			_sail_pivot.rotation.y = lerp_angle(
				_sail_pivot.rotation.y,
				frame.sail_rotation_angle + slam_side * deg_to_rad(24.0) * knocked_down_weight,
				1.0 - exp(-5.0 * delta)
			)
			_sail_pivot.rotation.z = lerp_angle(
				_sail_pivot.rotation.z,
				water_roll * knocked_down_weight,
				1.0 - exp(-4.8 * delta)
			)
		else:
			_sail_pivot.rotation.y = lerp_angle(_sail_pivot.rotation.y, frame.sail_rotation_angle, 1.0 - exp(-10.0 * delta))
			_sail_pivot.rotation.z = -frame.heel_angle * 0.22 - frame.rider_lean_ratio * deg_to_rad(9.0)
	if _mast_windsock != null:
		# A moving masthead feels apparent wind, just like the loaded sail.
		_mast_windsock.update_from_wind(apparent, gust_factor, delta)
	_update_rider_pose(delta, apparent, frame)
	if _sail_surface_material != null:
		var force_pressure := frame.sail_force_n / 1150.0
		var target_pressure := clampf(force_pressure, 0.0, 1.0)
		var local_force := _sail_pivot.global_basis.inverse() * frame.sail_force_world
		_sail_surface_material.set_shader_parameter("camber_side", -1.0 if local_force.x < 0.0 else 1.0)
		_sail_surface_material.set_shader_parameter("airflow_strength", clampf(apparent.length() / 18.0, 0.0, 1.0))
		_visual_wind_pressure = lerpf(_visual_wind_pressure, target_pressure, 1.0 - exp(-4.8 * delta))
		_visual_gust_strength = lerpf(_visual_gust_strength, gust_factor, 1.0 - exp(-7.2 * delta))
		var sheet_tension := frame.sheet_tension
		SailSurfaceMaterialScript.update_state(
			_sail_surface_material,
			_visual_wind_pressure,
			_visual_gust_strength,
			sheet_tension
		)

func _update_rider_pose(delta: float, _apparent: Vector3, frame: Frame) -> void:
	if _rider_rig == null:
		return
	if frame.recovery_phase != &"riding":
		_update_wipeout_rider_pose(delta, frame)
		return
	if frame.trick_active:
		_update_trick_rider_pose(delta, frame)
		return
	_restore_rider_part_transforms()
	var physical_lean := frame.rider_lean_ratio
	var transfer_pose := 0.0
	if frame.maneuver != &"none":
		transfer_pose = sin(frame.maneuver_progress * PI)
	var target_position := _rider_base_position
	target_position.x += physical_lean * 0.26
	target_position.y -= frame.landing_compression * 0.14
	target_position.y -= absf(physical_lean) * 0.08 + absf(frame.steering) * 0.035 + frame.planing_factor * 0.025
	target_position.z += clampf(frame.forward_acceleration / 5.0, -1.0, 1.0) * 0.035
	target_position.y -= transfer_pose * (0.06 if frame.maneuver == &"gybe" else 0.02)
	target_position.z -= transfer_pose * (0.10 if frame.maneuver == &"tack" else 0.04)
	_rider_rig.position = _rider_rig.position.lerp(target_position, 1.0 - exp(-7.0 * delta))
	var target_rotation := _rider_base_rotation
	target_rotation.z -= physical_lean * deg_to_rad(12.0)
	target_rotation.y += transfer_pose * deg_to_rad(10.0) * frame.maneuver_start_wind_side
	_rider_rig.rotation.x = lerp_angle(_rider_rig.rotation.x, target_rotation.x, 1.0 - exp(-7.0 * delta))
	_rider_rig.rotation.y = lerp_angle(_rider_rig.rotation.y, target_rotation.y, 1.0 - exp(-7.0 * delta))
	_rider_rig.rotation.z = lerp_angle(_rider_rig.rotation.z, target_rotation.z, 1.0 - exp(-7.0 * delta))

	_fit_sailing_stance(frame)
	_pose_sailing_limbs(frame)

func _cache_sailing_joints() -> void:
	for rail in ["Port", "Starboard"]:
		for grip in ["Front", "Back"]:
			_sailing_grips[rail + grip] = _sail_pivot.find_child("Boom" + rail + grip + "Target", true, false)
	for side in ["Left", "Right"]:
		for joint in ["Foot", "Knee", "Hip", "Shoulder", "Elbow", "Hand"]:
			var anchor := _rider_rig.find_child("Pose" + side + joint, true, false) as Node3D
			if anchor != null:
				_sailing_joints[side + joint] = _rider_rig.to_local(anchor.global_position)
		for segment in ["Shin", "Thigh", "UpperArm", "Forearm", "Hand"]:
			var part := _rider_rig.find_child("Rider" + side + segment, true, false) as Node3D
			if part != null:
				_sailing_parts[side + segment] = part

func _grip_target(side: String, frame: Frame) -> Vector3:
	# During a hand-over the hands pass across the boom; outside that brief
	# crossing each hand is planted on an authored rail target.
	var port_name := "Front" if side == "Left" else "Back"
	var starboard_name := "Back" if side == "Left" else "Front"
	var port := _sailing_grips["Port" + port_name] as Node3D
	var starboard := _sailing_grips["Starboard" + starboard_name] as Node3D
	var transfer := smoothstep(-0.25, 0.25, frame.sail_rotation_angle)
	return starboard.global_position.lerp(port.global_position, transfer)

func _fit_sailing_stance(frame: Frame) -> void:
	if _sailing_joints.size() != 12:
		return
	# Project the preferred counterbalance stance into the reach of the four
	# planted contacts. Move the torso instead of lengthening an arm or leg.
	for iteration in 8:
		for side in ["Left", "Right"]:
			var shoulder: Vector3 = _sailing_joints[side + "Shoulder"]
			var elbow: Vector3 = _sailing_joints[side + "Elbow"]
			var hand: Vector3 = _sailing_joints[side + "Hand"]
			var reach := shoulder.distance_to(elbow) + elbow.distance_to(hand)
			_fit_contact(_rider_rig.to_global(shoulder), _grip_target(side, frame), reach * 0.98)
		for side in ["Left", "Right"]:
			var hip: Vector3 = _sailing_joints[side + "Hip"]
			var knee: Vector3 = _sailing_joints[side + "Knee"]
			var foot: Vector3 = _sailing_joints[side + "Foot"]
			var reach := hip.distance_to(knee) + knee.distance_to(foot)
			_fit_contact(_rider_rig.to_global(hip), to_global(foot), reach * 0.98)

func _fit_contact(start: Vector3, target: Vector3, reach: float) -> void:
	var offset := target - start
	if offset.length() > reach:
		_rider_rig.global_position += offset.normalized() * (offset.length() - reach)

func _pose_sailing_limbs(frame: Frame) -> void:
	if _sailing_joints.size() != 12:
		# The fallback still communicates a load-dependent crouch and steering.
		_apply_rider_limb_pose(Vector3(0.0, 0.0, frame.steering * 0.12), Vector3(0.0, 0.0, frame.steering * 0.12), Vector3(-absf(frame.steering) * 0.08, 0.0, 0.0), Vector3(-absf(frame.steering) * 0.08, 0.0, 0.0))
		return
	for side in ["Left", "Right"]:
		var foot: Vector3 = _sailing_joints[side + "Foot"]
		var knee: Vector3 = _sailing_joints[side + "Knee"]
		var hip: Vector3 = _sailing_joints[side + "Hip"]
		# Cancel torso translation/lean at the feet: boots stay on the deck.
		var planted := _rider_rig.to_local(to_global(foot))
		var bent_knee := _two_bone_joint(hip, planted, hip.distance_to(knee), knee.distance_to(foot), Vector3(0.0, 0.0, -1.0))
		_pose_segment(side + "Thigh", knee, hip, bent_knee, hip)
		_pose_segment(side + "Shin", foot, knee, planted, bent_knee)
		var shoulder: Vector3 = _sailing_joints[side + "Shoulder"]
		var elbow: Vector3 = _sailing_joints[side + "Elbow"]
		var hand: Vector3 = _sailing_joints[side + "Hand"]
		var hand_target := _rider_rig.to_local(_grip_target(side, frame))
		var bent_elbow := _two_bone_joint(shoulder, hand_target, shoulder.distance_to(elbow), elbow.distance_to(hand), Vector3(0.0, -1.0, 0.15))
		_pose_segment(side + "UpperArm", shoulder, elbow, shoulder, bent_elbow)
		_pose_segment(side + "Forearm", elbow, hand, bent_elbow, hand_target)
		var hand_part: Node3D = _sailing_parts[side + "Hand"]
		var hand_base: Transform3D = _rider_part_base_rig_transforms[hand_part]
		hand_base.origin += hand_target - hand
		hand_part.global_transform = _rider_rig.global_transform * hand_base
		# Expose contact positions for geometry-based playtest assertions.
		set_meta(side.to_lower() + "_foot_world", _rider_rig.to_global(planted))
		set_meta(side.to_lower() + "_hand_world", _rider_rig.to_global(hand_target))

func _two_bone_joint(start: Vector3, end: Vector3, upper: float, lower: float, pole: Vector3) -> Vector3:
	var direction := (end - start).normalized()
	var distance := clampf(start.distance_to(end), absf(upper - lower) + 0.001, upper + lower - 0.001)
	var along := (upper * upper - lower * lower + distance * distance) / (2.0 * distance)
	var height := sqrt(maxf(upper * upper - along * along, 0.0))
	var bend := (pole - direction * pole.dot(direction)).normalized()
	if bend.length_squared() < 0.1:
		bend = direction.cross(Vector3.RIGHT).normalized()
	return start + direction * along + bend * height

func _pose_segment(key: String, base_start: Vector3, base_end: Vector3, start: Vector3, end: Vector3) -> void:
	var part: Node3D = _sailing_parts[key]
	var original := base_end - base_start
	var target := end - start
	var axis := original.normalized()
	var stretch := target.length() / maxf(original.length(), 0.001) - 1.0
	var scale_basis := Basis(Vector3.RIGHT + axis * axis.x * stretch, Vector3.UP + axis * axis.y * stretch, Vector3.BACK + axis * axis.z * stretch)
	var pose_basis := Basis(Quaternion(axis, target.normalized())) * scale_basis
	var mapping := Transform3D(pose_basis, start - pose_basis * base_start)
	part.global_transform = _rider_rig.global_transform * mapping * _rider_part_base_rig_transforms[part]

func _apply_trick_visual_pose(delta: float, frame: Frame) -> void:
	var active := frame.trick_active
	var trick_rotation := frame.trick_rotation if active else Vector3.ZERO
	# Water pitch is physical; the rig must not add a separate decorative bow lift.
	var trim_pitch := frame.water_pitch
	var target_x := trick_rotation.x + (trim_pitch if not active and frame.recovery_phase == &"riding" else 0.0)
	var target_y := trick_rotation.y + _visual_snap_yaw_offset
	var target_z := frame.heel_angle + trick_rotation.z
	if frame.grinding:
		target_z += frame.grind_balance * deg_to_rad(12.0)
	var response := 15.0 if active else 10.0
	var weight := 1.0 - exp(-response * maxf(delta, 0.0))
	if active:
		# Assign unwrapped accumulated angles so a 360/720 continues through the
		# whole revolution instead of lerp_angle choosing the zero-angle shortcut.
		self.rotation.x = target_x
		self.rotation.y = target_y
	else:
		self.rotation.x = target_x
		self.rotation.y = lerp_angle(self.rotation.y, target_y, weight)
	self.rotation.z = lerp_angle(self.rotation.z, target_z, weight)
	self.position = self.position.lerp(Vector3.ZERO, 1.0 - exp(-18.0 * maxf(delta, 0.0)))
	_visual_snap_yaw_offset = lerp_angle(_visual_snap_yaw_offset, 0.0, 1.0 - exp(-18.0 * maxf(delta, 0.0)))

func _update_trick_rider_pose(delta: float, frame: Frame) -> void:
	var target_position := _rider_base_position
	var target_rotation := _rider_base_rotation
	var left_arm := Vector3.ZERO
	var right_arm := Vector3.ZERO
	var left_leg := Vector3.ZERO
	var right_leg := Vector3.ZERO
	if frame.grinding:
		var balance := frame.grind_balance
		target_position.y -= 0.10
		target_position.x += balance * 0.10
		target_rotation.x += deg_to_rad(10.0)
		target_rotation.z -= balance * deg_to_rad(11.0)
		left_arm = Vector3(deg_to_rad(-22.0), 0.0, deg_to_rad(-34.0 - balance * 18.0))
		right_arm = Vector3(deg_to_rad(-22.0), 0.0, deg_to_rad(34.0 - balance * 18.0))
		left_leg = Vector3(deg_to_rad(18.0), 0.0, deg_to_rad(-8.0))
		right_leg = Vector3(deg_to_rad(18.0), 0.0, deg_to_rad(8.0))
	elif frame.signature_active:
		target_position.y += 0.10
		target_rotation.x -= deg_to_rad(8.0)
		left_arm = Vector3(deg_to_rad(-68.0), 0.0, deg_to_rad(-38.0))
		right_arm = Vector3(deg_to_rad(-68.0), 0.0, deg_to_rad(38.0))
		left_leg = Vector3(deg_to_rad(28.0), 0.0, deg_to_rad(-15.0))
		right_leg = Vector3(deg_to_rad(-18.0), 0.0, deg_to_rad(15.0))
	else:
		var grab := frame.current_grab
		if grab.is_empty():
			if "Rig Transfer" in frame.current_label:
				grab = "Rig Transfer"
			elif "Fin Reach" in frame.current_label:
				grab = "Fin Reach"
			elif "Sail Grab" in frame.current_label:
				grab = "Sail Grab"
		match grab:
			"Sail Grab":
				target_position.x -= 0.08
				left_arm = Vector3(deg_to_rad(-58.0), deg_to_rad(-8.0), deg_to_rad(-22.0))
				right_arm = Vector3(deg_to_rad(10.0), 0.0, deg_to_rad(8.0))
			"Fin Reach":
				target_position.z += 0.10
				left_arm = Vector3(deg_to_rad(8.0), 0.0, deg_to_rad(-8.0))
				right_arm = Vector3(deg_to_rad(72.0), deg_to_rad(12.0), deg_to_rad(24.0))
				right_leg = Vector3(deg_to_rad(20.0), 0.0, deg_to_rad(12.0))
			"Rig Transfer":
				target_position.y -= 0.08
				target_rotation.x += deg_to_rad(14.0)
				left_arm = Vector3(deg_to_rad(48.0), deg_to_rad(-12.0), deg_to_rad(-28.0))
				right_arm = Vector3(deg_to_rad(48.0), deg_to_rad(12.0), deg_to_rad(28.0))
				left_leg = Vector3(deg_to_rad(-18.0), 0.0, deg_to_rad(-12.0))
				right_leg = Vector3(deg_to_rad(24.0), 0.0, deg_to_rad(12.0))
	var weight := 1.0 - exp(-12.0 * maxf(delta, 0.0))
	_rider_rig.position = _rider_rig.position.lerp(target_position, weight)
	_rider_rig.rotation.x = lerp_angle(_rider_rig.rotation.x, target_rotation.x, weight)
	_rider_rig.rotation.y = lerp_angle(_rider_rig.rotation.y, target_rotation.y, weight)
	_rider_rig.rotation.z = lerp_angle(_rider_rig.rotation.z, target_rotation.z, weight)
	_apply_rider_limb_pose(left_arm, right_arm, left_leg, right_leg)

func _update_wipeout_rider_pose(delta: float, frame: Frame) -> void:
	match frame.recovery_phase:
		&"treading":
			_update_treading_rider_pose(delta, frame)
			return
		&"climbing":
			_update_climbing_rider_pose(delta, frame)
			return
	var progress := clampf(frame.recovery_progress, 0.0, 1.0)
	var eased := smoothstep(0.0, 1.0, progress)
	var flight_height := sin(progress * PI) * 1.15 - eased * 0.34
	var target_position := _rider_base_position + frame.wipeout_push_local * (2.25 * eased)
	target_position.y += flight_height
	_rider_rig.position = _rider_rig.position.lerp(target_position, 1.0 - exp(-10.0 * delta))
	var tumble_side := signf(frame.wipeout_push_local.x)
	if is_zero_approx(tumble_side):
		tumble_side = 1.0
	var target_rotation := _rider_base_rotation
	target_rotation.x += eased * PI * 1.15
	target_rotation.y += eased * tumble_side * PI * 0.55
	target_rotation.z += eased * tumble_side * PI * 0.9
	_rider_rig.rotation.x = lerp_angle(_rider_rig.rotation.x, target_rotation.x, 1.0 - exp(-10.0 * delta))
	_rider_rig.rotation.y = lerp_angle(_rider_rig.rotation.y, target_rotation.y, 1.0 - exp(-10.0 * delta))
	_rider_rig.rotation.z = lerp_angle(_rider_rig.rotation.z, target_rotation.z, 1.0 - exp(-10.0 * delta))

func _update_treading_rider_pose(delta: float, frame: Frame) -> void:
	var cycle := frame.recovery_elapsed_seconds * TAU * 0.82
	var stroke := sin(cycle)
	var target_position := _recovery_water_position(frame)
	target_position += frame.wipeout_push_local * (sin(cycle * 0.5) * 0.06)
	target_position.y += sin(cycle * 1.15) * 0.10
	_rider_rig.position = _rider_rig.position.lerp(target_position, 1.0 - exp(-8.0 * delta))
	var target_rotation := _rider_base_rotation
	target_rotation.x += deg_to_rad(5.0) + cos(cycle) * deg_to_rad(3.0)
	target_rotation.z += stroke * deg_to_rad(4.0)
	_rider_rig.rotation.x = lerp_angle(_rider_rig.rotation.x, target_rotation.x, 1.0 - exp(-8.5 * delta))
	_rider_rig.rotation.y = lerp_angle(_rider_rig.rotation.y, target_rotation.y, 1.0 - exp(-8.5 * delta))
	_rider_rig.rotation.z = lerp_angle(_rider_rig.rotation.z, target_rotation.z, 1.0 - exp(-8.5 * delta))
	_apply_rider_limb_pose(
		Vector3(deg_to_rad(28.0 + stroke * 34.0), 0.0, deg_to_rad(-16.0)),
		Vector3(deg_to_rad(28.0 - stroke * 34.0), 0.0, deg_to_rad(16.0)),
		Vector3(deg_to_rad(-10.0 - stroke * 24.0), 0.0, deg_to_rad(-8.0)),
		Vector3(deg_to_rad(-10.0 + stroke * 24.0), 0.0, deg_to_rad(8.0))
	)

func _update_climbing_rider_pose(delta: float, frame: Frame) -> void:
	var progress := clampf(frame.recovery_progress, 0.0, 1.0)
	var push_direction := Vector3(frame.wipeout_push_local.x, 0.0, frame.wipeout_push_local.z).normalized()
	var water_position := _recovery_water_position(frame)
	var edge_offset := _board_edge_offset(push_direction)
	var edge_position := _rider_base_position + edge_offset + push_direction * 0.30
	edge_position.y -= 0.82
	var deck_position := _rider_base_position + edge_offset * 0.38
	deck_position.y -= 0.10
	var target_position: Vector3
	if progress < 0.34:
		var reach := smoothstep(0.0, 1.0, progress / 0.34)
		target_position = water_position.lerp(edge_position, reach)
	elif progress < 0.72:
		var hoist := smoothstep(0.0, 1.0, (progress - 0.34) / 0.38)
		target_position = edge_position.lerp(deck_position, hoist)
		target_position.y += sin(hoist * PI) * 0.22
	else:
		var settle := smoothstep(0.0, 1.0, (progress - 0.72) / 0.28)
		target_position = deck_position.lerp(_rider_base_position, settle)
	_rider_rig.position = _rider_rig.position.lerp(target_position, 1.0 - exp(-11.0 * delta))

	var lean_weight := smoothstep(0.08, 0.42, progress) * (1.0 - smoothstep(0.65, 1.0, progress))
	var target_rotation := _rider_base_rotation
	target_rotation.x -= push_direction.z * deg_to_rad(58.0) * lean_weight
	target_rotation.z += push_direction.x * deg_to_rad(58.0) * lean_weight
	_rider_rig.rotation.x = lerp_angle(_rider_rig.rotation.x, target_rotation.x, 1.0 - exp(-11.0 * delta))
	_rider_rig.rotation.y = lerp_angle(_rider_rig.rotation.y, target_rotation.y, 1.0 - exp(-11.0 * delta))
	_rider_rig.rotation.z = lerp_angle(_rider_rig.rotation.z, target_rotation.z, 1.0 - exp(-11.0 * delta))

	var clamber := sin(progress * PI * 3.0)
	var pose_weight := 1.0 - smoothstep(0.70, 1.0, progress)
	_apply_rider_limb_pose(
		Vector3(deg_to_rad(-58.0 + clamber * 15.0) * pose_weight, 0.0, deg_to_rad(-20.0) * pose_weight),
		Vector3(deg_to_rad(-66.0 - clamber * 15.0) * pose_weight, 0.0, deg_to_rad(20.0) * pose_weight),
		Vector3(deg_to_rad(38.0 - clamber * 22.0) * pose_weight, 0.0, deg_to_rad(-12.0) * pose_weight),
		Vector3(deg_to_rad(38.0 + clamber * 22.0) * pose_weight, 0.0, deg_to_rad(12.0) * pose_weight)
	)

func _recovery_water_position(frame: Frame) -> Vector3:
	var result := _rider_base_position + frame.wipeout_push_local * 2.25
	result.y -= 1.45
	return result

func _board_edge_offset(direction: Vector3) -> Vector3:
	if direction.length_squared() < 0.001:
		return Vector3.RIGHT * 0.70
	var flat_direction := Vector3(direction.x, 0.0, direction.z).normalized()
	var ellipse_term := (
		pow(flat_direction.x / 0.70, 2.0)
		+ pow(flat_direction.z / 1.65, 2.0)
	)
	return flat_direction / sqrt(maxf(ellipse_term, 0.001))

func _cache_rider_part_transforms() -> void:
	_rider_pose_parts.clear()
	_rider_part_base_transforms.clear()
	_rider_part_base_rig_transforms.clear()
	_rider_role_anchors.clear()
	_cache_rider_pose_part(&"left_arm", [
		"RiderLeftUpperArm",
		"RiderLeftForearm",
		"RiderLeftHand",
		"LeftArm",
	])
	_cache_rider_pose_part(&"right_arm", [
		"RiderRightUpperArm",
		"RiderRightForearm",
		"RiderRightHand",
		"RightArm",
	])
	_cache_rider_pose_part(&"left_leg", [
		"RiderLeftThigh",
		"RiderLeftShin",
		"LeftLeg",
	])
	_cache_rider_pose_part(&"right_leg", [
		"RiderRightThigh",
		"RiderRightShin",
		"RightLeg",
	])

func _cache_rider_pose_part(role: StringName, candidate_names: Array) -> void:
	var parts: Array[Node3D] = []
	for candidate_name in candidate_names:
		var part := _rider_rig.find_child(String(candidate_name), true, false) as Node3D
		if part == null or parts.has(part):
			continue
		parts.append(part)
		_rider_part_base_transforms[part] = part.transform
		_rider_part_base_rig_transforms[part] = _rider_rig.global_transform.affine_inverse() * part.global_transform
	_rider_pose_parts[role] = parts
	if not parts.is_empty():
		_rider_role_anchors[role] = _role_proximal_anchor(parts)

func _restore_rider_part_transforms() -> void:
	for part_variant in _rider_part_base_transforms.keys():
		var part := part_variant as Node3D
		if part != null and is_instance_valid(part):
			part.transform = _rider_part_base_transforms[part]

func _apply_rider_limb_pose(
	left_arm: Vector3,
	right_arm: Vector3,
	left_leg: Vector3,
	right_leg: Vector3
) -> void:
	_apply_rider_part_rotation(&"left_arm", left_arm)
	_apply_rider_part_rotation(&"right_arm", right_arm)
	_apply_rider_part_rotation(&"left_leg", left_leg)
	_apply_rider_part_rotation(&"right_leg", right_leg)

func _apply_rider_part_rotation(role: StringName, rotation_offset: Vector3) -> void:
	var parts: Array = _rider_pose_parts.get(role, [])
	if parts.is_empty():
		return
	var rotation_basis := Basis.from_euler(rotation_offset)
	var anchor: Vector3 = _rider_role_anchors.get(role, Vector3.ZERO)
	for part_variant in parts:
		var part := part_variant as Node3D
		if part == null or not is_instance_valid(part):
			continue
		var base_rig_transform: Transform3D = _rider_part_base_rig_transforms.get(part, Transform3D.IDENTITY)
		var posed_rig_transform := Transform3D(
			rotation_basis * base_rig_transform.basis,
			anchor + rotation_basis * (base_rig_transform.origin - anchor)
		)
		var parent_3d := part.get_parent() as Node3D
		if parent_3d != null:
			part.global_transform = _rider_rig.global_transform * posed_rig_transform
		else:
			part.transform = posed_rig_transform

func _role_proximal_anchor(parts: Array[Node3D]) -> Vector3:
	var first := parts[0]
	var first_transform: Transform3D = _rider_part_base_rig_transforms.get(first, Transform3D.IDENTITY)
	var first_center := _part_center_in_rider_space(first, first_transform)
	if parts.size() >= 2:
		var second := parts[1]
		var second_transform: Transform3D = _rider_part_base_rig_transforms.get(second, Transform3D.IDENTITY)
		var second_center := _part_center_in_rider_space(second, second_transform)
		var chain_direction := second_center - first_center
		if chain_direction.length_squared() > 0.0001:
			return first_center - chain_direction * 0.5
	var torso_center := _torso_center_in_rider_space()
	if first is MeshInstance3D and (first as MeshInstance3D).mesh != null:
		var bounds := (first as MeshInstance3D).get_aabb()
		var local_center := bounds.get_center()
		var size := bounds.size
		var axis := Vector3.RIGHT
		var half_length := size.x * 0.5
		if size.y >= size.x and size.y >= size.z:
			axis = Vector3.UP
			half_length = size.y * 0.5
		elif size.z >= size.x and size.z >= size.y:
			axis = Vector3.BACK
			half_length = size.z * 0.5
		var first_endpoint := first_transform * (local_center - axis * half_length)
		var second_endpoint := first_transform * (local_center + axis * half_length)
		return first_endpoint if first_endpoint.distance_squared_to(torso_center) <= second_endpoint.distance_squared_to(torso_center) else second_endpoint
	return first_center.lerp(torso_center, 0.5)

func _part_center_in_rider_space(part: Node3D, base_rig_transform: Transform3D) -> Vector3:
	if part is MeshInstance3D and (part as MeshInstance3D).mesh != null:
		return base_rig_transform * (part as MeshInstance3D).get_aabb().get_center()
	return base_rig_transform.origin

func _torso_center_in_rider_space() -> Vector3:
	for candidate in ["RiderTorso", "Torso", "RiderChest", "Chest"]:
		var torso := _rider_rig.find_child(candidate, true, false) as Node3D
		if torso == null:
			continue
		var torso_transform := _rider_rig.global_transform.affine_inverse() * torso.global_transform
		return _part_center_in_rider_space(torso, torso_transform)
	return Vector3(0.0, 1.2, 0.2)

func _try_build_authored_rig() -> bool:
	if _hero_asset_path.is_empty() or not ResourceLoader.exists(_hero_asset_path):
		return false
	var packed := load(_hero_asset_path) as PackedScene
	if packed == null:
		return false
	var hero := packed.instantiate()
	hero.name = "AuthoredWindsurferHero"
	add_child(hero)
	_sail_pivot = hero.find_child("SailRig", true, false) as Node3D
	_rider_rig = hero.find_child("RiderRig", true, false) as Node3D
	if _sail_pivot == null:
		remove_child(hero)
		hero.free()
		return false
	_mark_imported_hero(hero)
	hero.add_to_group("blender_authored_art")
	_uses_authored_visuals = true
	return true

func _mark_imported_hero(root_node: Node) -> void:
	var nodes: Array[Node] = [root_node]
	var cursor := 0
	while cursor < nodes.size():
		var current := nodes[cursor]
		for child in current.get_children():
			nodes.append(child)
		if current is GeometryInstance3D:
			var lower_name := current.name.to_lower()
			var role := ""
			if "sail" in lower_name or "mast" in lower_name or "boom" in lower_name:
				role = "sail"
			elif "board" in lower_name or "fin" in lower_name or "strap" in lower_name:
				role = "board"
			if not role.is_empty():
				current.set_meta("style_role", role)
				current.add_to_group("style_" + role)
			if current is MeshInstance3D and "sailcanopy" in lower_name:
				_attach_sail_surface(current as MeshInstance3D)
		cursor += 1

func _build_procedural_rig() -> void:

	var board_mesh := SphereMesh.new()
	board_mesh.radius = 1.0
	board_mesh.height = 2.0
	board_mesh.radial_segments = 24
	board_mesh.rings = 10
	var board := _mesh_instance("Board", board_mesh, Color("f2e8c7"), "board")
	board.scale = Vector3(0.58, 0.13, 1.92)
	board.position.y = -0.04
	add_child(board)

	_sail_pivot = Node3D.new()
	_sail_pivot.name = "SailPivot"
	_sail_pivot.position = Vector3(0.0, 0.04, -0.28)
	add_child(_sail_pivot)
	_add_cylinder(_sail_pivot, "Mast", Vector3(0.0, 0.0, 0.0), Vector3(0.0, 4.25, 0.0), 0.045, Color("313944"), "sail")
	_add_cylinder(_sail_pivot, "Boom", Vector3(0.0, 1.48, 0.02), Vector3(0.0, 1.38, 1.32), 0.035, Color("343b42"), "sail")
	var sail := _mesh_instance("SailCanopy", _make_sail_mesh(), Color("ed6849"), "sail")
	_sail_pivot.add_child(sail)
	_attach_sail_surface(sail)

	var rider := Node3D.new()
	rider.name = "Rider"
	rider.position = Vector3(0.0, 0.24, 0.50)
	add_child(rider)
	_rider_rig = rider
	_add_cylinder(rider, "Torso", Vector3(0.0, 0.72, 0.0), Vector3(0.0, 1.72, -0.18), 0.19, Color("223b55"), "board")
	_add_cylinder(rider, "LeftLeg", Vector3(-0.18, 0.1, 0.25), Vector3(-0.14, 0.78, 0.0), 0.075, Color("2b3038"), "board")
	_add_cylinder(rider, "RightLeg", Vector3(0.18, 0.1, 0.25), Vector3(0.14, 0.78, 0.0), 0.075, Color("2b3038"), "board")
	_add_cylinder(rider, "LeftArm", Vector3(-0.16, 1.42, -0.1), Vector3(-0.08, 1.28, -0.72), 0.055, Color("d0a47d"), "board")
	_add_cylinder(rider, "RightArm", Vector3(0.16, 1.42, -0.1), Vector3(0.08, 1.43, -0.65), 0.055, Color("d0a47d"), "board")
	var head_mesh := SphereMesh.new()
	head_mesh.radius = 0.16
	head_mesh.height = 0.32
	var head := _mesh_instance("RiderHead", head_mesh, Color("d0a47d"), "board")
	head.position = Vector3(0.0, 1.95, -0.23)
	rider.add_child(head)


func _build_mast_windsock() -> void:
	if _sail_pivot == null:
		return
	_mast_windsock = MastWindsockScript.new()
	_mast_windsock.name = "MastWindsock"
	_mast_windsock.position = Vector3(0.0, _mast_top_in_sail_rig() + 0.16, 0.0)
	_sail_pivot.add_child(_mast_windsock)
	var settings := get_node_or_null("/root/GameSettings")
	_mast_windsock.set_reduced_motion(bool(settings.reduced_motion) if settings != null else false)


func _mast_top_in_sail_rig() -> float:
	var mast := _sail_pivot.find_child("Mast", true, false) as MeshInstance3D
	if mast == null or mast.mesh == null:
		return 4.30
	var bounds := mast.get_aabb()
	var top := -INF
	for x in [bounds.position.x, bounds.end.x]:
		for y in [bounds.position.y, bounds.end.y]:
			for z in [bounds.position.z, bounds.end.z]:
				var point := _sail_pivot.to_local(mast.to_global(Vector3(x, y, z)))
				top = maxf(top, point.y)
	return top if is_finite(top) else 4.30

func _mesh_instance(node_name: String, mesh: Mesh, color: Color, style_role: String) -> MeshInstance3D:
	var instance := MeshInstance3D.new()
	instance.name = node_name
	instance.mesh = mesh
	instance.material_override = _material(color)
	instance.set_meta("style_role", style_role)
	instance.add_to_group("style_" + style_role)
	return instance

func _material(color: Color) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.albedo_color = color
	material.roughness = 0.58
	return material

func _add_cylinder(parent: Node3D, node_name: String, start: Vector3, finish: Vector3, radius: float, color: Color, style_role: String) -> void:
	var direction := finish - start
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = direction.length()
	mesh.radial_segments = 10
	var instance := _mesh_instance(node_name, mesh, color, style_role)
	instance.position = (start + finish) * 0.5
	instance.basis = Basis(Quaternion(Vector3.UP, direction.normalized()))
	parent.add_child(instance)

func _make_sail_mesh() -> ArrayMesh:
	var vertices := PackedVector3Array([
		Vector3(0.02, 0.18, 0.02),
		Vector3(0.02, 4.05, 0.02),
		Vector3(0.02, 0.72, 2.18),
	])
	var normals := PackedVector3Array([Vector3.RIGHT, Vector3.RIGHT, Vector3.RIGHT])
	var uvs := PackedVector2Array([Vector2(0.0, 1.0), Vector2(0.0, 0.0), Vector2(1.0, 1.0)])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	var result := ArrayMesh.new()
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var sail_material := _material(Color("ed6849"))
	sail_material.cull_mode = BaseMaterial3D.CULL_DISABLED
	sail_material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	sail_material.albedo_color.a = 0.93
	result.surface_set_material(0, sail_material)
	return result

func _attach_sail_surface(sail: MeshInstance3D) -> void:
	var settings := get_node_or_null("/root/GameSettings")
	_sail_surface_material = SailSurfaceMaterialScript.create(
		bool(settings.reduced_motion) if settings != null else false
	)
	sail.material_override = _sail_surface_material
	sail.set_meta("wind_deformed_sail", true)

func _on_visual_settings_changed(snapshot: Dictionary) -> void:
	SailSurfaceMaterialScript.apply_reduced_motion(
		_sail_surface_material,
		bool(snapshot.get("reduced_motion", false))
	)
	if _mast_windsock != null:
		_mast_windsock.set_reduced_motion(bool(snapshot.get("reduced_motion", false)))
