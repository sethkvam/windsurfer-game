class_name WindSurfer
extends CharacterBody3D

const BoardVFXScript := preload("res://player/board_vfx.gd")
const SailSurfaceMaterialScript := preload("res://player/sail_surface_material.gd")
const TrickControllerScript := preload("res://player/trick_controller.gd")
const SailingDynamicsScript := preload("res://physics/sailing_dynamics.gd")
const HERO_ASSET_PATH := "res://assets/models/windsurfer_hero.glb"

## Complete windsurfer controller: SI-unit force integration, authored hero
## with procedural fallback, water handling, VFX, camera, and telemetry.

enum Maneuver {
	NONE,
	TACK,
	GYBE,
}

enum RecoveryPhase {
	NONE,
	CATAPULT,
	TREADING,
	CLIMBING,
}

var wind_field: WindField
var simulation_time := 0.0
var sail_sheet_angle := 0.66
var sail_rotation_angle := 0.66
var boost_charge := 1.0
var heel_angle := 0.0
var is_airborne := false
var is_wiped_out := false
var maneuver: int = Maneuver.NONE
var maneuver_progress := 0.0
var recovery_phase: int = RecoveryPhase.NONE
var trick_controller: TrickController

var _spawn_transform := Transform3D.IDENTITY
var _visual_root: Node3D
var _sail_pivot: Node3D
var _rider_rig: Node3D
var _camera_rig: SpringFollowCamera
var _board_vfx: Node3D
var _sail_surface_material: ShaderMaterial
var _visual_wind_pressure := 0.0
var _visual_gust_strength := 0.0
var _last_gust_factor := 0.0
var _last_aero := {}
var _last_hydro := {}
var _last_dynamics := {}
var _roll_rate_rps := 0.0
var _yaw_rate_rps := 0.0
var _landing_air_time := 0.0
var _owns_wind_field := false
var _uses_authored_visuals := false
var _stable_wind_side := 1.0
var _maneuver_start_wind_side := 1.0
var _maneuver_elapsed := 0.0
var _maneuver_crossed := false
var _bad_turn_risk := 0.0
var _wipeout_elapsed := 0.0
var _wipeout_push_local := Vector3.RIGHT
var _wipeout_sail_force_n := 0.0
var _rider_base_position := Vector3.ZERO
var _rider_base_rotation := Vector3.ZERO
var _rider_pose_parts: Dictionary = {}
var _rider_part_base_transforms: Dictionary = {}
var _rider_part_base_rig_transforms: Dictionary = {}
var _rider_role_anchors: Dictionary = {}
var _visual_snap_offset := Vector3.ZERO
var _visual_snap_yaw_offset := 0.0
var _grind_reacquire_cooldown := 0.0

const WATER_RIDE_HEIGHT := 0.52
const MAX_HEEL_RAD := deg_to_rad(31.0)
const MAX_SHEET_RAD := deg_to_rad(76.0)
const MIN_SHEET_RAD := deg_to_rad(9.0)
const TACK_ENTRY_RAD := deg_to_rad(58.0)
const TACK_EXIT_RAD := deg_to_rad(44.0)
const GYBE_ENTRY_RAD := deg_to_rad(132.0)
const GYBE_EXIT_RAD := deg_to_rad(150.0)
const MIN_MANEUVER_SPEED_MPS := 1.4
const FAILED_TACK_MAX_SPEED_MPS := 3.4
const BAD_TURN_EASE_THRESHOLD := 0.52
const CATAPULT_DURATION_SECONDS := 1.15
const TREADING_DURATION_SECONDS := 1.65
const CLIMB_DURATION_SECONDS := 1.35

func configure(source_wind_field: WindField) -> void:
	wind_field = source_wind_field

func _ready() -> void:
	_spawn_transform = global_transform
	trick_controller = TrickControllerScript.new()
	trick_controller.state_updated.connect(_on_trick_state_updated)
	trick_controller.landed.connect(_on_trick_landed)
	trick_controller.bailed.connect(_on_trick_bailed)
	trick_controller.grind_started.connect(_on_grind_started)
	trick_controller.grind_ended.connect(_on_grind_ended)
	trick_controller.signature_started.connect(_on_signature_started)
	trick_controller.boost_reward_requested.connect(_on_trick_boost_reward)
	if wind_field == null:
		wind_field = WindField.new()
		wind_field.name = "FallbackWindField"
		add_child(wind_field)
		_owns_wind_field = true
	_build_collision()
	_build_visual_rig()
	if _rider_rig != null:
		_rider_base_position = _rider_rig.position
		_rider_base_rotation = _rider_rig.rotation
		_cache_rider_part_transforms()
	var settings := get_node_or_null("/root/GameSettings")
	if settings != null and not settings.settings_changed.is_connected(_on_visual_settings_changed):
		settings.settings_changed.connect(_on_visual_settings_changed)
	_board_vfx = BoardVFXScript.new()
	_board_vfx.name = "BoardVFX"
	add_child(_board_vfx)
	_board_vfx.configure(self)
	_camera_rig = SpringFollowCamera.new()
	_camera_rig.name = "SpringFollowCamera"
	_camera_rig.configure(self)
	add_child(_camera_rig)
	motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
	add_to_group("player")

func _physics_process(delta: float) -> void:
	simulation_time += delta
	_grind_reacquire_cooldown = maxf(0.0, _grind_reacquire_cooldown - maxf(delta, 0.0))
	if Input.is_action_just_pressed("reset_board"):
		reset_to_spawn()
		return

	var tuning: Dictionary = _get_sailing_tuning()
	var steering := Input.get_axis("steer_left", "steer_right")
	var sheet_input := Input.get_axis("sail_in", "sail_out")
	var on_water := global_position.y <= GameConfig.WATER_LEVEL + WATER_RIDE_HEIGHT + 0.18 and velocity.y <= 1.0
	var horizontal_speed := Vector2(velocity.x, velocity.z).length()
	var board_forward := -global_transform.basis.z.normalized()
	var board_right := global_transform.basis.x.normalized()
	var wind_sample := wind_field.sample_at(global_position, simulation_time)
	var gust_response: float = float(tuning.gust_response)
	var effective_wind := wind_sample.base_velocity + (wind_sample.gust_velocity + wind_sample.turbulence_velocity) * gust_response
	var apparent := effective_wind - velocity
	if is_wiped_out:
		_update_wipeout(delta, wind_sample, apparent)
		return
	if trick_controller != null and trick_controller.grinding:
		_update_grinding_state(delta, steering, Input.is_action_just_pressed("jump"), wind_sample, apparent)
		return
	# Air controls rotate the presentation rig for tricks. They never rotate the
	# CharacterBody basis or change sail trim while the board is off the water.
	var physical_steering := 0.0 if is_airborne else steering
	var physical_sheet_input := 0.0 if is_airborne else sheet_input
	_update_maneuver_state(physical_steering, effective_wind, board_forward, board_right, horizontal_speed, on_water, delta)
	_update_sail_trim(physical_sheet_input, apparent, board_forward, board_right, float(tuning.auto_trim), delta)
	_update_sail_rotation(apparent, board_right, delta)
	var sail_chord := board_forward.rotated(Vector3.UP, sail_rotation_angle)
	_last_dynamics = SailingDynamicsScript.evaluate(
		{
			"velocity": velocity,
			"board_forward": board_forward,
			"sail_chord": sail_chord,
			"heel_angle": heel_angle,
			"roll_rate_rps": _roll_rate_rps,
			"yaw_rate_rps": _yaw_rate_rps,
			"on_water": on_water,
		},
		{"steering": physical_steering},
		wind_sample,
		tuning
	)
	_last_aero = Dictionary(_last_dynamics.aerodynamic)
	_last_hydro = Dictionary(_last_dynamics.hydrodynamic)
	effective_wind = Vector3(_last_dynamics.effective_true_wind)
	apparent = Vector3(_last_dynamics.apparent_wind)
	_update_bad_turn_risk(
		physical_steering,
		effective_wind,
		apparent,
		board_forward,
		board_right,
		horizontal_speed,
		on_water,
		float(tuning.stability_assist),
		delta
	)

	var net_force := Vector3(_last_dynamics.net_force)
	# Boost remains an arcade affordance, but it cannot motor the board through
	# the no-go zone or replace the momentum needed to finish a tack.
	var boost_active := (
		Input.is_action_pressed("boost")
		and boost_charge > 0.0
		and on_water
		and not is_wiped_out
		and maneuver != Maneuver.TACK
		and float(_last_aero.get("no_go_efficiency", 0.0)) > 0.28
	)
	if boost_active:
		net_force += board_forward * GameConfig.BOOST_FORCE_NEWTONS
		boost_charge = maxf(0.0, boost_charge - delta * 0.24)
	else:
		boost_charge = minf(1.0, boost_charge + delta * 0.085)

	velocity.x += net_force.x / GameConfig.TOTAL_MASS_KG * delta
	velocity.z += net_force.z / GameConfig.TOTAL_MASS_KG * delta
	_limit_horizontal_speed()
	_integrate_vertical(delta, on_water)
	_integrate_attitude(delta, on_water)
	if is_airborne and trick_controller != null:
		trick_controller.update_airborne(
			delta,
			steering,
			sheet_input,
			Input.is_action_pressed("trick_grab_left"),
			Input.is_action_pressed("trick_grab_right"),
			Input.is_action_just_pressed("trick_signature")
		)
	move_and_slide()
	if is_airborne:
		_try_attach_to_grind_rail(Input.is_action_just_pressed("jump"))
	_update_presentation(delta, apparent, wind_sample.gust_factor)
	if _board_vfx != null:
		_board_vfx.update_from_state(
			Vector2(velocity.x, velocity.z).length(),
			float(_last_hydro.get("planing_factor", 0.0)),
			boost_active,
			is_airborne,
			delta
		)
	_emit_wind_events(wind_sample)
	_emit_telemetry(wind_sample, apparent)

func _update_sail_trim(input_axis: float, apparent: Vector3, forward: Vector3, right: Vector3, auto_trim: float, delta: float) -> void:
	sail_sheet_angle = clampf(sail_sheet_angle + input_axis * GameConfig.SAIL_TRIM_RATE * delta, MIN_SHEET_RAD, MAX_SHEET_RAD)
	if auto_trim <= 0.001 or apparent.length_squared() < 0.1:
		return
	var incoming := -Vector3(apparent.x, 0.0, apparent.z).normalized()
	var wind_angle := absf(forward.signed_angle_to(incoming, Vector3.UP))
	var target := clampf(wind_angle * 0.48, MIN_SHEET_RAD, MAX_SHEET_RAD)
	var assist_weight := 1.0 - exp(-auto_trim * 2.4 * delta)
	sail_sheet_angle = lerpf(sail_sheet_angle, target, assist_weight)

func _signed_sheet_angle(apparent: Vector3, board_right: Vector3) -> float:
	var incoming := -Vector3(apparent.x, 0.0, apparent.z)
	var tack_sign := -signf(incoming.dot(board_right))
	if is_zero_approx(tack_sign):
		tack_sign = 1.0
	return sail_sheet_angle * tack_sign

func _update_bad_turn_risk(
	steering: float,
	true_wind: Vector3,
	apparent: Vector3,
	forward: Vector3,
	right: Vector3,
	horizontal_speed: float,
	on_water: bool,
	stability_assist: float,
	delta: float
) -> void:
	if is_wiped_out:
		return
	var incoming := -Vector3(true_wind.x, 0.0, true_wind.z)
	if incoming.length_squared() < 0.1:
		_bad_turn_risk = maxf(0.0, _bad_turn_risk - delta * 2.0)
		return
	var flat_forward := Vector3(forward.x, 0.0, forward.z).normalized()
	var wind_angle := flat_forward.angle_to(incoming.normalized())
	var ease_ratio := inverse_lerp(MIN_SHEET_RAD, MAX_SHEET_RAD, sail_sheet_angle)
	var expected_rotation := _signed_sheet_angle(apparent, right)
	var sail_is_backwinded := (
		_maneuver_crossed
		and absf(sail_rotation_angle) > deg_to_rad(8.0)
		and signf(sail_rotation_angle) != signf(expected_rotation)
	)
	var stalled_in_irons := (
		wind_angle < SailingPhysics.NO_GO_ANGLE_RAD + deg_to_rad(5.0)
		and horizontal_speed < FAILED_TACK_MAX_SPEED_MPS
	)
	var sail_force_n := Vector3(_last_aero.get("force", Vector3.ZERO)).length()
	var loaded_backwind := sail_is_backwinded and sail_force_n > 260.0
	var overload_ratio := float(_last_dynamics.get("overload_ratio", 0.0))
	var sustained_overload := overload_ratio > 1.55 and sail_force_n > 620.0
	var dangerous := (
		on_water
		and apparent.length() > 5.0
		and ease_ratio < BAD_TURN_EASE_THRESHOLD
		and (
			(
				maneuver == Maneuver.TACK
				and absf(steering) > 0.35
				and (stalled_in_irons or loaded_backwind)
			)
			or sustained_overload
		)
	)
	if not dangerous:
		_bad_turn_risk = maxf(0.0, _bad_turn_risk - delta * 2.0)
		return
	var poor_ease := clampf((BAD_TURN_EASE_THRESHOLD - ease_ratio) / BAD_TURN_EASE_THRESHOLD, 0.2, 1.0)
	var wind_load := clampf(apparent.length() / 12.0, 0.55, 1.5)
	_bad_turn_risk += delta * poor_ease * wind_load
	var tolerance_seconds := lerpf(0.22, 0.58, clampf(stability_assist, 0.0, 1.0))
	if _bad_turn_risk >= tolerance_seconds:
		_begin_wipeout(apparent, sail_force_n)

func _begin_wipeout(apparent: Vector3, sail_force_n: float) -> void:
	if is_wiped_out:
		return
	if trick_controller != null:
		trick_controller.bail("Wipeout")
	_restore_trick_presentation()
	var push_world := Vector3(_last_aero.get("force", Vector3.ZERO))
	push_world.y = 0.0
	if push_world.length_squared() < 0.1:
		push_world = Vector3(apparent.x, 0.0, apparent.z)
	if push_world.length_squared() < 0.1:
		push_world = global_transform.basis.x
	push_world = push_world.normalized()
	_wipeout_push_local = global_transform.basis.inverse() * push_world
	_wipeout_push_local.y = 0.0
	_wipeout_push_local = _wipeout_push_local.normalized()
	_wipeout_sail_force_n = maxf(sail_force_n, 1.0)
	_wipeout_elapsed = 0.0
	_bad_turn_risk = 0.0
	is_wiped_out = true
	recovery_phase = RecoveryPhase.CATAPULT
	_announce_recovery_phase()
	maneuver = Maneuver.NONE
	maneuver_progress = 0.0
	_maneuver_crossed = false
	_restore_rider_part_transforms()
	var shove_mps := clampf(_wipeout_sail_force_n / GameConfig.RIDER_MASS_KG * 0.22, 1.2, 4.2)
	velocity += push_world * shove_mps
	heel_angle += clampf(_wipeout_push_local.x, -1.0, 1.0) * deg_to_rad(13.0)
	_emit_event("wipeout_started", ["Backwinded sail", _wipeout_sail_force_n])

func _update_wipeout(delta: float, wind_sample: WindSample, apparent: Vector3) -> void:
	_bad_turn_risk = 0.0
	_roll_rate_rps *= exp(-3.0 * delta)
	_yaw_rate_rps *= exp(-3.0 * delta)
	velocity.x *= exp(-1.25 * delta)
	velocity.z *= exp(-1.25 * delta)
	var height_error := GameConfig.WATER_LEVEL + WATER_RIDE_HEIGHT - global_position.y
	velocity.y += height_error * 22.0 * delta
	velocity.y *= exp(-8.5 * delta)
	heel_angle = lerpf(heel_angle, 0.0, 1.0 - exp(-2.3 * delta))
	move_and_slide()
	_advance_recovery_clock(delta)
	if is_wiped_out:
		_update_presentation(delta, apparent, wind_sample.gust_factor)
	if _board_vfx != null:
		_board_vfx.update_from_state(Vector2(velocity.x, velocity.z).length(), 0.0, false, false, delta)
	_emit_wind_events(wind_sample)
	_emit_telemetry(wind_sample, apparent)

func _advance_recovery_clock(delta: float) -> void:
	var remaining := maxf(delta, 0.0)
	var transitions := 0
	while is_wiped_out and transitions < 4:
		var duration := _recovery_phase_duration(recovery_phase)
		if duration <= 0.0:
			_finish_recovery()
			break
		var phase_remaining := maxf(0.0, duration - _wipeout_elapsed)
		if remaining < phase_remaining:
			_wipeout_elapsed += remaining
			break
		_wipeout_elapsed = duration
		remaining = maxf(0.0, remaining - phase_remaining)
		transitions += 1
		match recovery_phase:
			RecoveryPhase.CATAPULT:
				recovery_phase = RecoveryPhase.TREADING
				_wipeout_elapsed = 0.0
				_announce_recovery_phase()
			RecoveryPhase.TREADING:
				recovery_phase = RecoveryPhase.CLIMBING
				_wipeout_elapsed = 0.0
				_announce_recovery_phase()
			RecoveryPhase.CLIMBING:
				_finish_recovery()
			_:
				_finish_recovery()
		if remaining <= 0.0:
			break

func _recovery_phase_duration(phase: int) -> float:
	match phase:
		RecoveryPhase.CATAPULT:
			return CATAPULT_DURATION_SECONDS
		RecoveryPhase.TREADING:
			return TREADING_DURATION_SECONDS
		RecoveryPhase.CLIMBING:
			return CLIMB_DURATION_SECONDS
		_:
			return 0.0

func _finish_recovery() -> void:
	# Recovery happens wherever the drifting board came to rest. Only the
	# presentation and velocities are settled; global_transform is untouched.
	velocity = Vector3.ZERO
	heel_angle = 0.0
	_roll_rate_rps = 0.0
	_yaw_rate_rps = 0.0
	is_airborne = false
	maneuver = Maneuver.NONE
	maneuver_progress = 0.0
	_maneuver_elapsed = 0.0
	_maneuver_crossed = false
	_bad_turn_risk = 0.0
	_wipeout_elapsed = 0.0
	_wipeout_sail_force_n = 0.0
	if _rider_rig != null:
		_rider_rig.position = _rider_base_position
		_rider_rig.rotation = _rider_base_rotation
	_restore_rider_part_transforms()
	if trick_controller != null:
		trick_controller.clear_active_state()
	_restore_trick_presentation()
	if _sail_pivot != null:
		_sail_pivot.rotation.y = sail_rotation_angle
		_sail_pivot.rotation.z = 0.0
	if _visual_root != null:
		_visual_root.rotation.z = 0.0
	recovery_phase = RecoveryPhase.NONE
	is_wiped_out = false
	_announce_recovery_phase()

func _update_maneuver_state(
	steering: float,
	true_wind: Vector3,
	forward: Vector3,
	right: Vector3,
	horizontal_speed: float,
	on_water: bool,
	delta: float
) -> void:
	# Point-of-sail crossings are defined by true wind. Apparent wind continues
	# to drive the sail itself and can remain well forward on a fast board.
	var incoming := -Vector3(true_wind.x, 0.0, true_wind.z)
	if incoming.length_squared() < 0.1:
		return
	incoming = incoming.normalized()
	var flat_forward := Vector3(forward.x, 0.0, forward.z).normalized()
	var flat_right := Vector3(right.x, 0.0, right.z).normalized()
	var wind_angle := flat_forward.angle_to(incoming)
	var wind_side_component := incoming.dot(flat_right)
	var current_wind_side := signf(wind_side_component)

	if maneuver == Maneuver.NONE:
		maneuver_progress = 0.0
		if absf(wind_side_component) > 0.08:
			_stable_wind_side = current_wind_side
		if not on_water or horizontal_speed < MIN_MANEUVER_SPEED_MPS or absf(steering) < 0.35:
			return
		var trial_forward := flat_forward.rotated(Vector3.UP, -steering * 0.08)
		var trial_angle := trial_forward.angle_to(incoming)
		if wind_angle <= TACK_ENTRY_RAD and trial_angle < wind_angle:
			_begin_maneuver(Maneuver.TACK, current_wind_side)
		elif wind_angle >= GYBE_ENTRY_RAD and trial_angle > wind_angle:
			_begin_maneuver(Maneuver.GYBE, current_wind_side)
		return

	_maneuver_elapsed += delta
	var entry_angle := TACK_ENTRY_RAD if maneuver == Maneuver.TACK else PI - GYBE_ENTRY_RAD
	var span := maxf(sin(entry_angle), 0.1)
	var travel := clampf(wind_side_component * _maneuver_start_wind_side, -span, span)
	maneuver_progress = clampf(inverse_lerp(span, -span, travel), 0.0, 1.0)
	if (
		absf(wind_side_component) > 0.035
		and current_wind_side != _maneuver_start_wind_side
	):
		_maneuver_crossed = true
	if not _maneuver_crossed and _maneuver_elapsed > 3.5:
		_cancel_maneuver()
		return
	var exited := (
		wind_angle >= TACK_EXIT_RAD
		if maneuver == Maneuver.TACK
		else wind_angle <= GYBE_EXIT_RAD
	)
	if _maneuver_crossed and exited and _maneuver_elapsed >= 0.20:
		_complete_maneuver(current_wind_side)

func _begin_maneuver(kind: int, wind_side: float) -> void:
	if is_zero_approx(wind_side):
		wind_side = _stable_wind_side
	maneuver = kind
	maneuver_progress = 0.0
	_maneuver_elapsed = 0.0
	_maneuver_crossed = false
	_maneuver_start_wind_side = wind_side
	_emit_event("maneuver_started", [_maneuver_kind_name(kind), _tack_name(wind_side)])

func _complete_maneuver(wind_side: float) -> void:
	var completed_kind := maneuver
	_stable_wind_side = wind_side if not is_zero_approx(wind_side) else -_maneuver_start_wind_side
	maneuver = Maneuver.NONE
	maneuver_progress = 1.0
	_maneuver_elapsed = 0.0
	_maneuver_crossed = false
	_emit_event("maneuver_completed", [_maneuver_kind_name(completed_kind), _tack_name(_stable_wind_side)])

func _cancel_maneuver() -> void:
	maneuver = Maneuver.NONE
	maneuver_progress = 0.0
	_maneuver_elapsed = 0.0
	_maneuver_crossed = false

func _update_sail_rotation(apparent: Vector3, board_right: Vector3, delta: float) -> void:
	var desired := _signed_sheet_angle(apparent, board_right)
	var response := 8.0
	if maneuver != Maneuver.NONE:
		# The rig luffs through the bow during a tack and the boom crosses more
		# decisively through a gybe. This is also the chord used by the force model,
		# so the visible hand-over and the loss/recovery of drive stay synchronized.
		var sail_side := -_maneuver_start_wind_side
		var transfer := smoothstep(0.14, 0.86, maneuver_progress)
		desired = lerpf(sail_side * sail_sheet_angle, -sail_side * sail_sheet_angle, transfer)
		response = 5.4 if maneuver == Maneuver.TACK else 9.0
	sail_rotation_angle = lerp_angle(sail_rotation_angle, desired, 1.0 - exp(-response * delta))

func _maneuver_kind_name(kind: int) -> String:
	return "tack" if kind == Maneuver.TACK else "gybe"

func _tack_name(wind_side: float) -> String:
	return "starboard tack" if wind_side > 0.0 else "port tack"

func _recovery_phase_name() -> String:
	match recovery_phase:
		RecoveryPhase.CATAPULT:
			return "catapult"
		RecoveryPhase.TREADING:
			return "treading"
		RecoveryPhase.CLIMBING:
			return "climbing"
		_:
			return "riding"

func _announce_recovery_phase() -> void:
	_emit_event("recovery_phase_changed", [_recovery_phase_name()])

func _maneuver_status() -> String:
	if is_wiped_out:
		match recovery_phase:
			RecoveryPhase.CATAPULT:
				return "CATAPULT — RECOVERING (R TO RESET)"
			RecoveryPhase.TREADING:
				return "TREADING WATER — RECOVERING (R TO RESET)"
			RecoveryPhase.CLIMBING:
				return "CLIMBING ABOARD — RECOVERING (R TO RESET)"
			_:
				return "CATAPULT — RECOVERING (R TO RESET)"
	match maneuver:
		Maneuver.TACK:
			return "tacking"
		Maneuver.GYBE:
			return "gybing"
		_:
			return _tack_name(_stable_wind_side)

func _integrate_vertical(delta: float, on_water: bool) -> void:
	if Input.is_action_just_pressed("jump") and on_water:
		velocity.y = GameConfig.JUMP_IMPULSE_MPS * (0.82 + 0.18 * float(_last_hydro.get("planing_factor", 0.0)))
		is_airborne = true
		_landing_air_time = 0.0
		if trick_controller != null:
			trick_controller.begin_airborne()
		_emit_event("jump_started")
	elif on_water and velocity.y <= 0.2:
		if is_airborne and _landing_air_time > 0.16:
			var score := int(round(_landing_air_time * 180.0 + velocity.length() * 7.0))
			var trick_bailed := false
			if trick_controller != null:
				var trick_result := trick_controller.resolve_landing()
				if bool(trick_result.get("bailed", false)):
					trick_bailed = true
					_begin_wipeout(Vector3(velocity.x, 0.0, velocity.z), 320.0)
			if not trick_bailed:
				_emit_event("landing_scored", ["Clean landing", score])
			_restore_trick_presentation()
		is_airborne = false
		var height_error := GameConfig.WATER_LEVEL + WATER_RIDE_HEIGHT - global_position.y
		velocity.y += height_error * 22.0 * delta
		velocity.y *= exp(-8.5 * delta)
	else:
		if not is_airborne and trick_controller != null:
			trick_controller.begin_airborne()
		is_airborne = true
		_landing_air_time += delta
		velocity.y -= GameConfig.GRAVITY * delta

func _try_attach_to_grind_rail(jump_pressed: bool) -> bool:
	if trick_controller == null or is_wiped_out or trick_controller.grinding or _grind_reacquire_cooldown > 0.0:
		return false
	var eligible := is_airborne and (velocity.y <= 1.0 or jump_pressed)
	if not eligible:
		return false
	var rails := get_tree().get_nodes_in_group("grind_rail")
	if rails.is_empty():
		return false
	var previous_position := global_position
	var previous_yaw := rotation.y
	var result := trick_controller.try_begin_grind(global_position, velocity, rails, true)
	if not bool(result.get("acquired", false)):
		return false
	global_position = Vector3(result.position)
	velocity = Vector3(result.velocity)
	_align_body_to_grind(Vector3(result.direction))
	if _visual_root != null:
		_visual_snap_offset = global_transform.basis.inverse() * (previous_position - global_position)
		_visual_root.position = _visual_snap_offset
		_visual_snap_yaw_offset = angle_difference(rotation.y, previous_yaw)
	is_airborne = false
	_landing_air_time = 0.0
	_restore_rider_part_transforms()
	return true

func _update_grinding_state(
	delta: float,
	steering: float,
	pop_pressed: bool,
	wind_sample: WindSample,
	apparent: Vector3
) -> void:
	var result := trick_controller.update_grind(delta, steering, pop_pressed)
	if bool(result.get("active", false)):
		global_position = Vector3(result.position)
		velocity = Vector3(result.velocity)
		_align_body_to_grind(Vector3(result.direction))
		is_airborne = false
	elif bool(result.get("ended", false)):
		global_position = Vector3(result.position)
		velocity = Vector3(result.velocity)
		_align_body_to_grind(Vector3(result.direction))
		is_airborne = true
		_grind_reacquire_cooldown = 0.18
		_landing_air_time = 0.0
		_restore_trick_presentation()
		if bool(result.get("clean", false)):
			trick_controller.begin_airborne(true)
		move_and_slide()
	_update_presentation(delta, apparent, wind_sample.gust_factor)
	if _board_vfx != null:
		_board_vfx.update_from_state(
			Vector2(velocity.x, velocity.z).length(),
			0.0,
			false,
			is_airborne,
			delta
		)
	_emit_wind_events(wind_sample)
	_emit_telemetry(wind_sample, apparent)

func _align_body_to_grind(direction: Vector3) -> void:
	var flat := Vector3(direction.x, 0.0, direction.z)
	if flat.length_squared() < 0.001:
		return
	flat = flat.normalized()
	rotation.y = atan2(-flat.x, -flat.z)

func _integrate_attitude(delta: float, on_water: bool) -> void:
	if on_water:
		_roll_rate_rps += float(_last_dynamics.get("roll_acceleration_rps2", 0.0)) * delta
		_roll_rate_rps = clampf(_roll_rate_rps, -1.45, 1.45)
		heel_angle = clampf(heel_angle + _roll_rate_rps * delta, -MAX_HEEL_RAD, MAX_HEEL_RAD)
		_yaw_rate_rps += float(_last_dynamics.get("yaw_acceleration_rps2", 0.0)) * delta
		_yaw_rate_rps = clampf(_yaw_rate_rps, -GameConfig.BOARD_TURN_RATE * 1.35, GameConfig.BOARD_TURN_RATE * 1.35)
		rotate_y(_yaw_rate_rps * delta)
		return
	# Air tricks own the presentation rotation; gently settle the physical board
	# attitude until the fin is back in the water.
	_roll_rate_rps *= exp(-2.2 * delta)
	_yaw_rate_rps *= exp(-1.4 * delta)
	var air_target := Input.get_axis("steer_left", "steer_right") * deg_to_rad(9.0)
	heel_angle = lerpf(heel_angle, air_target, 1.0 - exp(-3.0 * delta))

func _limit_horizontal_speed() -> void:
	var horizontal := Vector2(velocity.x, velocity.z)
	if horizontal.length() > GameConfig.MAX_SAFE_SPEED_MPS:
		horizontal = horizontal.normalized() * GameConfig.MAX_SAFE_SPEED_MPS
		velocity.x = horizontal.x
		velocity.z = horizontal.y

func _update_presentation(delta: float, apparent: Vector3, gust_factor: float) -> void:
	if _visual_root == null:
		return
	_apply_trick_visual_pose(delta)
	if _sail_pivot != null:
		if is_wiped_out:
			var slam_side := signf(_wipeout_push_local.x)
			if is_zero_approx(slam_side):
				slam_side = 1.0
			var knocked_down_weight := 1.0
			var water_roll := -slam_side * deg_to_rad(62.0)
			if recovery_phase == RecoveryPhase.TREADING:
				water_roll += sin(_wipeout_elapsed * TAU * 0.72) * deg_to_rad(3.5)
			elif recovery_phase == RecoveryPhase.CLIMBING:
				var climb_progress := clampf(_wipeout_elapsed / CLIMB_DURATION_SECONDS, 0.0, 1.0)
				knocked_down_weight = 1.0 - smoothstep(0.08, 0.90, climb_progress)
			_sail_pivot.rotation.y = lerp_angle(
				_sail_pivot.rotation.y,
				sail_rotation_angle + slam_side * deg_to_rad(24.0) * knocked_down_weight,
				1.0 - exp(-5.0 * delta)
			)
			_sail_pivot.rotation.z = lerp_angle(
				_sail_pivot.rotation.z,
				water_roll * knocked_down_weight,
				1.0 - exp(-4.8 * delta)
			)
		else:
			_sail_pivot.rotation.y = lerp_angle(_sail_pivot.rotation.y, sail_rotation_angle, 1.0 - exp(-10.0 * delta))
			_sail_pivot.rotation.z = -heel_angle * 0.22
	_update_rider_pose(delta, apparent)
	if _sail_surface_material != null:
		var force_pressure := Vector3(_last_aero.get("force", Vector3.ZERO)).length() / 1150.0
		var target_pressure := clampf(maxf(apparent.length() / 18.0, force_pressure), 0.0, 1.0)
		_visual_wind_pressure = lerpf(_visual_wind_pressure, target_pressure, 1.0 - exp(-4.8 * delta))
		_visual_gust_strength = lerpf(_visual_gust_strength, gust_factor, 1.0 - exp(-7.2 * delta))
		var sheet_tension := 1.0 - inverse_lerp(MIN_SHEET_RAD, MAX_SHEET_RAD, sail_sheet_angle)
		SailSurfaceMaterialScript.update_state(
			_sail_surface_material,
			_visual_wind_pressure,
			_visual_gust_strength,
			sheet_tension
		)

func _update_rider_pose(delta: float, apparent: Vector3) -> void:
	if _rider_rig == null:
		return
	if is_wiped_out:
		_update_wipeout_rider_pose(delta)
		return
	if trick_controller != null and (trick_controller.opportunity_active or trick_controller.grinding):
		_update_trick_rider_pose(delta)
		return
	_restore_rider_part_transforms()
	var wind_load := clampf(Vector2(apparent.x, apparent.z).length() / 16.0, 0.25, 1.0)
	var physical_lean := float(_last_dynamics.get("rider_lean_ratio", -_stable_wind_side * 0.35))
	var transfer_pose := 0.0
	if maneuver != Maneuver.NONE:
		transfer_pose = sin(maneuver_progress * PI)
	var target_position := _rider_base_position
	target_position.x += physical_lean * 0.18 * wind_load
	target_position.y -= transfer_pose * (0.06 if maneuver == Maneuver.GYBE else 0.02)
	target_position.z -= transfer_pose * (0.10 if maneuver == Maneuver.TACK else 0.04)
	_rider_rig.position = _rider_rig.position.lerp(target_position, 1.0 - exp(-7.0 * delta))
	var target_rotation := _rider_base_rotation
	target_rotation.z += physical_lean * deg_to_rad(7.0) * wind_load
	target_rotation.y += transfer_pose * deg_to_rad(10.0) * _maneuver_start_wind_side
	_rider_rig.rotation.x = lerp_angle(_rider_rig.rotation.x, target_rotation.x, 1.0 - exp(-7.0 * delta))
	_rider_rig.rotation.y = lerp_angle(_rider_rig.rotation.y, target_rotation.y, 1.0 - exp(-7.0 * delta))
	_rider_rig.rotation.z = lerp_angle(_rider_rig.rotation.z, target_rotation.z, 1.0 - exp(-7.0 * delta))

func _apply_trick_visual_pose(delta: float) -> void:
	if _visual_root == null:
		return
	var active := trick_controller != null and (trick_controller.opportunity_active or trick_controller.grinding)
	var trick_rotation := trick_controller.get_presentation_rotation() if active else Vector3.ZERO
	var target_x := trick_rotation.x
	var target_y := trick_rotation.y + _visual_snap_yaw_offset
	var target_z := heel_angle + trick_rotation.z
	if trick_controller != null and trick_controller.grinding:
		target_z += trick_controller.grind_balance * deg_to_rad(12.0)
	var response := 15.0 if active else 10.0
	var weight := 1.0 - exp(-response * maxf(delta, 0.0))
	if active:
		# Assign unwrapped accumulated angles so a 360/720 continues through the
		# whole revolution instead of lerp_angle choosing the zero-angle shortcut.
		_visual_root.rotation.x = target_x
		_visual_root.rotation.y = target_y
	else:
		_visual_root.rotation.x = lerp_angle(_visual_root.rotation.x, target_x, weight)
		_visual_root.rotation.y = lerp_angle(_visual_root.rotation.y, target_y, weight)
	_visual_root.rotation.z = lerp_angle(_visual_root.rotation.z, target_z, weight)
	_visual_root.position = _visual_root.position.lerp(Vector3.ZERO, 1.0 - exp(-18.0 * maxf(delta, 0.0)))
	_visual_snap_yaw_offset = lerp_angle(_visual_snap_yaw_offset, 0.0, 1.0 - exp(-18.0 * maxf(delta, 0.0)))

func _update_trick_rider_pose(delta: float) -> void:
	var target_position := _rider_base_position
	var target_rotation := _rider_base_rotation
	var left_arm := Vector3.ZERO
	var right_arm := Vector3.ZERO
	var left_leg := Vector3.ZERO
	var right_leg := Vector3.ZERO
	if trick_controller.grinding:
		var balance := trick_controller.grind_balance
		target_position.y -= 0.10
		target_position.x += balance * 0.10
		target_rotation.x += deg_to_rad(10.0)
		target_rotation.z -= balance * deg_to_rad(11.0)
		left_arm = Vector3(deg_to_rad(-22.0), 0.0, deg_to_rad(-34.0 - balance * 18.0))
		right_arm = Vector3(deg_to_rad(-22.0), 0.0, deg_to_rad(34.0 - balance * 18.0))
		left_leg = Vector3(deg_to_rad(18.0), 0.0, deg_to_rad(-8.0))
		right_leg = Vector3(deg_to_rad(18.0), 0.0, deg_to_rad(8.0))
	elif trick_controller.signature_active:
		target_position.y += 0.10
		target_rotation.x -= deg_to_rad(8.0)
		left_arm = Vector3(deg_to_rad(-68.0), 0.0, deg_to_rad(-38.0))
		right_arm = Vector3(deg_to_rad(-68.0), 0.0, deg_to_rad(38.0))
		left_leg = Vector3(deg_to_rad(28.0), 0.0, deg_to_rad(-15.0))
		right_leg = Vector3(deg_to_rad(-18.0), 0.0, deg_to_rad(15.0))
	else:
		var grab := trick_controller.current_grab
		if grab.is_empty():
			if "Rig Transfer" in trick_controller.current_label:
				grab = "Rig Transfer"
			elif "Fin Reach" in trick_controller.current_label:
				grab = "Fin Reach"
			elif "Sail Grab" in trick_controller.current_label:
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

func _restore_trick_presentation() -> void:
	_visual_snap_offset = Vector3.ZERO
	_visual_snap_yaw_offset = 0.0
	if _visual_root != null:
		_visual_root.position = Vector3.ZERO
		_visual_root.rotation.x = 0.0
		_visual_root.rotation.y = 0.0
		_visual_root.rotation.z = heel_angle
	if _rider_rig != null:
		_rider_rig.position = _rider_base_position
		_rider_rig.rotation = _rider_base_rotation
	_restore_rider_part_transforms()

func _update_wipeout_rider_pose(delta: float) -> void:
	match recovery_phase:
		RecoveryPhase.TREADING:
			_update_treading_rider_pose(delta)
			return
		RecoveryPhase.CLIMBING:
			_update_climbing_rider_pose(delta)
			return
	var progress := clampf(_wipeout_elapsed / CATAPULT_DURATION_SECONDS, 0.0, 1.0)
	var eased := smoothstep(0.0, 1.0, progress)
	var flight_height := sin(progress * PI) * 1.15 - eased * 0.34
	var target_position := _rider_base_position + _wipeout_push_local * (2.25 * eased)
	target_position.y += flight_height
	_rider_rig.position = _rider_rig.position.lerp(target_position, 1.0 - exp(-10.0 * delta))
	var tumble_side := signf(_wipeout_push_local.x)
	if is_zero_approx(tumble_side):
		tumble_side = 1.0
	var target_rotation := _rider_base_rotation
	target_rotation.x += eased * PI * 1.15
	target_rotation.y += eased * tumble_side * PI * 0.55
	target_rotation.z += eased * tumble_side * PI * 0.9
	_rider_rig.rotation.x = lerp_angle(_rider_rig.rotation.x, target_rotation.x, 1.0 - exp(-10.0 * delta))
	_rider_rig.rotation.y = lerp_angle(_rider_rig.rotation.y, target_rotation.y, 1.0 - exp(-10.0 * delta))
	_rider_rig.rotation.z = lerp_angle(_rider_rig.rotation.z, target_rotation.z, 1.0 - exp(-10.0 * delta))

func _update_treading_rider_pose(delta: float) -> void:
	var cycle := _wipeout_elapsed * TAU * 0.82
	var stroke := sin(cycle)
	var target_position := _recovery_water_position()
	target_position += _wipeout_push_local * (sin(cycle * 0.5) * 0.06)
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

func _update_climbing_rider_pose(delta: float) -> void:
	var progress := clampf(_wipeout_elapsed / CLIMB_DURATION_SECONDS, 0.0, 1.0)
	var push_direction := Vector3(_wipeout_push_local.x, 0.0, _wipeout_push_local.z).normalized()
	var water_position := _recovery_water_position()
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

func _recovery_water_position() -> Vector3:
	var result := _rider_base_position + _wipeout_push_local * 2.25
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

func _emit_wind_events(sample: WindSample) -> void:
	if sample.gust_factor > 0.72 and _last_gust_factor <= 0.72:
		_emit_event("gust_arrived", [sample.gust_factor, sample.direction()])
	_last_gust_factor = sample.gust_factor

func _emit_telemetry(sample: WindSample, apparent: Vector3) -> void:
	var speed_mps := Vector2(velocity.x, velocity.z).length()
	var trick_state := trick_controller.get_state() if trick_controller != null else {}
	var data := sample.as_telemetry()
	data.merge({
		"speed_mps": speed_mps,
		"speed_knots": speed_mps * 1.943844,
		"apparent_wind_mps": apparent.length(),
		"apparent_wind_vector": apparent,
		"heading_degrees": wrapf(rad_to_deg(rotation.y), 0.0, 360.0),
		"heading_radians": rotation.y,
		"sail_trim": inverse_lerp(MIN_SHEET_RAD, MAX_SHEET_RAD, sail_sheet_angle),
		"sail_trim_degrees": rad_to_deg(sail_sheet_angle),
		"sail_rotation_degrees": rad_to_deg(sail_rotation_angle),
		"drive_force_n": maxf(0.0, Vector3(_last_aero.get("force", Vector3.ZERO)).dot(-global_transform.basis.z)),
		"sail_force_n": float(_last_dynamics.get("sail_force_n", Vector3(_last_aero.get("force", Vector3.ZERO)).length())),
		"lateral_sail_force_n": float(_last_dynamics.get("lateral_sail_force_n", 0.0)),
		"sail_heel_moment_nm": float(_last_dynamics.get("sail_heel_moment_nm", 0.0)),
		"rider_righting_moment_nm": float(_last_dynamics.get("rider_righting_moment_nm", 0.0)),
		"board_restoring_moment_nm": float(_last_dynamics.get("board_restoring_moment_nm", 0.0)),
		"yaw_moment_nm": float(_last_dynamics.get("yaw_moment_nm", 0.0)),
		"fin_load_n": float(_last_dynamics.get("fin_load_n", 0.0)),
		"rider_lean_ratio": float(_last_dynamics.get("rider_lean_ratio", 0.0)),
		"rig_overload_ratio": float(_last_dynamics.get("overload_ratio", 0.0)),
		"roll_rate_rps": _roll_rate_rps,
		"yaw_rate_rps": _yaw_rate_rps,
		"angle_of_attack_degrees": rad_to_deg(float(_last_aero.get("angle_of_attack_rad", 0.0))),
		"lift_coefficient": float(_last_aero.get("lift_coefficient", 0.0)),
		"drag_coefficient": float(_last_aero.get("drag_coefficient", 0.0)),
		"no_go_efficiency": float(_last_aero.get("no_go_efficiency", 0.0)),
		"stalled": bool(_last_aero.get("stalled", false)),
		"planing_factor": float(_last_hydro.get("planing_factor", 0.0)),
		"leeway_degrees": rad_to_deg(float(_last_hydro.get("leeway_angle_rad", 0.0))),
		"heel_degrees": rad_to_deg(heel_angle),
		"airborne": is_airborne,
		"boost_charge": boost_charge,
		"tack": _tack_name(_stable_wind_side),
		"maneuver": _maneuver_status(),
		"maneuver_progress": maneuver_progress,
		"wiped_out": is_wiped_out,
		"recovery_phase": _recovery_phase_name(),
		"wipeout_sail_force_n": _wipeout_sail_force_n,
		"trick_score": int(trick_state.get("total_score", 0)),
		"trick_pending": int(trick_state.get("pending_score", 0)),
		"trick_combo": int(trick_state.get("combo_count", 0)),
		"trick_flow": float(trick_state.get("flow", 0.0)),
		"trick_label": String(trick_state.get("current_label", "")),
		"grinding": bool(trick_state.get("grinding", false)),
		"grind_balance": float(trick_state.get("grind_balance", 0.0)),
	})
	_emit_event("telemetry_updated", [data])

func _on_trick_state_updated(data: Dictionary) -> void:
	_emit_event("trick_state_updated", [data])

func _on_trick_landed(label: String, score: int, active_combo_count: int, active_total_score: int) -> void:
	_emit_event("trick_landed", [label, score, active_combo_count, active_total_score])

func _on_trick_bailed(reason: String, lost_score: int) -> void:
	_emit_event("trick_bailed", [reason, lost_score])

func _on_grind_started(label: String) -> void:
	_emit_event("grind_started", [label])

func _on_grind_ended(label: String, score: int) -> void:
	_emit_event("grind_ended", [label, score])

func _on_signature_started(label: String) -> void:
	_emit_event("signature_trick_started", [label])

func _on_trick_boost_reward(amount: float) -> void:
	boost_charge = clampf(boost_charge + clampf(amount, 0.0, 0.32), 0.0, 1.0)

func reset_to_spawn() -> void:
	global_transform = _spawn_transform
	velocity = Vector3.ZERO
	sail_sheet_angle = 0.66
	sail_rotation_angle = 0.66
	boost_charge = 1.0
	heel_angle = 0.0
	_roll_rate_rps = 0.0
	_yaw_rate_rps = 0.0
	_last_dynamics.clear()
	is_airborne = false
	is_wiped_out = false
	recovery_phase = RecoveryPhase.NONE
	_landing_air_time = 0.0
	maneuver = Maneuver.NONE
	maneuver_progress = 0.0
	_maneuver_elapsed = 0.0
	_maneuver_crossed = false
	_bad_turn_risk = 0.0
	_wipeout_elapsed = 0.0
	_wipeout_sail_force_n = 0.0
	_grind_reacquire_cooldown = 0.0
	if trick_controller != null:
		trick_controller.reset()
	_restore_trick_presentation()
	if _rider_rig != null:
		_rider_rig.position = _rider_base_position
		_rider_rig.rotation = _rider_base_rotation
	_restore_rider_part_transforms()
	if _sail_pivot != null:
		_sail_pivot.rotation.y = sail_rotation_angle
		_sail_pivot.rotation.z = 0.0
	if _visual_root != null:
		_visual_root.rotation.z = 0.0
	_announce_recovery_phase()
	_emit_event("run_reset")

func set_spawn_transform(value: Transform3D) -> void:
	_spawn_transform = value

func uses_authored_visuals() -> bool:
	return _uses_authored_visuals

func get_sail_surface_material() -> ShaderMaterial:
	return _sail_surface_material

func _get_sailing_tuning() -> Dictionary:
	var settings := get_node_or_null("/root/GameSettings")
	if settings != null and settings.has_method("get_sailing_tuning"):
		return settings.call("get_sailing_tuning")
	return {
		"auto_trim": 0.32,
		"stability_assist": 0.32,
		"no_go_softening": 0.12,
		"gust_response": 0.92,
		"drag_scale": 1.0,
	}

func _emit_event(signal_name: StringName, arguments: Array = []) -> void:
	var events := get_node_or_null("/root/GameEvents")
	if events != null and events.has_signal(signal_name):
		var runtime_signal: Signal = events.get(signal_name)
		runtime_signal.emit.callv(arguments)

func _build_collision() -> void:
	var collision := CollisionShape3D.new()
	collision.name = "BoardCollision"
	var shape := BoxShape3D.new()
	shape.size = Vector3(1.05, 0.30, 3.55)
	collision.shape = shape
	collision.position.y = -0.08
	add_child(collision)

func _build_visual_rig() -> void:
	_visual_root = Node3D.new()
	_visual_root.name = "VisualRig"
	add_child(_visual_root)
	if _try_build_authored_rig():
		return
	_build_procedural_rig()

func _try_build_authored_rig() -> bool:
	if not ResourceLoader.exists(HERO_ASSET_PATH):
		return false
	var packed := load(HERO_ASSET_PATH) as PackedScene
	if packed == null:
		return false
	var hero := packed.instantiate()
	hero.name = "AuthoredWindsurferHero"
	_visual_root.add_child(hero)
	_sail_pivot = hero.find_child("SailRig", true, false) as Node3D
	_rider_rig = hero.find_child("RiderRig", true, false) as Node3D
	if _sail_pivot == null:
		_visual_root.remove_child(hero)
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
	_visual_root.add_child(board)

	_sail_pivot = Node3D.new()
	_sail_pivot.name = "SailPivot"
	_sail_pivot.position = Vector3(0.0, 0.04, -0.28)
	_visual_root.add_child(_sail_pivot)
	_add_cylinder(_sail_pivot, "Mast", Vector3(0.0, 0.0, 0.0), Vector3(0.0, 4.25, 0.0), 0.045, Color("313944"), "sail")
	_add_cylinder(_sail_pivot, "Boom", Vector3(0.0, 2.15, 0.02), Vector3(0.0, 2.3, -1.32), 0.035, Color("343b42"), "sail")
	var sail := _mesh_instance("SailCanopy", _make_sail_mesh(), Color("ed6849"), "sail")
	_sail_pivot.add_child(sail)
	_attach_sail_surface(sail)

	var rider := Node3D.new()
	rider.name = "Rider"
	rider.position = Vector3(0.0, 0.24, 0.50)
	_visual_root.add_child(rider)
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
		Vector3(0.02, 0.18, -0.02),
		Vector3(0.02, 4.05, -0.02),
		Vector3(0.02, 0.72, -2.18),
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
