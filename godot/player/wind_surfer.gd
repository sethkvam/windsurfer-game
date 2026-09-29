class_name WindSurfer
extends CharacterBody3D

const RiderPresentationScript := preload("res://player/rider_presentation.gd")
const BoardVFXScript := preload("res://player/board_vfx.gd")
const TrickControllerScript := preload("res://player/trick_controller.gd")
const SailingDynamicsScript := preload("res://physics/sailing_dynamics.gd")
const RiderIntentScript := preload("res://player/rider_intent.gd")

## Physical windsurfer controller: SI-unit force integration, water handling,
## presentation coordination, VFX, camera, and telemetry. All control arrives
## through one `RiderIntent` per physics tick.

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

var rig_contact := preload("res://physics/rig_body_contact.gd").new()
var presentation: RiderPresentationScript
var _presentation_frame := RiderPresentationScript.Frame.new()

var wind_field: WindField
var contact := preload("res://physics/board_contact.gd").new()
var _intentional_air := false
var _dry_time := 0.0
var _water_impact_load := 0.0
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
var freestyle_enabled := true
## Control for the next physics tick. When `reads_local_input` is false the
## owner (bot, replay, network authority) fills it before each tick; one-shot
## presses are cleared once the tick consumes them.
var intent: RiderIntentScript = RiderIntentScript.new()
var reads_local_input := true

var _spawn_transform := Transform3D.IDENTITY
var _camera_rig: SpringFollowCamera
var _board_vfx: Node3D
var _last_gust_factor := 0.0
var _sailing_input := SailingDynamicsScript.StepInput.new()
var _sailing_output := SailingDynamicsScript.StepOutput.new()
var _roll_rate_rps := 0.0
var _yaw_rate_rps := 0.0
var _landing_air_time := 0.0
var _owns_wind_field := false
var _stable_wind_side := 1.0
var _maneuver_start_wind_side := 1.0
var _maneuver_elapsed := 0.0
var _maneuver_crossed := false
var _bad_turn_risk := 0.0
var _wipeout_elapsed := 0.0
var _wipeout_push_local := Vector3.RIGHT
var _wipeout_sail_force_n := 0.0
var _grind_reacquire_cooldown := 0.0

const WATER_RIDE_HEIGHT := 0.045
const MAX_SHEET_RAD := deg_to_rad(76.0)
const MIN_SHEET_RAD := deg_to_rad(9.0)
const TACK_ENTRY_RAD := deg_to_rad(58.0)
const TACK_EXIT_RAD := deg_to_rad(44.0)
const GYBE_ENTRY_RAD := deg_to_rad(132.0)
const GYBE_EXIT_RAD := deg_to_rad(150.0)
const MIN_MANEUVER_SPEED_MPS := 1.4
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
	presentation = RiderPresentationScript.new()
	presentation.rig_contact = rig_contact
	presentation.name = "VisualRig"
	add_child(presentation)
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
	if reads_local_input:
		intent.sample_local_input()
	_advance(delta, intent)
	intent.clear_edges()

func _advance(delta: float, tick_intent: RiderIntentScript) -> void:
	simulation_time = wind_field.simulation_time_seconds
	_water_impact_load *= exp(-6.0 * delta)
	_grind_reacquire_cooldown = maxf(0.0, _grind_reacquire_cooldown - maxf(delta, 0.0))
	if tick_intent.reset:
		reset_to_spawn()
		return

	var tuning: Dictionary = _get_sailing_tuning()
	# These axes describe the rider's physical choices, not a requested velocity:
	# A/D pivot the board underfoot; W/S move the sail away/toward the rider.
	# SailingDynamics combines those choices with the live wind and water forces.
	var board_pivot_input := tick_intent.steer
	var sail_distance_input := tick_intent.sail
	contact.sample(wind_field.waves, simulation_time, global_transform, velocity, heel_angle, _roll_rate_rps, WATER_RIDE_HEIGHT + 0.055 * _sailing_output.planing_factor, _yaw_rate_rps)
	var on_water := contact.touching and not (is_airborne and velocity.y > 1.0)
	var horizontal_speed := Vector2(velocity.x, velocity.z).length()
	var board_forward := -global_transform.basis.z.normalized()
	var board_right := global_transform.basis.x.normalized()
	var wind_sample := wind_field.sample_at(global_position, simulation_time)
	var effective_wind := SailingDynamicsScript.resolve_true_wind(wind_sample)
	var apparent := effective_wind - velocity
	if is_wiped_out:
		_update_wipeout(delta, wind_sample, apparent)
		return
	if trick_controller != null and trick_controller.grinding:
		_update_grinding_state(delta, board_pivot_input, tick_intent.jump, wind_sample, apparent)
		return
	# Air controls rotate the presentation rig for tricks. They never rotate the
	# CharacterBody basis or change sail trim while the board is off the water.
	var physical_steering := 0.0 if is_airborne else board_pivot_input
	var physical_sheet_input := 0.0 if is_airborne else sail_distance_input
	_update_maneuver_state(physical_steering, effective_wind, board_forward, board_right, horizontal_speed, on_water, delta)
	_update_sail_trim(physical_sheet_input, apparent, board_forward, board_right, float(tuning.auto_trim), delta)
	_update_sail_rotation(apparent, board_right, delta)
	# Resolve the supported rig before evaluating sail force. Rendering consumes
	# the same accepted angle; a blocked swing cannot pass through the body.
	_update_presentation(delta, apparent, wind_sample.velocity, wind_sample.gust_factor)
	sail_rotation_angle = rig_contact.rig.basis.get_euler().y
	rig_contact.load_support(delta, _sailing_output.sail_force_n, presentation.supported_feet())
	_sailing_input.rig_contact_moment_nm = rig_contact.roll_moment_nm
	_sailing_input.delta_seconds = delta
	_sailing_input.horizontal_velocity = Vector3(velocity.x, 0.0, velocity.z)
	_sailing_input.water_velocity = contact.water_velocity
	_sailing_input.surface_acceleration = contact.slope_acceleration
	_sailing_input.board_forward = board_forward
	_sailing_input.sail_chord = board_forward.rotated(Vector3.UP, sail_rotation_angle)
	_sailing_input.sail_sheet_angle_rad = sail_sheet_angle
	_sailing_input.sail_rotation_angle_rad = sail_rotation_angle
	_sailing_input.heel_angle_rad = heel_angle
	_sailing_input.roll_rate_rps = _roll_rate_rps
	_sailing_input.yaw_rate_rps = _yaw_rate_rps
	_sailing_input.on_water = on_water
	_sailing_input.surface_roll = contact.surface_roll
	_sailing_input.surface_roll_rate = contact.surface_roll_rate
	_sailing_input.steering = physical_steering
	_sailing_input.air_balance = board_pivot_input
	_sailing_input.tack_in_progress = maneuver == Maneuver.TACK
	_sailing_input.maneuver_crossed = _maneuver_crossed
	_sailing_input.bad_turn_risk = _bad_turn_risk
	_sailing_input.boost_requested = tick_intent.boost
	_sailing_input.boost_charge = boost_charge
	_sailing_input.effective_true_wind = effective_wind
	_sailing_input.stability_assist = float(tuning.stability_assist)
	_sailing_input.no_go_softening = float(tuning.no_go_softening)
	_sailing_input.drag_scale = float(tuning.drag_scale)
	SailingDynamicsScript.step(_sailing_input, _sailing_output)

	velocity.x = _sailing_output.horizontal_velocity.x
	velocity.z = _sailing_output.horizontal_velocity.z
	boost_charge = _sailing_output.boost_charge
	heel_angle = _sailing_output.heel_angle_rad
	_roll_rate_rps = _sailing_output.roll_rate_rps
	_yaw_rate_rps = _sailing_output.yaw_rate_rps
	_bad_turn_risk = _sailing_output.bad_turn_risk
	effective_wind = _sailing_output.effective_true_wind
	apparent = _sailing_output.apparent_wind
	if _sailing_output.wipeout_requested:
		_begin_wipeout(
			apparent,
			_sailing_output.wipeout_sail_force_n,
			true,
			_sailing_output.wipeout_push_world
		)
	_apply_rig_contact(apparent, board_right)
	_integrate_vertical(delta, on_water, tick_intent.jump)
	rotate_y(_sailing_output.yaw_delta_rad)
	if freestyle_enabled and is_airborne and trick_controller != null:
		trick_controller.update_airborne(
			delta,
			board_pivot_input,
			sail_distance_input,
			tick_intent.grab_left,
			tick_intent.grab_right,
			tick_intent.signature
		)
	move_and_slide()
	if freestyle_enabled and is_airborne:
		_try_attach_to_grind_rail(tick_intent.jump)
	if _board_vfx != null:
		_board_vfx.update_from_state(
			Vector2(velocity.x, velocity.z).length(),
			_sailing_output.planing_factor,
			_sailing_output.boost_active,
			is_airborne,
			delta
		)
	_emit_wind_events(wind_sample)
	_emit_telemetry(wind_sample, apparent)

func _apply_rig_contact(apparent: Vector3, board_right: Vector3) -> void:
	if rig_contact.fall_requested and not is_wiped_out:
		_begin_wipeout(apparent, rig_contact.force_n, false, board_right * signf(rig_contact.blocked_angle), "Rig contact")

func _update_sail_trim(input_axis: float, apparent: Vector3, forward: Vector3, right: Vector3, auto_trim: float, delta: float) -> void:
	sail_sheet_angle = clampf(sail_sheet_angle + input_axis * GameConfig.SAIL_TRIM_RATE * delta, MIN_SHEET_RAD, MAX_SHEET_RAD)
	if absf(input_axis) > 0.05 or auto_trim <= 0.001 or apparent.length_squared() < 0.1:
		return
	var incoming := -Vector3(apparent.x, 0.0, apparent.z).normalized()
	var wind_angle := absf(forward.signed_angle_to(incoming, Vector3.UP))
	# Trim to attached flow relative to apparent wind. Scaling the wind angle
	# leaves the sail deeply stalled on reaches, loading the rider with drag.
	var target := clampf(wind_angle - deg_to_rad(15.0), MIN_SHEET_RAD, MAX_SHEET_RAD)
	var assist_weight := 1.0 - exp(-auto_trim * 2.4 * delta)
	sail_sheet_angle = lerpf(sail_sheet_angle, target, assist_weight)

func _signed_sheet_angle(apparent: Vector3, board_right: Vector3) -> float:
	var incoming := -Vector3(apparent.x, 0.0, apparent.z)
	var tack_sign := -signf(incoming.dot(board_right))
	if is_zero_approx(tack_sign):
		tack_sign = 1.0
	return sail_sheet_angle * tack_sign

func _begin_wipeout(
	apparent: Vector3,
	sail_force_n: float,
	physics_preapplied := false,
	resolved_push_world := Vector3.ZERO,
	reason := "Backwinded sail"
) -> void:
	if is_wiped_out:
		return
	if trick_controller != null:
		trick_controller.bail("Wipeout")
	presentation.clear_trick_pose(heel_angle, true)
	var push_world := resolved_push_world if resolved_push_world.length_squared() >= 0.1 else _sailing_output.sail_force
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
	if not physics_preapplied:
		var shove_mps := clampf(_wipeout_sail_force_n / GameConfig.RIDER_MASS_KG * 0.22, 1.2, 4.2)
		velocity += push_world * shove_mps
		heel_angle -= clampf(_wipeout_push_local.x, -1.0, 1.0) * deg_to_rad(13.0)
	_emit_event("wipeout_started", [reason, _wipeout_sail_force_n])

func _update_wipeout(delta: float, wind_sample: WindSample, apparent: Vector3) -> void:
	_bad_turn_risk = 0.0
	_roll_rate_rps *= exp(-3.0 * delta)
	_yaw_rate_rps *= exp(-3.0 * delta)
	contact.sample(wind_field.waves, simulation_time, global_transform, velocity, heel_angle, _roll_rate_rps, WATER_RIDE_HEIGHT)
	var drift_blend := 1.0 - exp(-1.25 * delta)
	velocity.x = lerpf(velocity.x, contact.water_velocity.x, drift_blend)
	velocity.z = lerpf(velocity.z, contact.water_velocity.z, drift_blend)
	velocity.y += contact.acceleration * delta
	contact.advance(delta)
	heel_angle = lerpf(heel_angle, 0.0, 1.0 - exp(-2.3 * delta))
	move_and_slide()
	_advance_recovery_clock(delta)
	if is_wiped_out:
		_update_presentation(delta, apparent, wind_sample.velocity, wind_sample.gust_factor)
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
	_intentional_air = false
	_dry_time = 0.0
	_landing_air_time = 0.0
	maneuver = Maneuver.NONE
	maneuver_progress = 0.0
	_maneuver_elapsed = 0.0
	_maneuver_crossed = false
	_bad_turn_risk = 0.0
	_wipeout_elapsed = 0.0
	_wipeout_sail_force_n = 0.0
	if trick_controller != null:
		trick_controller.clear_active_state()
	# Keep the final climb pose. The next authoritative riding frame blends
	# contacts toward the current rig without a visible rest-pose teleport.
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

func _integrate_vertical(delta: float, on_water: bool, jump_pressed: bool) -> void:
	if jump_pressed and on_water:
		_intentional_air = true
		velocity.y = GameConfig.JUMP_IMPULSE_MPS * (0.82 + 0.18 * _sailing_output.planing_factor)
		is_airborne = true
		_landing_air_time = 0.0
		if freestyle_enabled and trick_controller != null:
			trick_controller.begin_airborne()
		_emit_event("jump_started")
	elif on_water:
		if is_airborne and _landing_air_time > 0.16:
			_water_impact_load = clampf(contact.closing_speed / 7.0, 0.0, 1.0)
			_emit_event("water_impact", [contact.closing_speed])
		if is_airborne and _intentional_air and _landing_air_time > 0.16:
			var score := int(round(_landing_air_time * 180.0 + velocity.length() * 7.0))
			var trick_bailed := false
			if freestyle_enabled and trick_controller != null:
				var trick_result := trick_controller.resolve_landing()
				if bool(trick_result.get("bailed", false)):
					trick_bailed = true
					SailingDynamicsScript.apply_external_wipeout(
						_sailing_input,
						_sailing_output,
						Vector3(velocity.x, 0.0, velocity.z),
						320.0
					)
					velocity.x = _sailing_output.horizontal_velocity.x
					velocity.z = _sailing_output.horizontal_velocity.z
					heel_angle = _sailing_output.heel_angle_rad
					_begin_wipeout(
						_sailing_output.apparent_wind,
						_sailing_output.wipeout_sail_force_n,
						true,
						_sailing_output.wipeout_push_world
					)
			if not trick_bailed:
				_emit_event("landing_scored", ["Clean landing", score])
			presentation.clear_trick_pose(heel_angle)
		is_airborne = false
		_intentional_air = false
		_dry_time = 0.0
		_landing_air_time = 0.0
		velocity.y += contact.acceleration * delta
	else:
		_dry_time += delta
		_landing_air_time += delta
		# Brief crest separation is chop, not a trick opportunity.
		if _dry_time > 0.12:
			is_airborne = true
		if not _intentional_air and _dry_time > 0.22 and global_position.y > contact.mean_height + 0.5:
			_intentional_air = true
			if freestyle_enabled and trick_controller != null:
				trick_controller.begin_airborne()
		velocity.y -= GameConfig.GRAVITY * delta
	contact.advance(delta)

func _try_attach_to_grind_rail(jump_pressed: bool) -> bool:
	if not freestyle_enabled or trick_controller == null or is_wiped_out or trick_controller.grinding or _grind_reacquire_cooldown > 0.0:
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
	presentation.smooth_snap(
		global_transform.basis.inverse() * (previous_position - global_position),
		angle_difference(rotation.y, previous_yaw)
	)
	is_airborne = false
	_landing_air_time = 0.0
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
		_intentional_air = true
		_grind_reacquire_cooldown = 0.18
		_landing_air_time = 0.0
		presentation.clear_trick_pose(heel_angle)
		if bool(result.get("clean", false)):
			trick_controller.begin_airborne(true)
		move_and_slide()
	_update_presentation(delta, apparent, wind_sample.velocity, wind_sample.gust_factor)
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

func _update_presentation(delta: float, apparent: Vector3, true_wind: Vector3, gust_factor: float) -> void:
	var frame := _presentation_frame
	frame.apparent_wind = apparent
	frame.true_wind = true_wind
	frame.gust_factor = gust_factor
	frame.sail_force_n = _sailing_output.sail_force_n
	frame.sheet_tension = 1.0 - inverse_lerp(MIN_SHEET_RAD, MAX_SHEET_RAD, sail_sheet_angle)
	frame.sail_rotation_angle = sail_rotation_angle
	frame.heel_angle = heel_angle
	frame.water_pitch = contact.pitch
	frame.water_pitch_rate = contact.pitch_rate
	frame.water_acceleration = contact.acceleration if contact.touching and not is_airborne else 0.0
	frame.landing_compression = _water_impact_load
	frame.rider_lean_ratio = _sailing_output.rider_lean_ratio
	frame.steering = _sailing_input.steering
	frame.planing_factor = _sailing_output.planing_factor
	frame.forward_acceleration = (_sailing_output.horizontal_velocity - _sailing_input.horizontal_velocity).dot(_sailing_input.board_forward) / maxf(delta, 0.001)
	frame.sail_force_world = _sailing_output.sail_force
	frame.maneuver = &"none" if maneuver == Maneuver.NONE else (&"tack" if maneuver == Maneuver.TACK else &"gybe")
	frame.maneuver_progress = maneuver_progress
	frame.maneuver_start_wind_side = _maneuver_start_wind_side
	frame.recovery_phase = StringName(_recovery_phase_name())
	frame.recovery_elapsed_seconds = _wipeout_elapsed
	var duration := _recovery_phase_duration(recovery_phase)
	frame.recovery_progress = clampf(_wipeout_elapsed / duration, 0.0, 1.0) if duration > 0.0 else 0.0
	frame.wipeout_push_local = _wipeout_push_local
	frame.trick_active = trick_controller != null and (trick_controller.opportunity_active or trick_controller.grinding)
	frame.trick_rotation = trick_controller.get_presentation_rotation() if frame.trick_active else Vector3.ZERO
	frame.grinding = trick_controller != null and trick_controller.grinding
	frame.grind_balance = trick_controller.grind_balance if trick_controller != null else 0.0
	frame.signature_active = trick_controller != null and trick_controller.signature_active
	frame.current_grab = trick_controller.current_grab if trick_controller != null else ""
	frame.current_label = trick_controller.current_label if trick_controller != null else ""
	presentation.advance(frame, delta)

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
		"apparent_wind_mps": apparent.length(),
		"apparent_wind_vector": apparent,
		"heading_degrees": wrapf(rad_to_deg(rotation.y), 0.0, 360.0),
		"heading_radians": rotation.y,
		"sail_trim": inverse_lerp(MIN_SHEET_RAD, MAX_SHEET_RAD, sail_sheet_angle),
		"sail_trim_degrees": rad_to_deg(sail_sheet_angle),
		"sail_rotation_degrees": rad_to_deg(sail_rotation_angle),
		"drive_force_n": maxf(0.0, _sailing_output.sail_force.dot(-global_transform.basis.z)),
		"sail_force_n": _sailing_output.sail_force_n,
		"lateral_sail_force_n": _sailing_output.lateral_sail_force_n,
		"sail_heel_moment_nm": _sailing_output.sail_heel_moment_nm,
		"rider_righting_moment_nm": _sailing_output.rider_righting_moment_nm,
		"board_restoring_moment_nm": _sailing_output.board_restoring_moment_nm,
		"yaw_moment_nm": _sailing_output.yaw_moment_nm,
		"fin_load_n": _sailing_output.fin_load_n,
		"rider_lean_ratio": _sailing_output.rider_lean_ratio,
		"rig_overload_ratio": _sailing_output.overload_ratio,
		"roll_rate_rps": _roll_rate_rps,
		"yaw_rate_rps": _yaw_rate_rps,
		"angle_of_attack_degrees": rad_to_deg(_sailing_output.angle_of_attack_rad),
		"lift_coefficient": _sailing_output.lift_coefficient,
		"drag_coefficient": _sailing_output.drag_coefficient,
		"no_go_efficiency": _sailing_output.no_go_efficiency,
		"stalled": _sailing_output.stalled,
		"planing_factor": _sailing_output.planing_factor,
		"leeway_degrees": rad_to_deg(_sailing_output.leeway_angle_rad),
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
	var events := get_node_or_null("/root/GameEvents")
	if events != null:
		events.publish_telemetry(data)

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
	global_position.y = wind_field.waves.sample_at(global_position, wind_field.simulation_time_seconds).height + WATER_RIDE_HEIGHT
	contact.reset()
	_water_impact_load = 0.0
	_intentional_air = false
	_dry_time = 0.0
	velocity = Vector3.ZERO
	sail_sheet_angle = 0.66
	sail_rotation_angle = 0.66
	boost_charge = 1.0
	heel_angle = 0.0
	_roll_rate_rps = 0.0
	_yaw_rate_rps = 0.0
	_sailing_output = SailingDynamicsScript.StepOutput.new()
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
	presentation.reset_pose(heel_angle, sail_rotation_angle)
	presentation.rotation.x = contact.pitch
	_announce_recovery_phase()
	_emit_event("run_reset")

func set_spawn_transform(value: Transform3D) -> void:
	_spawn_transform = value

func set_freestyle_enabled(enabled: bool) -> void:
	if freestyle_enabled == enabled:
		return
	freestyle_enabled = enabled
	if not enabled and trick_controller != null:
		trick_controller.reset()
		presentation.clear_trick_pose(heel_angle)

func uses_authored_visuals() -> bool:
	return presentation.uses_authored_visuals()

func get_sail_surface_material() -> ShaderMaterial:
	return presentation.get_sail_surface_material()

func _get_sailing_tuning() -> Dictionary:
	var settings := get_node_or_null("/root/GameSettings")
	if settings != null and settings.has_method("get_sailing_tuning"):
		return settings.call("get_sailing_tuning")
	return {
		"auto_trim": 0.32,
		"stability_assist": 0.32,
		"no_go_softening": 0.12,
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
