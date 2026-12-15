class_name RiderSim
extends RefCounted

## Headless rider state machine: sail trim, maneuvers, sailing forces, vertical
## motion, jumps and landing scores, grinding, wipeout, and recovery. It advances
## from one `RiderIntent` per tick and never reads `Input`, the scene tree, or
## autoloads, so the local player, bots, replays, and network authority all run
## the same simulation.
##
## `body` is any object with `global_transform: Transform3D`,
## `velocity: Vector3`, and `move_and_slide()`. `WindSurfer` passes itself so
## world collisions apply, while headless owners use `FreeBody`.
##
## `stance` (a `RiderStance`) is the rider's body on the board: torso, feet,
## grips, and the swept body/rig contact that decides where the sail may swing.
## It runs every tick with or without a presenter, so every rider shares it.
##
## `presenter` is optional and display-only. When set it must implement:
## - `present_rider(frame, delta)` to show this tick's stance frame
## - `clear_trick_pose(heel_angle, preserve_rider_pose)`
## - `smooth_snap(local_offset, yaw_offset)`
## - `reset_presentation()`
## - `publish_rider_step(delta, wind_sample, apparent_wind, planing_factor,
##   boost_active, off_water)` for VFX, wind cues, and telemetry (`off_water`
##   is true in the air and on a rail when `contact_phase` is not `Contact.WATER`)
##
## `rail_source` optionally returns the grind rails eligible this tick.
## Gameplay events are emitted through `event_emitted`.

const TrickControllerScript := preload("res://player/trick_controller.gd")
const SailingDynamicsScript := preload("res://physics/sailing_dynamics.gd")
const RiderIntentScript := preload("res://player/rider_intent.gd")
const BoardContactScript := preload("res://physics/board_contact.gd")
const RigBodyContactScript := preload("res://physics/rig_body_contact.gd")
const RiderStanceScript := preload("res://physics/rider_stance.gd")
const ManeuverSequenceScript := preload("res://physics/maneuver_sequence.gd")
const SailTrimScript := preload("res://physics/sail_trim.gd")

## Emitted for every gameplay event produced by the simulation (such as maneuvers,
## jumps, landings, wipeouts, recovery phases, tricks, harness, and foil cues).
signal event_emitted(event_name: StringName, arguments: Array)

## Active turning maneuver through the wind.
enum Maneuver {
	NONE,
	TACK,
	GYBE,
}

## Current stage of the automatic water recovery sequence.
enum RecoveryPhase {
	NONE,
	CATAPULT,
	TREADING,
	CLIMBING,
}

## Where the board is. A rail is part of the air for tricks (TrickController
## carries the air's score through it), but it is not water: no planing, no
## spray or wake, and no water landing.
enum Contact {
	WATER,
	AIR,
	RAIL,
}

const WATER_RIDE_HEIGHT := 0.045
const MAX_SHEET_RAD := deg_to_rad(76.0)
const MIN_SHEET_RAD := deg_to_rad(9.0)
const TACK_ENTRY_RAD := deg_to_rad(58.0)
const TACK_EXIT_RAD := deg_to_rad(44.0)
const GYBE_ENTRY_RAD := deg_to_rad(132.0)
const GYBE_EXIT_RAD := deg_to_rad(150.0)
const MIN_MANEUVER_SPEED_MPS := 1.4
## A turn that has not crossed the wind within this many seconds is cancelled.
const APPROACH_TURN_SECONDS := 3.5
## A crossed turn completes after this many seconds on the new side, even if
## the board is still short of the exit angle, provided it is making headway.
## Stuck in irons, it is cancelled.
const CROSSED_TURN_SECONDS := 4.0
const CATAPULT_DURATION_SECONDS := 1.15
const TREADING_DURATION_SECONDS := 1.65
const CLIMB_DURATION_SECONDS := 1.35
# A respawn is shown through a paused countdown, so the stance settles off the
# centreline (where the rider-eye view sits inside the sail) before it is seen.
const SPAWN_SETTLE_SECONDS := 1.0
## Pumping is held. Holding the button reaches the rig out (pump position
## toward -1: tilted away from the rider and eased), and releasing it pulls the
## rig back in through trim to the same depth on the rider's side before
## settling back to trim. Each unit of position tilts the rig PUMP_TILT_RAD and
## sheets it PUMP_SWING_RAD. That motion through the air is what drives the
## board (see SailingDynamics), so the wind decides what a stroke does. The
## arms pull against the boom load: the more the sail pulls, the slower the
## pull, down to PUMP_MIN_PULL_SPEED of its light-air speed. A pull that loads
## the boom past PUMP_ARM_FORCE_N catapults the rider.
const PUMP_TILT_RAD := deg_to_rad(18.0)
const PUMP_SWING_RAD := deg_to_rad(10.0)
const PUMP_REACH_SECONDS := 0.45
const PUMP_PULL_SECONDS := 0.18
const PUMP_SETTLE_SECONDS := 0.4
const PUMP_ARM_FORCE_N := 650.0
## Pumping a sail too big for the wind throws the rider past this share of what
## they can hold hooked in, judged from the sail's power over the last
## POWER_AVERAGE_SECONDS of sailing rather than the stroke's own spike.
const PUMP_OVERPOWER_CATAPULT := 1.15
const POWER_AVERAGE_SECONDS := 1.5
const PUMP_MIN_PULL_SPEED := 0.2
## How quickly the rider's arms move the rig while pumping. Trim alone eases
## the sail more gently.
const PUMP_ARM_RESPONSE := 30.0
const SPAWN_SETTLE_STEP_SECONDS := 1.0 / 60.0
## An overpowered rider eases the sail to spill what they cannot hold: out over
## about SPILL_EASE_SECONDS and back in over SPILL_RECOVER_SECONDS. The lag is
## why a sudden gust can still catapult them. They spill at most MAX_SPILL and
## hang against the rest.
const SPILL_EASE_SECONDS := 0.35
const SPILL_RECOVER_SECONDS := 0.8
const MAX_SPILL := 0.85
## Harness lines: settled on the plane with both hands on a drawing sail for
## HOOK_IN_SECONDS, the rider hooks in and the load moves from their arms onto
## the lines over HARNESS_LOAD_SECONDS. Hooked in they hold the sail's full
## power (see SailingDynamics), but easing it takes HOOKED_SPILL_EASE_SECONDS
## and a gust that tips them forward carries them over the boom sooner. They
## unhook to tack, gybe, pump, or jump, when they drop off the plane, and after
## UNHOOK_LULL_SECONDS of a lull.
const HOOK_IN_SECONDS := 0.6
const HARNESS_LOAD_SECONDS := 0.35
const HOOK_MIN_PULL_N := 80.0
## A rider whose sail would still overpower them hooked in, so that they would
## have to ease more than HOOK_MAX_SPILL of it, stays unhooked: it is no sail
## to hang their weight on.
const HOOK_MAX_SPILL := 0.25
const UNHOOK_LULL_PULL_N := 30.0
const UNHOOK_LULL_SECONDS := 0.5
const HOOKED_SPILL_EASE_SECONDS := 0.75
## When a gust loads the sail faster than the rider can ease it, the moment
## still on them climbs past what they can hold. Unhooked, they let go with the
## back hand and spill it at once. Hooked in they cannot: held more than
## HOOKED_CATAPULT_RATIO over for HOOKED_CATAPULT_SECONDS, the lines carry them
## over the boom.
const HOOKED_CATAPULT_RATIO := 1.12
const HOOKED_CATAPULT_SECONDS := 0.15

## Kinematic stand-in for a CharacterBody3D when no collision world exists.
class FreeBody:
	extends RefCounted
	## World transform of the simulated board body.
	var global_transform := Transform3D.IDENTITY
	## Linear velocity of the simulated board body in m/s.
	var velocity := Vector3.ZERO
	## Step duration in seconds used by `move_and_slide()`.
	var step_seconds := 1.0 / 60.0

	## Advances `global_transform.origin` by `velocity * step_seconds`.
	func move_and_slide() -> bool:
		global_transform.origin += velocity * step_seconds
		return false

## Physical body moved each tick (a `WindSurfer` in the scene tree or a `FreeBody`).
var body: Object = FreeBody.new()
## Optional display-only presenter notified after each stance and physics step.
var presenter: Object = null
## Optional callable returning candidate grind rail nodes for the current tick.
var rail_source := Callable()
## Authoritative spatial wind and wave field sampled by the simulation.
var wind_field: WindField
## The rider's kit (see `Kit`). Assigning a new kit updates handling assists,
## sail area, board specs, and trick rotation speed.
var kit := Kit.new():
	set(value):
		kit = value.copy()
		tuning = kit.tuning()
		sail_area_m2 = kit.sail_area_m2()
		board = kit.board()
		if trick_controller != null:
			trick_controller.rotation_scale = float(board.spin)
## The kit's handling assists (see `Kit.REALISM_TUNING`).
var tuning: Dictionary = Kit.REALISM_TUNING[Kit.DEFAULT_REALISM]
## The kit's rigged sail area in square metres.
var sail_area_m2: float = Kit.SAIL_SIZES_M2[Kit.DEFAULT_SAIL_SIZE]
## The kit's board parameters (see `BoardTypes`).
var board: Dictionary = BoardTypes.spec(BoardTypes.DEFAULT_BOARD)
## The hydrofoil under a foil board. It stays down on every other board.
var foil := Hydrofoil.new()

## Water surface contact solver tracking wave height, pitch, and buoyancy.
var contact: BoardContactScript = BoardContactScript.new()
## Body stance solver tracking torso pose, foot support, and hand grips.
var stance: RiderStanceScript = RiderStanceScript.new()
## Swept rig/body contact state forwarded from `stance`.
var rig_contact: RigBodyContactScript:
	get: return stance.rig_contact
	set(value): stance.rig_contact = value
## Freestyle trick, Flow, and rail grind controller.
var trick_controller: TrickController
## Reusable input record populated each tick for `SailingDynamics.step()`.
var sailing_input := SailingDynamicsScript.StepInput.new()
## Reusable output record populated each tick by `SailingDynamics.step()`.
var sailing_output := SailingDynamicsScript.StepOutput.new()

## Spawn transform restored by `reset_to_spawn()`.
var spawn_transform := Transform3D.IDENTITY
## Current simulation clock in seconds copied from `wind_field`.
var simulation_time := 0.0
## Whether airborne tricks and grind rail attachments are active.
var freestyle_enabled := true
## Unsigned sail sheet angle in radians between MIN_SHEET_RAD and MAX_SHEET_RAD.
var sail_sheet_angle := 0.66
## Signed sail rig rotation angle in radians after easing and rig contact.
var sail_rotation_angle := 0.66
## Where the wind and sheet put the sail this tick, before the swing is eased
## and before rig contact stops it.
var sail_target_angle := 0.66
## The rider's change of sides round the mast: when they walk, and what the
## sail and their hands carry in each phase (depower, carry, and sheet in).
var sequence: ManeuverSequenceScript = ManeuverSequenceScript.new()
## Normalized sheeting fraction in 0..1 from the active change-of-sides phase.
var sail_sheeting: float:
	get: return sequence.sheeting
	set(value): sequence.sheeting = value
## Normalized boom-hold fraction in 0..1 carried by the rider's hands.
var boom_hold: float:
	get: return sequence.boom_hold
	set(value): sequence.boom_hold = value
## Normalized lift fraction in 0..1 spilled when the sail overpowers the rider.
var sail_spill := 0.0
## Whether the rider is currently hooked into the harness lines.
var hooked_in := false
## Normalized fraction in 0..1 of the rider's hang carried by the harness lines.
var harness_load := 0.0
## Whether automatic harness hooking is enabled (tests may disable it for comparison).
var harness_enabled := true
var _hook_ready_seconds := 0.0
var _lull_seconds := 0.0
var _overload_seconds := 0.0
# The sail's power ratio (SailingDynamics) averaged over recent sailing.
var _steady_power_ratio := 0.0
## Remaining boost energy in the 0 to 1 range.
var boost_charge := 1.0
## Boost emptied the charge and waits to refill (SailingDynamics.BOOST_RESTART_CHARGE).
var boost_exhausted := false
## Current board roll heel angle in radians.
var heel_angle := 0.0
## Current board roll angular velocity in rad/s.
var roll_rate_rps := 0.0
## Current board yaw angular velocity in rad/s.
var yaw_rate_rps := 0.0
## Whether the board is currently clear of the water surface.
var is_airborne := false
## The board's current `Contact` phase: RAIL while grinding, AIR while airborne,
## otherwise WATER.
var contact_phase: int:
	get:
		if trick_controller != null and trick_controller.grinding:
			return Contact.RAIL
		return Contact.AIR if is_airborne else Contact.WATER
## Whether the rider is currently in the automatic recovery sequence.
var is_wiped_out := false
## Whether the current airborne phase was triggered by a jump, ramp, or clean rail exit.
var intentional_air := false
## Elapsed airborne duration in seconds used to score landings and splashes.
var landing_air_time := 0.0
## Decaying 0..1 impact compression triggered on water touchdown.
var water_impact_load := 0.0
## Where the rider has the rig in a pump: -1 reached fully out, 0 at trim,
## and +1 pulled fully in.
var pump_position := 0.0
## Whether the rider is actively pulling the rig inward during a pump stroke.
var pump_pulling := false
var _pump_pull_target := 0.0
var _pump_held := false
# Accepted rig angle on the last sailing tick to measure sail swing speed, or
# NAN after a reset or any non-sailing tick.
var _last_rig_angle := NAN
## Current turn `Maneuver` state (NONE, TACK, or GYBE).
var maneuver: int = Maneuver.NONE
## Normalized 0..1 progress through the active tack or gybe.
var maneuver_progress := 0.0
## Whether the board's turn currently has the wind on its new side. A tack that
## crosses and falls back is no longer crossed.
var maneuver_crossed := false
# This turn has crossed the wind at least once, so falling back onto the
# starting side and bearing away again cancels it rather than starting over.
var _turn_crossed := false
# Seconds the turn has stayed on its new side without reaching the exit angle.
var _crossed_seconds := 0.0
## Signed wind side (+1 starboard, -1 port) when the active maneuver began.
var maneuver_start_wind_side := 1.0
## Most recent settled wind side (+1 starboard tack, -1 port tack).
var stable_wind_side := 1.0
## Current `RecoveryPhase` during a wipeout (NONE while sailing).
var recovery_phase: int = RecoveryPhase.NONE
## Seconds elapsed inside the current recovery phase.
var wipeout_elapsed := 0.0
## Board-local horizontal direction in which the rider was thrown at wipeout.
var wipeout_push_local := Vector3.RIGHT
## Recorded sail force in newtons that accompanied the current wipeout.
var wipeout_sail_force_n := 0.0

var _dry_time := 0.0
# The board is dropping from a rail it lost its balance on. Until it touches
# the water this is a fall: it opens no trick, takes no rail and scores no
# landing.
var _falling_from_rail := false
var _maneuver_elapsed := 0.0
## Rider balance lean angle in radians carried between sailing steps.
var rider_lean_rad := 0.0
## Rider balance lean angular velocity in rad/s carried between sailing steps.
var rider_lean_rate_rps := 0.0
## Signed side of the board on which the rider currently hangs (+1 or -1).
var rider_side := 0.0
var _grind_reacquire_cooldown := 0.0
var _frame := RiderStanceScript.Frame.new()

func _init() -> void:
	stance.sequence = sequence
	trick_controller = TrickControllerScript.new()
	trick_controller.state_updated.connect(func(data: Dictionary) -> void: _emit_event("trick_state_updated", [data]))
	trick_controller.landed.connect(func(label: String, score: int, active_combo_count: int, active_total_score: int) -> void: _emit_event("trick_landed", [label, score, active_combo_count, active_total_score]))
	trick_controller.bailed.connect(func(reason: String, lost_score: int) -> void: _emit_event("trick_bailed", [reason, lost_score]))
	trick_controller.grind_started.connect(func(label: String) -> void: _emit_event("grind_started", [label]))
	trick_controller.grind_ended.connect(func(label: String, score: int) -> void: _emit_event("grind_ended", [label, score]))
	trick_controller.signature_started.connect(func(label: String) -> void: _emit_event("signature_trick_started", [label]))
	trick_controller.boost_reward_requested.connect(_on_trick_boost_reward)

## Advances the rider simulation by `delta` seconds using `intent`.
func step(delta: float, intent: RiderIntentScript) -> void:
	simulation_time = wind_field.simulation_time_seconds
	water_impact_load *= exp(-6.0 * delta)
	_grind_reacquire_cooldown = maxf(0.0, _grind_reacquire_cooldown - maxf(delta, 0.0))
	if intent.reset:
		reset_to_spawn()
		return

	# These axes describe the rider's physical choices, not a requested velocity:
	# A/D pivot the board underfoot, and W/S move the sail away/toward the rider.
	# SailingDynamics combines those choices with the live wind and water forces.
	var board_pivot_input := intent.steer
	var sail_distance_input := intent.sail
	var transform: Transform3D = body.global_transform
	var velocity: Vector3 = body.velocity
	var horizontal_speed := Vector2(velocity.x, velocity.z).length()
	var board_forward := -transform.basis.z.normalized()
	var board_right := transform.basis.x.normalized()
	# Other riders' sails shade this one's wind, and its own wake trails behind it.
	var wind_sample := wind_field.sample_at(transform.origin, simulation_time, get_instance_id())
	var effective_wind := SailingDynamicsScript.resolve_true_wind(wind_sample)
	var apparent := effective_wind - velocity
	if is_wiped_out:
		_last_rig_angle = NAN
		# A sail lying in the water casts no wind shadow.
		wind_field.clear_shadow(get_instance_id())
		_update_wipeout(delta, wind_sample, apparent)
		return
	# A flying foil holds the board its ride height above the surface.
	contact.sample(wind_field.waves, simulation_time, transform, velocity, heel_angle, roll_rate_rps, WATER_RIDE_HEIGHT + 0.055 * sailing_output.planing_factor + foil.height, yaw_rate_rps, 0.18 + foil.height)
	var on_water := contact.touching and not (is_airborne and velocity.y > 1.0)
	if trick_controller != null and trick_controller.grinding:
		_last_rig_angle = NAN
		wind_field.cast_shadow(get_instance_id(), transform.origin, apparent, sail_area_m2)
		_update_grinding_state(delta, board_pivot_input, intent.jump, wind_sample, apparent)
		return
	# Air controls rotate the presentation rig for tricks. They never rotate the
	# body basis or change sail trim while the board is off the water.
	var physical_steering := 0.0 if is_airborne else board_pivot_input
	var physical_sheet_input := 0.0 if is_airborne else sail_distance_input
	_update_pump(delta, intent.pump, on_water and not is_airborne and maneuver == Maneuver.NONE and rig_contact.stage == 0)
	_update_maneuver_state(physical_steering, effective_wind, board_forward, board_right, horizontal_speed, on_water, delta)
	_update_sail_trim(physical_sheet_input, apparent, board_forward, float(tuning.auto_trim), delta)
	_update_sail_rotation(apparent, board_right, delta)
	# Resolve the supported rig before evaluating sail force. Rendering
	# consumes the same accepted angle, and a blocked swing cannot pass through
	# the body.
	_advance_stance(delta, apparent, wind_sample.velocity, wind_sample.gust_factor)
	sail_rotation_angle = rig_contact.rig.basis.get_euler().y
	# The rig's own motion (a pumping stroke, or sheeting in or out) moves the
	# sail through the air. The tack and gybe hand-overs, where the force model
	# already follows the luffing rig, leave it out.
	var swing_rate := 0.0
	var pump_rate := 0.0
	if maneuver == Maneuver.NONE and rig_contact.stage == 0 and delta > 0.0:
		if not is_nan(_last_rig_angle):
			swing_rate = wrapf(sail_rotation_angle - _last_rig_angle, -PI, PI) / delta
		pump_rate = stance.pump_tilt_rate_rps
	_last_rig_angle = sail_rotation_angle
	rig_contact.load_support(delta, sailing_output.sail_force_n, stance.supported_feet())
	sailing_input.rig_contact_moment_nm = rig_contact.roll_moment_nm
	sailing_input.delta_seconds = delta
	sailing_input.horizontal_velocity = Vector3(velocity.x, 0.0, velocity.z)
	sailing_input.water_velocity = contact.water_velocity
	sailing_input.surface_acceleration = contact.slope_acceleration
	sailing_input.board_forward = board_forward
	sailing_input.sail_chord = board_forward.rotated(Vector3.UP, sail_rotation_angle)
	sailing_input.sail_rotation_angle_rad = sail_rotation_angle
	sailing_input.heel_angle_rad = heel_angle
	sailing_input.roll_rate_rps = roll_rate_rps
	sailing_input.yaw_rate_rps = yaw_rate_rps
	sailing_input.on_water = on_water
	sailing_input.surface_roll = contact.surface_roll
	sailing_input.surface_roll_rate = contact.surface_roll_rate
	sailing_input.steering = physical_steering
	sailing_input.air_balance = board_pivot_input
	sailing_input.tack_in_progress = maneuver == Maneuver.TACK
	sailing_input.rider_lean_rad = rider_lean_rad
	sailing_input.rider_lean_rate_rps = rider_lean_rate_rps
	sailing_input.rider_side = rider_side
	# The change-of-sides schedule decides what the sail and the rider's hands
	# carry in each phase. The sail pulls or pushes the rider only through a
	# hand on the boom.
	var holding: bool = stance.hand_gripping.get("Left", false) or stance.hand_gripping.get("Right", false)
	# A sail held on its old side has the wind on its other face once the
	# wind's sheet angle is on the other side.
	var backed := signf(sail_rotation_angle) != signf(_signed_sheet_angle(apparent, board_right))
	# True once the sail has swung onto the rider's new side.
	var crossed := not is_zero_approx(rider_side) and SailingDynamicsScript.rider_side_for(sail_rotation_angle, rider_side) != signf(rider_side)
	sequence.step(delta, rig_contact.stage, backed, crossed, holding, sailing_output.rider_pull_load)
	sailing_input.rider_boom_hold = sequence.boom_hold
	sailing_input.rider_stepping = rig_contact.stage > 0
	sailing_input.boost_requested = intent.boost
	sailing_input.boost_charge = boost_charge
	sailing_input.boost_exhausted = boost_exhausted
	sailing_input.sail_swing_rate_rps = swing_rate
	sailing_input.rig_pump_rate_rps = pump_rate
	sailing_input.effective_true_wind = effective_wind
	sailing_input.stability_assist = float(tuning.stability_assist)
	sailing_input.no_go_softening = float(tuning.no_go_softening)
	sailing_input.drag_scale = float(tuning.drag_scale)
	sailing_input.sail_area_m2 = sail_area_m2
	sailing_input.board = board
	sailing_input.sail_sheeting = sequence.sheeting
	sailing_input.sail_spill = sail_spill
	sailing_input.harness_load = harness_load
	sailing_input.foil_flying = foil.is_flying()
	SailingDynamicsScript.step(sailing_input, sailing_output)
	_update_spill(delta, on_water)
	_update_harness(delta, on_water and not is_airborne)
	var foil_event := _update_foil(delta, on_water and not is_airborne, board_forward, intent)

	velocity.x = sailing_output.horizontal_velocity.x
	velocity.z = sailing_output.horizontal_velocity.z
	body.velocity = velocity
	boost_charge = sailing_output.boost_charge
	boost_exhausted = sailing_output.boost_exhausted
	heel_angle = sailing_output.heel_angle_rad
	roll_rate_rps = sailing_output.roll_rate_rps
	yaw_rate_rps = sailing_output.yaw_rate_rps
	rider_lean_rad = sailing_output.rider_lean_rad
	rider_lean_rate_rps = sailing_output.rider_lean_rate_rps
	rider_side = sailing_output.rider_side
	effective_wind = sailing_output.effective_true_wind
	apparent = sailing_output.apparent_wind
	if sailing_output.wipeout_requested:
		begin_wipeout(
			apparent,
			sailing_output.wipeout_sail_force_n,
			true,
			sailing_output.wipeout_push_world,
			sailing_output.wipeout_reason
		)
	elif foil_event == "crashed":
		begin_wipeout(apparent, sailing_output.sail_force_n, false, Vector3.ZERO, "Breached the foil")
	elif _overloaded_on_the_hook(delta):
		begin_wipeout(apparent, sailing_output.sail_force_n, false, Vector3.ZERO, "Catapulted")
	elif pump_pulling and (sailing_output.rider_boom_pull_n > PUMP_ARM_FORCE_N or _steady_power_ratio > PUMP_OVERPOWER_CATAPULT):
		# Mid-pull the rider cannot ease the sail: once it pulls harder than
		# their arms can, or than they can hold, it takes them over the boom.
		begin_wipeout(apparent, sailing_output.sail_force_n, false, Vector3.ZERO, "Catapulted")
	_apply_rig_contact(apparent, board_right)
	if not is_wiped_out:
		wind_field.cast_shadow(get_instance_id(), transform.origin, apparent, sail_area_m2)
	# A wipeout this tick ends the ride: the board still falls and moves, but
	# the rider cannot pop, steer a trick or catch a rail on the way down.
	var riding := not is_wiped_out
	_integrate_vertical(delta, on_water, intent.jump and riding)
	_rotate_body_yaw(sailing_output.yaw_delta_rad)
	if riding and freestyle_enabled and is_airborne and trick_controller != null:
		trick_controller.update_airborne(
			delta,
			board_pivot_input,
			sail_distance_input,
			intent.grab_left,
			intent.grab_right,
			intent.signature
		)
	_move_body(delta)
	if riding and freestyle_enabled and is_airborne:
		_try_attach_to_grind_rail(intent.jump)
	if presenter != null:
		presenter.publish_rider_step(delta, wind_sample, apparent, sailing_output.planing_factor, sailing_output.boost_active, contact_phase != Contact.WATER)

func _apply_rig_contact(apparent: Vector3, board_right: Vector3) -> void:
	if rig_contact.fall_requested and not is_wiped_out:
		begin_wipeout(apparent, rig_contact.force_n, false, board_right * signf(rig_contact.blocked_angle), "Rig contact")

func _update_sail_trim(input_axis: float, apparent: Vector3, forward: Vector3, auto_trim: float, delta: float) -> void:
	sail_sheet_angle = clampf(sail_sheet_angle + input_axis * GameConfig.SAIL_TRIM_RATE * delta, MIN_SHEET_RAD, MAX_SHEET_RAD)
	if absf(input_axis) > 0.05 or auto_trim <= 0.001 or apparent.length_squared() < 0.1:
		return
	var target := trim_target_rad(apparent, forward)
	var assist_weight := 1.0 - exp(-auto_trim * 2.4 * delta)
	sail_sheet_angle = lerpf(sail_sheet_angle, target, assist_weight)

## Returns the sheet angle trim assistance steers to: the apparent wind's angle
## off the bow (`forward`) less the angle of attack that keeps flow attached,
## within the sheet's range. Telemetry publishes the same target, so the HUD's
## trim band is centred on what the assist aims for.
static func trim_target_rad(apparent: Vector3, forward: Vector3) -> float:
	var incoming := -Vector3(apparent.x, 0.0, apparent.z).normalized()
	var wind_angle := absf(forward.signed_angle_to(incoming, Vector3.UP))
	# Trim to attached flow relative to apparent wind. Scaling the wind angle
	# leaves the sail deeply stalled on reaches, loading the rider with drag.
	return clampf(wind_angle - SailTrimScript.ATTACHED_ANGLE_RAD, MIN_SHEET_RAD, MAX_SHEET_RAD)

## Returns this tick's `SailTrim.State` for the sheet in `apparent` wind. Trim
## reads NEUTRAL in calm air, off the water, through a change of sides and
## during Recovery.
func trim_state(apparent: Vector3) -> SailTrimScript.State:
	var transform: Transform3D = body.global_transform
	var readable := not is_wiped_out \
		and contact_phase == Contact.WATER \
		and maneuver == Maneuver.NONE \
		and sequence.phase == ManeuverSequenceScript.Phase.SAILING \
		and rig_contact.stage == 0 \
		and Vector2(apparent.x, apparent.z).length() >= SailTrimScript.CALM_APPARENT_MPS
	return SailTrimScript.classify(
		readable,
		sail_sheet_angle,
		trim_target_rad(apparent, -transform.basis.z.normalized()),
		sailing_output.angle_of_attack_rad,
		sailing_output.stalled
	)

func _signed_sheet_angle(apparent: Vector3, board_right: Vector3) -> float:
	var incoming := -Vector3(apparent.x, 0.0, apparent.z)
	var tack_sign := -signf(incoming.dot(board_right))
	if is_zero_approx(tack_sign):
		tack_sign = 1.0
	return sail_sheet_angle * tack_sign

func _reset_rider_balance() -> void:
	rider_lean_rad = 0.0
	rider_lean_rate_rps = 0.0
	rider_side = 0.0

## Transitions the rider into the automatic recovery sequence starting at
## `RecoveryPhase.CATAPULT`, applying the wipeout impulse unless preapplied.
func begin_wipeout(
	apparent: Vector3,
	sail_force_n: float,
	physics_preapplied := false,
	resolved_push_world := Vector3.ZERO,
	reason := "Wipeout"
) -> void:
	if is_wiped_out:
		return
	if trick_controller != null:
		trick_controller.bail("Wipeout")
	_clear_trick_pose(true)
	_reset_pump()
	sail_spill = 0.0
	_set_hooked(false)
	_reset_harness()
	_steady_power_ratio = 0.0
	foil.reset()
	var basis: Basis = body.global_transform.basis
	var push_world := resolved_push_world if resolved_push_world.length_squared() >= 0.1 else sailing_output.sail_force
	push_world.y = 0.0
	if push_world.length_squared() < 0.1:
		push_world = Vector3(apparent.x, 0.0, apparent.z)
	if push_world.length_squared() < 0.1:
		push_world = basis.x
	if reason == "Fell backward":
		# Fall away from the rig from where the rider actually stands, since
		# mid-tack they may already have stepped around the mast.
		var across := stance.rider.origin.x - RiderStanceScript.SAIL_BASE.origin.x
		if absf(across) > 0.05:
			push_world = basis.x * signf(across)
	push_world = push_world.normalized()
	wipeout_push_local = basis.inverse() * push_world
	wipeout_push_local.y = 0.0
	wipeout_push_local = wipeout_push_local.normalized()
	wipeout_sail_force_n = maxf(sail_force_n, 1.0)
	wipeout_elapsed = 0.0
	_reset_rider_balance()
	sequence.interrupt()
	rig_contact.release_load()
	is_wiped_out = true
	recovery_phase = RecoveryPhase.CATAPULT
	_announce_recovery_phase()
	_end_turn()
	if not physics_preapplied:
		var shove_mps := clampf(wipeout_sail_force_n / GameConfig.RIDER_MASS_KG * 0.22, 1.2, 4.2)
		body.velocity += push_world * shove_mps
		heel_angle -= clampf(wipeout_push_local.x, -1.0, 1.0) * deg_to_rad(13.0)
	_emit_event("wipeout_started", [reason, wipeout_sail_force_n])

func _update_wipeout(delta: float, wind_sample: WindSample, apparent: Vector3) -> void:
	_reset_rider_balance()
	roll_rate_rps *= exp(-3.0 * delta)
	yaw_rate_rps *= exp(-3.0 * delta)
	var velocity: Vector3 = body.velocity
	contact.sample(wind_field.waves, simulation_time, body.global_transform, velocity, heel_angle, roll_rate_rps, WATER_RIDE_HEIGHT)
	var drift_blend := 1.0 - exp(-1.25 * delta)
	velocity.x = lerpf(velocity.x, contact.water_velocity.x, drift_blend)
	velocity.z = lerpf(velocity.z, contact.water_velocity.z, drift_blend)
	velocity.y += contact.acceleration * delta
	body.velocity = velocity
	contact.advance(delta)
	heel_angle = lerpf(heel_angle, 0.0, 1.0 - exp(-2.3 * delta))
	_move_body(delta)
	_advance_recovery_clock(delta)
	if is_wiped_out:
		_advance_stance(delta, apparent, wind_sample.velocity, wind_sample.gust_factor)
	if presenter != null:
		presenter.publish_rider_step(delta, wind_sample, apparent, 0.0, false, false)

func _advance_recovery_clock(delta: float) -> void:
	var remaining := maxf(delta, 0.0)
	var transitions := 0
	while is_wiped_out and transitions < 4:
		var duration := recovery_phase_duration(recovery_phase)
		if duration <= 0.0:
			_finish_recovery()
			break
		var phase_remaining := maxf(0.0, duration - wipeout_elapsed)
		if remaining < phase_remaining:
			wipeout_elapsed += remaining
			break
		wipeout_elapsed = duration
		remaining = maxf(0.0, remaining - phase_remaining)
		transitions += 1
		match recovery_phase:
			RecoveryPhase.CATAPULT:
				recovery_phase = RecoveryPhase.TREADING
				wipeout_elapsed = 0.0
				_announce_recovery_phase()
			RecoveryPhase.TREADING:
				recovery_phase = RecoveryPhase.CLIMBING
				wipeout_elapsed = 0.0
				_announce_recovery_phase()
			_:
				_finish_recovery()
		if remaining <= 0.0:
			break

## Returns the duration in seconds of `phase`, or 0.0 when not recovering.
func recovery_phase_duration(phase: int) -> float:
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
	# presentation and velocities are settled, leaving the body transform untouched.
	body.velocity = Vector3.ZERO
	heel_angle = 0.0
	roll_rate_rps = 0.0
	yaw_rate_rps = 0.0
	is_airborne = false
	intentional_air = false
	_falling_from_rail = false
	_dry_time = 0.0
	landing_air_time = 0.0
	_end_turn()
	_reset_rider_balance()
	wipeout_elapsed = 0.0
	wipeout_sail_force_n = 0.0
	if trick_controller != null:
		trick_controller.clear_active_state()
	# Keep the final climb pose. The next authoritative riding frame blends
	# contacts toward the current rig without a visible rest-pose teleport.
	recovery_phase = RecoveryPhase.NONE
	is_wiped_out = false
	_announce_recovery_phase()
	_emit_event("recovery_completed")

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
			stable_wind_side = current_wind_side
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
	var travel := clampf(wind_side_component * maneuver_start_wind_side, -span, span)
	maneuver_progress = clampf(inverse_lerp(span, -span, travel), 0.0, 1.0)
	# The turn's phases: APPROACH (still on the starting side) and CROSSED (the
	# wind on the new side now). Only a crossed turn completes, while one that
	# falls back onto the starting side is cancelled so the rider walks back.
	maneuver_crossed = absf(wind_side_component) > 0.035 and current_wind_side != maneuver_start_wind_side
	_turn_crossed = _turn_crossed or maneuver_crossed
	_crossed_seconds = _crossed_seconds + delta if maneuver_crossed else 0.0
	var exited := (
		wind_angle >= TACK_EXIT_RAD
		if maneuver == Maneuver.TACK
		else wind_angle <= GYBE_EXIT_RAD
	)
	if maneuver_crossed:
		if exited and _maneuver_elapsed >= 0.20:
			_complete_maneuver(current_wind_side)
		elif _crossed_seconds >= CROSSED_TURN_SECONDS:
			# Sailing on high after a tack, or deep after a gybe, is still the
			# new tack. A board stuck in irons, making no headway, did not tack.
			var headway: float = (body.velocity as Vector3).dot(flat_forward)
			if headway >= MIN_MANEUVER_SPEED_MPS:
				_complete_maneuver(current_wind_side)
			else:
				_cancel_maneuver()
		return
	if (_turn_crossed and exited) or _maneuver_elapsed > APPROACH_TURN_SECONDS:
		_cancel_maneuver()

func _begin_maneuver(kind: int, wind_side: float) -> void:
	if is_zero_approx(wind_side):
		wind_side = stable_wind_side
	_end_turn()
	maneuver = kind
	maneuver_start_wind_side = wind_side
	_emit_event("maneuver_started", [_maneuver_kind_name(kind), tack_name(wind_side)])

func _complete_maneuver(wind_side: float) -> void:
	var completed_kind := maneuver
	stable_wind_side = wind_side if not is_zero_approx(wind_side) else -maneuver_start_wind_side
	_end_turn()
	maneuver_progress = 1.0
	_emit_event("maneuver_completed", [_maneuver_kind_name(completed_kind), tack_name(stable_wind_side)])

# The board never reached the new tack. A change of sides it started turns back
# as a plain walk round, not a tack's.
func _cancel_maneuver() -> void:
	var cancelled_kind := maneuver
	_end_turn()
	sequence.turn_cancelled()
	_emit_event("maneuver_cancelled", [_maneuver_kind_name(cancelled_kind), tack_name(maneuver_start_wind_side)])

# Clears the board's turn. Every way a turn ends goes through here: done,
# cancelled, a wipeout, a recovery, or a reset.
func _end_turn() -> void:
	maneuver = Maneuver.NONE
	maneuver_progress = 0.0
	_maneuver_elapsed = 0.0
	maneuver_crossed = false
	_turn_crossed = false
	_crossed_seconds = 0.0

func _update_sail_rotation(apparent: Vector3, board_right: Vector3, delta: float) -> void:
	var desired := _signed_sheet_angle(apparent, board_right)
	var response := 8.0
	if maneuver != Maneuver.NONE:
		# The rig luffs through the bow during a tack and the boom crosses more
		# decisively through a gybe. This is also the chord used by the force model,
		# so the visible hand-over and the loss/recovery of drive stay synchronized.
		var sail_side := -maneuver_start_wind_side
		var transfer := smoothstep(0.14, 0.86, maneuver_progress)
		desired = lerpf(sail_side * sail_sheet_angle, -sail_side * sail_sheet_angle, transfer)
		response = 5.4 if maneuver == Maneuver.TACK else 9.0
	else:
		# Pumping sheets the sail in as the rider pulls, while reaching out
		# leaves the trim alone.
		var swing := maxf(pump_position, 0.0) * PUMP_SWING_RAD
		if not is_zero_approx(swing):
			var side := signf(desired) if not is_zero_approx(desired) else signf(sail_rotation_angle)
			desired = side * clampf(absf(desired) - swing, MIN_SHEET_RAD, MAX_SHEET_RAD)
			response = PUMP_ARM_RESPONSE
	sail_target_angle = desired
	sail_rotation_angle = lerp_angle(sail_rotation_angle, desired, 1.0 - exp(-response * delta))

func _maneuver_kind_name(kind: int) -> String:
	return "tack" if kind == Maneuver.TACK else "gybe"

## Returns `"starboard tack"` when `wind_side` is positive, otherwise `"port tack"`.
func tack_name(wind_side: float) -> String:
	return "starboard tack" if wind_side > 0.0 else "port tack"

## Returns the lowercase name of the active recovery phase, or `"riding"`.
func recovery_phase_name() -> String:
	match recovery_phase:
		RecoveryPhase.CATAPULT:
			return "catapult"
		RecoveryPhase.TREADING:
			return "treading"
		RecoveryPhase.CLIMBING:
			return "climbing"
		_:
			return "riding"

## Returns normalized progress in 0..1 within the current recovery phase.
func recovery_progress() -> float:
	var duration := recovery_phase_duration(recovery_phase)
	return clampf(wipeout_elapsed / duration, 0.0, 1.0) if duration > 0.0 else 0.0

func _announce_recovery_phase() -> void:
	_emit_event("recovery_phase_changed", [recovery_phase_name()])

## Returns the HUD status string for recovery, active tack/gybe, or current tack.
func maneuver_status() -> String:
	if is_wiped_out:
		match recovery_phase:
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
			return tack_name(stable_wind_side)

func _integrate_vertical(delta: float, on_water: bool, jump_pressed: bool) -> void:
	var velocity: Vector3 = body.velocity
	if on_water:
		# Touchdown resolves the air before anything else, however short it
		# was, so a pop on the same tick cannot skip a bail, and a trick never
		# stays open on the water.
		if is_airborne:
			_land(velocity)
			velocity = body.velocity
		is_airborne = false
		intentional_air = false
		_falling_from_rail = false
		_dry_time = 0.0
		landing_air_time = 0.0
		if jump_pressed and not is_wiped_out:
			intentional_air = true
			velocity.y = GameConfig.JUMP_IMPULSE_MPS * float(board.pop) * (0.82 + 0.18 * sailing_output.planing_factor)
			body.velocity = velocity
			is_airborne = true
			if freestyle_enabled and trick_controller != null:
				trick_controller.begin_airborne(false, _takeoff_facts("pop"))
			_emit_event("jump_started")
		else:
			velocity.y += contact.acceleration * delta
			body.velocity = velocity
	else:
		_dry_time += delta
		landing_air_time += delta
		# Brief crest separation is chop, not a trick opportunity.
		if _dry_time > 0.12:
			is_airborne = true
		# Leaving a crest or ramp without the jump button is a launch, whereas
		# dropping from a lost rail is not.
		if not intentional_air and not _falling_from_rail and _dry_time > 0.22 and body.global_transform.origin.y > contact.mean_height + 0.5:
			intentional_air = true
			if freestyle_enabled and trick_controller != null:
				trick_controller.begin_airborne(false, _takeoff_facts("launch"))
		velocity.y -= GameConfig.GRAVITY * delta
		body.velocity = velocity
	contact.advance(delta)

# The board met the water from the air. A brief hop (0.16 s or less) makes no
# splash and scores no clean landing, but its trick is still resolved.
func _land(velocity: Vector3) -> void:
	var real_air := landing_air_time > 0.16
	if real_air:
		water_impact_load = clampf(contact.closing_speed / 7.0, 0.0, 1.0)
		_emit_event("water_impact", [contact.closing_speed])
	# A wipeout earlier this tick (a host hazard, say) already ended the air.
	if not intentional_air or is_wiped_out:
		return
	var trick_bailed := false
	if freestyle_enabled and trick_controller != null:
		var trick_result := trick_controller.resolve_landing()
		if bool(trick_result.get("bailed", false)):
			trick_bailed = true
			SailingDynamicsScript.apply_external_wipeout(
				sailing_input,
				sailing_output,
				Vector3(velocity.x, 0.0, velocity.z),
				320.0
			)
			velocity.x = sailing_output.horizontal_velocity.x
			velocity.z = sailing_output.horizontal_velocity.z
			body.velocity = velocity
			heel_angle = sailing_output.heel_angle_rad
			begin_wipeout(
				sailing_output.apparent_wind,
				sailing_output.wipeout_sail_force_n,
				true,
				sailing_output.wipeout_push_world,
				sailing_output.wipeout_reason
			)
	if real_air and not trick_bailed:
		var score := int(round(landing_air_time * 180.0 + velocity.length() * 7.0))
		_emit_event("landing_scored", ["Clean landing", score])
	if not trick_bailed:
		_clear_trick_pose(false)

## The takeoff facts a pop would record now (see _takeoff_facts), so coaching
## prompts judge a named move's entry exactly as the air would.
func takeoff_facts(source: String) -> Dictionary:
	return _takeoff_facts(source)

# How an air began, for named freestyle moves (TrickController.begin_airborne):
# "pop" off the jump button, "launch" off a ramp or crest without it, or
# "rail". A pop counts as off a kicker when the bow is riding up a wave face.
func _takeoff_facts(source: String) -> Dictionary:
	var velocity: Vector3 = body.velocity
	var transform: Transform3D = body.global_transform
	var forward := Vector3(-transform.basis.z.x, 0.0, -transform.basis.z.z).normalized()
	var right := Vector3(transform.basis.x.x, 0.0, transform.basis.x.z).normalized()
	var wind := sailing_output.effective_true_wind
	var incoming := -Vector3(wind.x, 0.0, wind.z)
	var off_bow := 0.0
	var downwind := 0.0
	if incoming.length_squared() > 0.01:
		incoming = incoming.normalized()
		off_bow = rad_to_deg(forward.angle_to(incoming))
		# A positive spin yaws the bow left, away from wind on the right.
		downwind = signf(incoming.dot(right))
	return {
		"source": source,
		"speed_mps": Vector2(velocity.x, velocity.z).length(),
		"planing": sailing_output.planing_factor,
		"wind_off_bow_degrees": off_bow,
		"downwind_spin": downwind,
		"kicker": source == "launch" or contact.pitch > 0.05 or contact.pitch_rate > 0.3,
	}

func _try_attach_to_grind_rail(jump_pressed: bool) -> bool:
	if not freestyle_enabled or trick_controller == null or is_wiped_out or trick_controller.grinding or _falling_from_rail or _grind_reacquire_cooldown > 0.0:
		return false
	var velocity: Vector3 = body.velocity
	var eligible := is_airborne and (velocity.y <= 1.0 or jump_pressed)
	if not eligible or not rail_source.is_valid():
		return false
	var rails: Array = rail_source.call()
	if rails.is_empty():
		return false
	var previous: Transform3D = body.global_transform
	var result := trick_controller.try_begin_grind(previous.origin, velocity, rails, true)
	if not bool(result.get("acquired", false)):
		return false
	_place_on_grind(result)
	stance.restore_limbs()
	if presenter != null:
		var placed: Transform3D = body.global_transform
		presenter.smooth_snap(
			placed.basis.inverse() * (previous.origin - placed.origin),
			angle_difference(placed.basis.get_euler().y, previous.basis.get_euler().y)
		)
	is_airborne = false
	landing_air_time = 0.0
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
		_place_on_grind(result)
		is_airborne = false
	elif bool(result.get("ended", false)):
		_place_on_grind(result)
		is_airborne = true
		# A clean exit carries the air and the trick chain on. Losing the rail
		# is a fall, so its splash is not a clean landing.
		var clean := bool(result.get("clean", false))
		intentional_air = clean
		_falling_from_rail = not clean
		_grind_reacquire_cooldown = 0.18
		landing_air_time = 0.0
		_clear_trick_pose(false)
		if clean:
			trick_controller.begin_airborne(true, _takeoff_facts("rail"))
		_move_body(delta)
	_advance_stance(delta, apparent, wind_sample.velocity, wind_sample.gust_factor)
	if presenter != null:
		# On the rail or just off it, the board is not on the water: the
		# planing latch holds, and no spray or wake is thrown onto the sea below.
		presenter.publish_rider_step(delta, wind_sample, apparent, 0.0, false, contact_phase != Contact.WATER)

# Applies a grind result's position, velocity, and rail-aligned heading.
func _place_on_grind(result: Dictionary) -> void:
	var transform: Transform3D = body.global_transform
	transform.origin = Vector3(result.position)
	var direction := Vector3(result.direction)
	var flat := Vector3(direction.x, 0.0, direction.z)
	if flat.length_squared() >= 0.001:
		flat = flat.normalized()
		var euler := transform.basis.get_euler()
		euler.y = atan2(-flat.x, -flat.z)
		transform.basis = Basis.from_euler(euler)
	body.global_transform = transform
	body.velocity = Vector3(result.velocity)

func _rotate_body_yaw(angle: float) -> void:
	var transform: Transform3D = body.global_transform
	transform.basis = transform.basis.rotated(Vector3.UP, angle)
	body.global_transform = transform

func _move_body(delta: float) -> void:
	if body is FreeBody:
		body.step_seconds = delta
	body.move_and_slide()

func _on_trick_boost_reward(amount: float) -> void:
	boost_charge = clampf(boost_charge + clampf(amount, 0.0, 0.32), 0.0, 1.0)

## Resets the board, rig, stance, trick state, and presenter to `spawn_transform`.
func reset_to_spawn() -> void:
	var transform := spawn_transform
	transform.origin.y = wind_field.waves.sample_at(transform.origin, wind_field.simulation_time_seconds).height + WATER_RIDE_HEIGHT
	body.global_transform = transform
	contact.reset()
	water_impact_load = 0.0
	intentional_air = false
	_falling_from_rail = false
	_dry_time = 0.0
	body.velocity = Vector3.ZERO
	sail_sheet_angle = 0.66
	# Sheet onto the leeward side for the spawn heading so a starboard-tack
	# spawn does not start backwinded.
	sail_rotation_angle = _signed_sheet_angle(wind_field.sample_at(transform.origin, simulation_time).velocity, transform.basis.x)
	sail_target_angle = sail_rotation_angle
	sail_sheeting = 1.0
	sail_spill = 0.0
	_reset_harness()
	_steady_power_ratio = 0.0
	foil.reset()
	boom_hold = 1.0
	boost_charge = 1.0
	boost_exhausted = false
	_reset_pump()
	heel_angle = 0.0
	roll_rate_rps = 0.0
	yaw_rate_rps = 0.0
	sailing_output = SailingDynamicsScript.StepOutput.new()
	is_airborne = false
	is_wiped_out = false
	recovery_phase = RecoveryPhase.NONE
	landing_air_time = 0.0
	_end_turn()
	_reset_rider_balance()
	wipeout_elapsed = 0.0
	wipeout_sail_force_n = 0.0
	_grind_reacquire_cooldown = 0.0
	if trick_controller != null:
		trick_controller.reset()
	stance.reset(sail_rotation_angle)
	if presenter != null:
		presenter.reset_presentation()
	_settle_spawn_stance()
	_announce_recovery_phase()
	_emit_event("run_reset")

func _settle_spawn_stance() -> void:
	var wind_sample := wind_field.sample_at(body.global_transform.origin, simulation_time)
	for step in roundi(SPAWN_SETTLE_SECONDS / SPAWN_SETTLE_STEP_SECONDS):
		_advance_stance(SPAWN_SETTLE_STEP_SECONDS, wind_sample.velocity, wind_sample.velocity, wind_sample.gust_factor)
	sail_rotation_angle = rig_contact.rig.basis.get_euler().y

## Enables or disables freestyle trick and grind handling, resetting active
## trick state when disabled.
func set_freestyle_enabled(enabled: bool) -> void:
	if freestyle_enabled == enabled:
		return
	freestyle_enabled = enabled
	if not enabled and trick_controller != null:
		trick_controller.reset()
		_clear_trick_pose(false)

## Returns how far in 0..1 the rider currently has the rig pulled in past trim.
func pump_stroke() -> float:
	return maxf(pump_position, 0.0)

# Holding reaches the rig out, letting go pulls it in to the depth reached, and
# then it settles back to trim. Off the water, in a maneuver, or during a
# change of sides the rider cannot pump and the rig settles.
func _update_pump(delta: float, held: bool, can_pump: bool) -> void:
	if not can_pump:
		pump_pulling = false
		pump_position = move_toward(pump_position, 0.0, delta / PUMP_SETTLE_SECONDS)
		_pump_held = held
		return
	if held:
		pump_pulling = false
		pump_position = move_toward(pump_position, -1.0, delta / PUMP_REACH_SECONDS)
	elif _pump_held and pump_position < -0.05:
		pump_pulling = true
		_pump_pull_target = -pump_position
		_emit_event("sail_pumped", [-pump_position])
	if pump_pulling:
		# A pull takes the same time however far the rig was reached, so a
		# short reach makes a slow, small stroke. The arms pull against the
		# boom load the sail puts on them.
		var load := maxf(sailing_output.rider_boom_pull_n, 0.0)
		var speed := clampf(1.0 - load / PUMP_ARM_FORCE_N, PUMP_MIN_PULL_SPEED, 1.0)
		pump_position = move_toward(pump_position, _pump_pull_target, 2.0 * _pump_pull_target * speed * delta / PUMP_PULL_SECONDS)
		pump_pulling = pump_position < _pump_pull_target
	elif not held:
		pump_position = move_toward(pump_position, 0.0, delta / PUMP_SETTLE_SECONDS)
	_pump_held = held

# Eases the sail toward spilling what the rider cannot hold, judged from the
# moment the sail would make fully powered, so spilling never feeds back on
# itself. Out of the water there is nothing to hold against.
func _update_spill(delta: float, on_water: bool) -> void:
	if not pump_pulling:
		_steady_power_ratio = lerpf(_steady_power_ratio, sailing_output.power_ratio if on_water else 0.0, 1.0 - exp(-delta / POWER_AVERAGE_SECONDS))
	var ratio := sailing_output.overpower_ratio if on_water else 0.0
	var target := clampf(1.0 - 1.0 / ratio, 0.0, MAX_SPILL) if ratio > 1.0 else 0.0
	var seconds := lerpf(SPILL_EASE_SECONDS, HOOKED_SPILL_EASE_SECONDS, harness_load) if target > sail_spill else SPILL_RECOVER_SECONDS
	sail_spill = move_toward(sail_spill, target, delta / seconds)

# Flies a foil board's wing: Q (left grab) presses the back foot to lift the
# nose, and E (right grab) presses the front foot down. Grabs only act in the
# air, so on the water they are free for this. Off a foil board or off the
# water, the foil settles down.
func _update_foil(delta: float, riding: bool, board_forward: Vector3, intent: RiderIntentScript) -> String:
	if not bool(board.get("foil", false)):
		foil.reset()
		return ""
	if not riding:
		return ""
	var velocity: Vector3 = body.velocity
	var pitch_input := (1.0 if intent.grab_left else 0.0) - (1.0 if intent.grab_right else 0.0)
	var event := foil.step(delta, velocity.dot(board_forward), pitch_input, float(tuning.stability_assist))
	if event == "breached":
		_emit_event("foil_breached")
	return event

# Whether a gust has overloaded a hooked-in rider long enough to carry them
# over the boom. An unhooked rider spills the overload at once instead.
func _overloaded_on_the_hook(delta: float) -> bool:
	var held := sailing_output.overpower_ratio * (1.0 - sail_spill)
	if held <= HOOKED_CATAPULT_RATIO:
		_overload_seconds = 0.0
		return false
	if harness_load < 0.5:
		sail_spill = clampf(1.0 - 1.0 / sailing_output.overpower_ratio, sail_spill, MAX_SPILL)
		_overload_seconds = 0.0
		return false
	_overload_seconds += delta
	return _overload_seconds >= HOOKED_CATAPULT_SECONDS

# Hooks in once settled on the plane, and unhooks for anything that needs the
# rider's arms or when the plane or the pull goes.
func _update_harness(delta: float, riding: bool) -> void:
	var pull := sailing_output.rider_boom_pull_n
	var gripping: bool = stance.hand_gripping.get("Left", false) and stance.hand_gripping.get("Right", false)
	var settled := (
		harness_enabled and riding and gripping
		and maneuver == Maneuver.NONE and rig_contact.stage == 0
		and is_zero_approx(pump_position) and not pump_pulling
	)
	if hooked_in:
		_lull_seconds = _lull_seconds + delta if pull < UNHOOK_LULL_PULL_N else 0.0
		if not settled or sailing_output.planing_factor < 0.35 or _lull_seconds >= UNHOOK_LULL_SECONDS:
			_set_hooked(false)
	else:
		var ready := settled and sailing_output.planing_factor >= 0.6 and pull >= HOOK_MIN_PULL_N and _steady_power_ratio <= 1.0 / (1.0 - HOOK_MAX_SPILL)
		_hook_ready_seconds = _hook_ready_seconds + delta if ready else 0.0
		if _hook_ready_seconds >= HOOK_IN_SECONDS:
			_set_hooked(true)
	harness_load = move_toward(harness_load, 1.0 if hooked_in else 0.0, delta / HARNESS_LOAD_SECONDS)

func _set_hooked(hooked: bool) -> void:
	if hooked == hooked_in:
		return
	hooked_in = hooked
	_hook_ready_seconds = 0.0
	_lull_seconds = 0.0
	_emit_event("harness_hooked", [hooked])

func _reset_harness() -> void:
	hooked_in = false
	harness_load = 0.0
	_overload_seconds = 0.0
	_hook_ready_seconds = 0.0
	_lull_seconds = 0.0

func _reset_pump() -> void:
	pump_position = 0.0
	pump_pulling = false
	_pump_pull_target = 0.0
	_pump_held = false
	_last_rig_angle = NAN

func _clear_trick_pose(preserve_rider_pose: bool) -> void:
	stance.clear_trick_pose(preserve_rider_pose)
	if presenter != null:
		presenter.clear_trick_pose(heel_angle, preserve_rider_pose)

# Builds this tick's stance frame, advances the stance, and shows it.
func _advance_stance(delta: float, apparent: Vector3, _true_wind: Vector3, gust_factor: float) -> void:
	var frame := _frame
	frame.apparent_wind = apparent
	frame.gust_factor = gust_factor
	frame.sail_force_n = sailing_output.sail_force_n
	# A spilling sail's leech twists off and flutters.
	frame.sheet_tension = (1.0 - inverse_lerp(MIN_SHEET_RAD, MAX_SHEET_RAD, sail_sheet_angle)) * (1.0 - 0.7 * sail_spill)
	frame.sail_rotation_angle = sail_rotation_angle
	frame.sail_target_angle = sail_target_angle
	frame.heel_angle = heel_angle
	frame.water_pitch = contact.pitch
	frame.water_pitch_rate = contact.pitch_rate
	frame.water_acceleration = contact.acceleration if contact.touching and not is_airborne else 0.0
	frame.landing_compression = water_impact_load
	frame.rider_hang_rad = rider_lean_rad * rider_side
	frame.steering = sailing_input.steering
	frame.planing_factor = sailing_output.planing_factor
	frame.pump_stroke = pump_stroke()
	frame.pump_tilt_rad = pump_position * PUMP_TILT_RAD
	frame.harness_load = harness_load
	# The board noses up or down a little with the wing's trim while flying.
	frame.foil_pitch = foil.trim * 0.08 if foil.is_flying() else 0.0
	frame.forward_acceleration = (sailing_output.horizontal_velocity - sailing_input.horizontal_velocity).dot(sailing_input.board_forward) / maxf(delta, 0.001)
	frame.sail_force_world = sailing_output.sail_force
	frame.maneuver = &"none" if maneuver == Maneuver.NONE else (&"tack" if maneuver == Maneuver.TACK else &"gybe")
	frame.maneuver_progress = maneuver_progress
	frame.maneuver_start_wind_side = maneuver_start_wind_side
	frame.recovery_phase = StringName(recovery_phase_name())
	frame.recovery_elapsed_seconds = wipeout_elapsed
	frame.recovery_progress = recovery_progress()
	frame.wipeout_push_local = wipeout_push_local
	var tricks := trick_controller
	frame.trick_active = tricks != null and (tricks.opportunity_active or tricks.grinding)
	frame.trick_rotation = tricks.get_presentation_rotation() if frame.trick_active else Vector3.ZERO
	frame.grinding = tricks != null and tricks.grinding
	frame.grind_balance = tricks.grind_balance if tricks != null else 0.0
	frame.signature_active = tricks != null and tricks.signature_active
	frame.current_grab = tricks.current_grab if tricks != null else ""
	stance.advance(frame, delta)
	if presenter != null:
		presenter.present_rider(frame, delta)

func _emit_event(event_name: StringName, arguments: Array = []) -> void:
	event_emitted.emit(event_name, arguments)
