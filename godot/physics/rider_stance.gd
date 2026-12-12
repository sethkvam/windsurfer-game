class_name RiderStance
extends RefCounted

## Headless rider stance: the rider's torso pose, planted feet, boom grips, hand
## transfers around the mast, and the swept body/rig contact that decides where
## the sail may swing. It works in board-rig space from the authored skeleton
## table below, so physics never depends on rendered nodes. `RiderSim` advances
## it once per tick, and `RiderPresentation` only displays the result.

const RigBodyContactScript := preload("res://physics/rig_body_contact.gd")
const ManeuverSequenceScript := preload("res://physics/maneuver_sequence.gd")
const AnimationTuning := preload("res://player/rider_animation_tuning.gd")

## Tuning resource controlling step timing, trick pose shaping, and recovery motion.
var animation_tuning: AnimationTuning = preload("res://player/rider_animation_defaults.tres")

## Facts one tick hands to the stance and, unchanged, to rider presentation.
class Frame extends RefCounted:
	## Apparent wind velocity in world space in m/s.
	var apparent_wind := Vector3.ZERO
	## Normalized gust activity in 0..1.
	var gust_factor := 0.0
	## Aerodynamic sail force magnitude in newtons.
	var sail_force_n := 0.0
	## Normalized sail sheet tension in 0..1.
	var sheet_tension := 0.0
	## Accepted or requested sail rig yaw angle in board-local radians.
	var sail_rotation_angle := 0.66
	## Where the wind and sheet put the sail, before easing and rig contact. It
	## decides which side of the mast the sail belongs on. NAN falls back to
	## `sail_rotation_angle` (for callers that pose the sail directly).
	var sail_target_angle := NAN
	## Landing knee-compression intensity in 0..1.
	var landing_compression := 0.0
	## Sampled board pitch angle from BoardContact in radians.
	var water_pitch := 0.0
	## Sampled board pitch angular rate from BoardContact in rad/s.
	var water_pitch_rate := 0.0
	## Net vertical water support acceleration from BoardContact in m/s^2.
	var water_acceleration := 0.0
	## Current board heel angle in radians.
	var heel_angle := 0.0
	## Physical lean from vertical about the feet, signed toward rig +X (board right).
	var rider_hang_rad := 0.0
	## Active steering input in -1..1.
	var steering := 0.0
	## Planing transition factor in 0..1.
	var planing_factor := 0.0
	## 0..1 shape of the current sail-pumping stroke.
	var pump_stroke := 0.0
	## How far this stroke pulls the rig toward the rider, about the mast foot.
	var pump_tilt_rad := 0.0
	## 0..1: how much of the rider's hang the harness lines carry.
	var harness_load := 0.0
	## Nose-up pitch of a flying foil board, shown on the board (rad).
	var foil_pitch := 0.0
	## Board forward acceleration in m/s^2.
	var forward_acceleration := 0.0
	## Aerodynamic sail force vector in world space in newtons.
	var sail_force_world := Vector3.ZERO
	## Active board turn maneuver (&"none", &"tack", or &"gybe").
	var maneuver: StringName = &"none"
	## Normalized progress of the active turn maneuver in 0..1.
	var maneuver_progress := 0.0
	## Initial wind side (+1 or -1) when the active turn maneuver started.
	var maneuver_start_wind_side := 1.0
	## Current recovery lifecycle phase (&"riding", &"catapult", &"treading", or &"climbing").
	var recovery_phase: StringName = &"riding"
	## Seconds elapsed in the current recovery phase.
	var recovery_elapsed_seconds := 0.0
	## Normalized progress of the current recovery phase in 0..1.
	var recovery_progress := 0.0
	## Board-local horizontal wipeout shove direction.
	var wipeout_push_local := Vector3.RIGHT
	## Whether a freestyle trick or grind pose is currently active.
	var trick_active := false
	## Active trick body rotation Euler angles in radians.
	var trick_rotation := Vector3.ZERO
	## Whether the rider is currently grinding a rail.
	var grinding := false
	## Signed rail grind balance offset in -1..1.
	var grind_balance := 0.0
	## Whether the signature trick move is currently active.
	var signature_active := false
	## Name of the active freestyle grab, or "" when no grab is held.
	var current_grab := ""

# Authored skeleton, in rider-rig space, taken from windsurfer_hero.glb
# (tools/blender). `rider_stance_test` checks these against the imported asset.
const JOINTS := {
	"LeftFoot": Vector3(-0.2, 0.19, 0.32),
	"LeftKnee": Vector3(-0.28, 0.52, 0.46),
	"LeftHip": Vector3(-0.12, 0.91, 0.55),
	"LeftShoulder": Vector3(-0.18, 1.4300001, 0.65),
	"LeftElbow": Vector3(-0.3, 1.18, 0.54),
	"LeftHand": Vector3(-0.22, 1.44, 0.18),
	"RightFoot": Vector3(0.2, 0.19, 0.78),
	"RightKnee": Vector3(0.28, 0.52, 0.64),
	"RightHip": Vector3(0.12, 0.91, 0.55),
	"RightShoulder": Vector3(0.18, 1.4300001, 0.65),
	"RightElbow": Vector3(0.3, 1.18, 0.54),
	"RightHand": Vector3(0.22, 1.44, 0.18),
}
# Boom grip targets in sail-rig space.
const GRIPS := {
	"PortFront": Vector3(-0.22, 1.453077, 0.4),
	"PortBack": Vector3(-0.22, 1.4161538, 0.88),
	"StarboardFront": Vector3(0.22, 1.453077, 0.4),
	"StarboardBack": Vector3(0.22, 1.4161538, 0.88),
}
# Rest transforms of the rider and sail rigs in board-rig space.
const RIDER_BASE := Transform3D.IDENTITY
const SAIL_BASE := Transform3D(Basis.IDENTITY, Vector3(0.0, 0.0, -0.28))
# Proximal pivots that trick poses rotate each limb about, in rider-rig space.
const LIMB_ANCHORS := {
	&"left_arm": Vector3(-0.2073, 1.329764, 0.711329),
	&"right_arm": Vector3(0.2073, 1.329764, 0.711329),
	&"left_leg": Vector3(-0.151841, 0.909162, 0.580849),
	&"right_leg": Vector3(0.151841, 0.909162, 0.51283),
}

## Athletic sideways stance. The torso turns about its spine so the shoulders
## run roughly along the boom while facing the sail: fully side-on when sheeted
## in, opening toward the bow as the sail eases out on a run. Feet stay planted
## in a side-on stance per tack, so trim changes never force extra steps.
const SPINE_PIVOT := Vector3(0.0, 0.0, 0.6)
const STANCE_FOOT_YAW := 1.05
const STANCE_FOOT_SPREAD := 0.30
const TORSO_YAW_MIN := 0.17
const TORSO_YAW_MAX := 1.40
# Riders rake the mast to windward over themselves as they hang back. This keeps
# the boom in reach while the rider can hang (55 degrees), and past 58 they let go.
const HANG_RIG_RAKE := 0.45
const HANG_RIG_RAKE_MAX_RAD := deg_to_rad(22.0)
## How closely the rig follows the rider's arms during a pumping stroke.
const PUMP_RIG_RESPONSE := 30.0
const HANG_RELEASE_RAD := deg_to_rad(58.0)
## Hooked into the harness the rider hangs from the lines, not from their
## arms, so the arms bend: the torso fits the grips with this share of the
## arm's full reach. It also matches the skinned arm, about 0.6 m to the palm
## against this table's 0.75 m, so hooked-in palms sit on the boom. The
## hips sit HOOKED_HIP_DROP lower into the harness.
const HOOKED_ARM_REACH := 0.8
const HOOKED_HIP_DROP := 0.06
## Hooked in, the body hangs out on the lines as one straight column from the
## feet, further than the physical lean alone shows, so the hips swing clear of
## the boom and the lines run down to them in front of the chest.
const HOOKED_HANG_GAIN := 0.6
## A free hand (crossing the mast in a tack or gybe, or regripping) reaches at
## up to this speed (m/s), speeding up and slowing down at the acceleration.
const FREE_HAND_SPEED := 4.5
const FREE_HAND_ACCELERATION := 45.0

## Swept body-to-rig collision solver and walk-around-the-mast route state.
var rig_contact := RigBodyContactScript.new()
## Decides when the rider walks round the mast and to which side. RiderSim
## supplies its own each tick, while a standalone stance walks by this one.
var sequence: ManeuverSequenceScript = ManeuverSequenceScript.new()
## Rider torso root transform in board-rig space.
var rider := RIDER_BASE
## Accepted sail rig transform in board-rig space.
var sail := SAIL_BASE
## Trick limb rotations that rider presentation applies (zero outside tricks).
var limb_rotations := {&"left_arm": Vector3.ZERO, &"right_arm": Vector3.ZERO, &"left_leg": Vector3.ZERO, &"right_leg": Vector3.ZERO}
## Whether trick limb rotations are currently active for presentation.
var limbs_rotated := false
## Rider-rig end points of trick limbs reaching for a tuned target. Rider
## presentation bends these limbs, and `limb_rotations` aims them for rigid rigs.
var limb_endpoints: Dictionary = {}
## Tuning pose key the trick limbs currently show (empty outside tricks).
var active_pose := ""
## Target foot positions on the board in board-rig space keyed by "Left" and "Right".
var foot_targets: Dictionary = {}
## Whether each foot ("Left", "Right") is currently planted and supporting weight.
var foot_support: Dictionary = {}
## Target hand positions in board-rig space keyed by "Left" and "Right".
var hand_targets: Dictionary = {}
## Whether each hand ("Left", "Right") is currently gripping its hold.
var hand_gripping: Dictionary = {}
## Active boom rail side (+1 or -1) for each hand ("Left", "Right").
var hand_rails: Dictionary = {}
## Named recovery hold ("deck", "boom", or "free") for each hand.
var hand_holds: Dictionary = {}
## Active sail side (+1 or -1) determining the rider's side-on stance.
var stance_side := 1.0
## Rig tilt toward the rider from pumping in radians (positive toward the rider).
var pump_tilt := 0.0
## Rate of change of `pump_tilt` in rad/s. The sailing step feels this motion as wind.
var pump_tilt_rate_rps := 0.0
## Name of the foot ("Left" or "Right") currently taking a step, or "" when planted.
var step_side := ""
## Name of the hand ("Left" or "Right") currently transferring around the mast, or "".
var transfer_hand := ""
## Waypoint stage (0..2) of the active hand transfer around the mast.
var transfer_stage := 0
## Resolved planted foot end points after the tick in rider-rig space.
var planted_feet: Dictionary = {}
## Resolved posed hand end points after the tick in rider-rig space.
var posed_hands: Dictionary = {}
## Last posed grip state per hand ("Left", "Right") after reach clamping.
var posed_gripping: Dictionary = {}
## Last posed hand positions in board-rig space keyed by "Left" and "Right".
var hand_positions: Dictionary = {}
## Recovery phase observed on the previous tick.
var last_recovery_phase: StringName = &"riding"
## Whether the rider is blending back into sailing contacts immediately after recovery.
var recovery_contact_blend := false

var _requested_rig := SAIL_BASE
# The pump tilt's share of the sail's roll, applied on top of its trim.
var _pump_roll := 0.0
var _support_at_tick_start: Dictionary = {}
var _pose_delta := 1.0 / 60.0
var _pose_entry_position := Vector3.ZERO
var _step_from := Vector3.ZERO
var _step_to := Vector3.ZERO
var _step_progress := 0.0
var _transfer_progress := 0.0
var _transfer_from := 1.0
var _transfer_to := 1.0
# Path left to the transferring hand's new grip, and where each hand was the
# tick before last (for its speed).
var _transfer_remaining := 0.0
var _hand_before: Dictionary = {}
var _elbow_offsets: Dictionary = {}
var _posed_joints: Dictionary = {}
var _recovery_entry := RIDER_BASE
var _recovery_hand_entry: Dictionary = {}
var _recovery_foot_entry: Dictionary = {}
var _recovery_settle_seconds := 0.0
# Authored shaping of the trick pose switch in progress (empty: none), time
# since that switch, and the torso it started from.
var _phase_shape: Dictionary = {}
var _phase_elapsed := 0.0
var _phase_from := RIDER_BASE
# A cleared trick pose: the next tick plans the stance from the rest torso.
var _plan_from_rest := false


## Returns the count (0, 1, or 2) of feet currently supporting the rider on deck.
func supported_feet() -> int:
	return int(foot_support.get("Left", false)) + int(foot_support.get("Right", false))


## Board-rig position of a boom grip on the given rail side.
func rail_target(side: String, rail: float) -> Vector3:
	var grip := ("Front" if side == "Left" else "Back") if rail > 0.0 else ("Back" if side == "Left" else "Front")
	return sail * (GRIPS[("Port" if rail > 0.0 else "Starboard") + grip] as Vector3)


## Returns the current board-rig target position for the given hand `side`.
func grip_target(side: String) -> Vector3:
	return hand_targets.get(side, rail_target(side, stance_side))


## Resets the stance and settles the rig for an explicit respawn or reset.
## Ordinary water recovery keeps its live pose instead.
func reset(sail_rotation_angle: float) -> void:
	rig_contact.reset()
	sequence.reset()
	foot_targets.clear()
	_elbow_offsets.clear()
	hand_rails.clear()
	hand_targets.clear()
	hand_gripping.clear()
	foot_support.clear()
	hand_positions.clear()
	posed_gripping.clear()
	hand_holds.clear()
	_hand_before.clear()
	step_side = ""
	transfer_hand = ""
	last_recovery_phase = &"riding"
	recovery_contact_blend = false
	_recovery_settle_seconds = 0.0
	pump_tilt = 0.0
	pump_tilt_rate_rps = 0.0
	_pump_roll = 0.0
	clear_trick_pose(false)
	rider = RIDER_BASE
	sail = _with_euler(sail, Vector3(sail.basis.get_euler().x, sail_rotation_angle, 0.0))

## Landing, activity exit or wipeout: drop trick limb offsets. A wipeout keeps
## the in-flight torso and limbs so recovery starts from them.
func clear_trick_pose(preserve_rider_pose := false) -> void:
	if not preserve_rider_pose:
		restore_limbs()
		# The next tick plans the stance from the rest torso, as it always has,
		# but the torso stays where it is until then: the rig contact moves it
		# from there at its capped rate, so touchdown shows no snap.
		_plan_from_rest = true

## Returns limbs to their authored rest pose (also after a grind snap).
func restore_limbs() -> void:
	_posed_joints.clear()
	limb_endpoints.clear()
	active_pose = ""
	limbs_rotated = false
	for role in limb_rotations.keys():
		limb_rotations[role] = Vector3.ZERO

## Advances the headless stance, walk route, swept rig contact, and limb poses
## by `delta` seconds using `frame`.
func advance(frame: Frame, delta: float) -> void:
	if _plan_from_rest:
		rider = RIDER_BASE
		_plan_from_rest = false
	_pose_delta = maxf(delta, 0.0)
	_support_at_tick_start = foot_support.duplicate()
	if not rig_contact.initialized:
		var initial_angles := sail.basis.get_euler()
		initial_angles.y = frame.sail_rotation_angle
		sail = _with_euler(sail, initial_angles)
		rig_contact.rig = sail
		rig_contact.exit_side = signf(frame.sail_rotation_angle) if absf(frame.sail_rotation_angle) > 0.01 else 1.0
		rig_contact.body = rider
		# Explicit spawn/reset has no previous swept pose. Start outside the
		# rig even when a caller supplies a tightly sheeted initial angle.
		for iteration in 16:
			var push := RigBodyContactScript.correction(rig_contact.body, rig_contact.rig)
			if push.length() < 0.0001:
				break
			rig_contact.body.origin += push
		rider = rig_contact.body
		rig_contact.initialized = true
	if frame.recovery_phase == &"riding":
		# The sequence decides whether and where to walk round the mast, while
		# the route only walks it (ADR 0001).
		sequence.command(rig_contact, frame.maneuver, frame.sail_target_angle, frame.sail_rotation_angle)
		rig_contact.advance_route(not step_side.is_empty(), hand_rails)
	var angles := sail.basis.get_euler()
	if frame.recovery_phase != &"riding":
		var slam_side := signf(frame.wipeout_push_local.x)
		if is_zero_approx(slam_side):
			slam_side = 1.0
		var knocked_down_weight := 1.0
		# Lay the mast away from the rider so the return path stays open.
		var water_roll := slam_side * deg_to_rad(62.0)
		if frame.recovery_phase == &"treading":
			water_roll += sin(frame.recovery_elapsed_seconds * TAU * 0.72) * deg_to_rad(3.5)
		elif frame.recovery_phase == &"climbing":
			var climb_progress := clampf(frame.recovery_progress, 0.0, 1.0)
			knocked_down_weight = 1.0 - smoothstep(0.08, 0.90, climb_progress)
		angles.y = lerp_angle(angles.y, frame.sail_rotation_angle + slam_side * deg_to_rad(24.0) * knocked_down_weight, 1.0 - exp(-5.0 * delta))
		angles.z = lerp_angle(angles.z, water_roll * knocked_down_weight, 1.0 - exp(-4.8 * delta))
		pump_tilt = 0.0
		pump_tilt_rate_rps = 0.0
		_pump_roll = 0.0
	else:
		# A pumping stroke is the rider's arms moving the boom, so the rig
		# follows it closely: sheeted in, and pulled over toward the rider.
		var yaw_response := PUMP_RIG_RESPONSE if not is_zero_approx(frame.pump_tilt_rad) else 10.0
		angles.y = lerp_angle(angles.y, frame.sail_rotation_angle, 1.0 - exp(-yaw_response * delta))
		var previous_tilt := pump_tilt
		pump_tilt = lerpf(pump_tilt, frame.pump_tilt_rad, 1.0 - exp(-PUMP_RIG_RESPONSE * delta))
		pump_tilt_rate_rps = (pump_tilt - previous_tilt) / delta if delta > 0.0 else 0.0
		var rake := clampf(frame.rider_hang_rad * HANG_RIG_RAKE, -HANG_RIG_RAKE_MAX_RAD, HANG_RIG_RAKE_MAX_RAD)
		angles.z = lerp_angle(angles.z - _pump_roll, -frame.heel_angle * 0.22 - rake, 1.0 - exp(-10.0 * delta))
		# The rider stands on the -stance_side of the rig, and +Z roll tips the
		# mast toward -X.
		_pump_roll = stance_side * pump_tilt
		angles.z += _pump_roll
	sail = _with_euler(sail, angles)
	var desired_sail := sail
	_requested_rig = sail
	sail = rig_contact.rig
	_update_rider_pose(delta, frame)
	if frame.recovery_phase != &"riding":
		# Restart the route from the side of the mast the rider is actually
		# climbing onto, not the far side of an interrupted maneuver, or the
		# rider and rig end up on opposite sides of the mast.
		rig_contact.stage = 0
		var body_x := rig_contact.body.origin.x
		rig_contact.exit_side = -signf(body_x) if absf(body_x) > 0.05 else stance_side
		sequence.interrupt()
	rig_contact.resolve(rider, desired_sail, _supports_feet, frame.recovery_phase != &"riding", delta)
	rider = rig_contact.body
	sail = rig_contact.rig
	for side in ["Left", "Right"]:
		if hand_gripping.get(side, false) and (frame.recovery_phase == &"riding" or hand_holds.get(side, "") == "boom"):
			hand_targets[side] = rail_target(side, hand_rails[side])
		if foot_support.get(side, false) and not _foot_reachable(side, rider):
			foot_support[side] = false
	if not frame.trick_active:
		_pose_sailing_limbs(frame)

func _update_rider_pose(delta: float, frame: Frame) -> void:
	_pose_entry_position = rider.origin
	rider = _with_euler(rider, rider.basis.get_euler())
	if frame.recovery_phase != last_recovery_phase:
		recovery_contact_blend = frame.recovery_phase == &"riding"
		_recovery_settle_seconds = 0.5 if recovery_contact_blend else 0.0
		_recovery_entry = rider
		for side in ["Left", "Right"]:
			# The board has moved since last frame. Capture the posed limbs in
			# its current space rather than pulling old world contacts backwards.
			_recovery_hand_entry[side] = rider * _posed_joint(side + "Hand")
			_recovery_foot_entry[side] = rider * _posed_joint(side + "Foot")
		last_recovery_phase = frame.recovery_phase
		step_side = ""
		transfer_hand = ""
	if frame.recovery_phase != &"riding":
		_update_contact_recovery(delta, frame)
		return
	if frame.trick_active:
		_update_trick_rider_pose(delta, frame)
		return
	_prepare_contacts(delta)
	restore_limbs()
	var hang := frame.rider_hang_rad
	if absf(hang) >= HANG_RELEASE_RAD:
		for side in ["Left", "Right"]:
			hand_gripping[side] = false
	var transfer_pose := 0.0
	if frame.maneuver != &"none":
		transfer_pose = sin(frame.maneuver_progress * PI)
	var target_position := RIDER_BASE.origin
	target_position.x -= stance_side * 0.10
	target_position.y -= frame.landing_compression * 0.14
	# Flex into upward water support and brace against rising/falling chop.
	var wave_brace := clampf(maxf(frame.water_acceleration, 0.0) / GameConfig.GRAVITY, 0.0, 1.0)
	# Give the transfer stance priority while a hand is reaching around the mast.
	var wave_balance := 1.0 - transfer_pose if transfer_hand.is_empty() else 0.0
	target_position.y -= (wave_brace * 0.065 + minf(absf(frame.water_pitch_rate), 0.8) * 0.025) * wave_balance
	target_position.y -= minf(absf(hang), 0.6) * 0.12 + absf(frame.steering) * 0.035 + frame.planing_factor * 0.025
	# A pumping stroke drops the hips and throws the body weight back off the boom.
	target_position.y -= frame.pump_stroke * 0.09
	target_position.y -= frame.harness_load * HOOKED_HIP_DROP
	target_position.z += clampf(frame.forward_acceleration / 5.0, -1.0, 1.0) * 0.035
	target_position.y -= 0.06 + transfer_pose * 0.10
	target_position.z -= transfer_pose * (0.48 if frame.maneuver == &"tack" else 0.10)
	if not transfer_hand.is_empty():
		target_position.z -= sin(_transfer_progress * PI) * 0.18
	if rig_contact.stage > 0:
		target_position = rig_contact.target
	# Riding positions describe the spine column, so offset the rig origin for
	# the torso's current turn.
	var rotation := rider.basis.get_euler()
	var previous_yaw := rotation.y
	target_position += SPINE_PIVOT - Basis(Vector3.UP, previous_yaw) * SPINE_PIVOT
	rider.origin = rider.origin.move_toward(target_position, 1.8 * delta)
	var target_rotation := Vector3.ZERO
	# Let the legs absorb part of board pitch while the upper body stays steadier.
	target_rotation.x -= clampf(frame.water_pitch * 0.45 + frame.water_pitch_rate * 0.06, -0.14, 0.14) * wave_balance
	# Hinge the whole body at the feet by the physical lean.
	target_rotation.z -= hang * (1.0 + HOOKED_HANG_GAIN * clampf(frame.harness_load, 0.0, 1.0)) + stance_side * frame.pump_stroke * 0.16
	target_rotation.y += transfer_pose * deg_to_rad(12.0 if frame.maneuver == &"tack" else 30.0) * frame.maneuver_start_wind_side
	# Square up toward the bow while a hand crosses the mast.
	if transfer_hand.is_empty():
		target_rotation.y += athletic_torso_yaw(sail.basis.get_euler().y) * (1.0 - transfer_pose)
	if rig_contact.stage > 0:
		target_rotation = Vector3.ZERO
	rotation.x = lerp_angle(rotation.x, target_rotation.x, 1.0 - exp(-7.0 * delta))
	rotation.y = lerp_angle(rotation.y, target_rotation.y, 1.0 - exp(-7.0 * delta))
	rotation.z = lerp_angle(rotation.z, target_rotation.z, 1.0 - exp(-14.0 * delta))
	# Turn about the spine rather than the rig origin, so the body column (and
	# the contact envelope around it) stays over the feet while the torso turns.
	rider.origin += Basis(Vector3.UP, previous_yaw) * SPINE_PIVOT - Basis(Vector3.UP, rotation.y) * SPINE_PIVOT
	rider = _with_euler(rider, rotation)

	_settle_free_hands(recovery_contact_blend)
	_fit_sailing_stance(frame)
	_recovery_settle_seconds = maxf(0.0, _recovery_settle_seconds - delta)
	if _recovery_settle_seconds <= 0.0 and hand_gripping.get("Left", false) and hand_gripping.get("Right", false):
		recovery_contact_blend = false


# Side-on deck stance for the rail the rider is sailing on: the front foot just
# aft of the mast toward windward, the back foot across the centreline.
func _stance_foot(side: String, rail: float) -> Vector3:
	var spine := Vector3(-rail * 0.10, (JOINTS[side + "Foot"] as Vector3).y, SPINE_PIVOT.z)
	var lateral := (-1.0 if side == "Left" else 1.0) * STANCE_FOOT_SPREAD
	return spine + Basis(Vector3.UP, -rail * STANCE_FOOT_YAW) * Vector3(lateral, 0.0, 0.0)


## Torso yaw that lines the shoulders up with the boom while facing the sail.
func athletic_torso_yaw(sail_yaw: float) -> float:
	var side_on := sail_yaw - stance_side * PI * 0.5
	if stance_side > 0.0:
		return clampf(side_on, -TORSO_YAW_MAX, -TORSO_YAW_MIN)
	return clampf(side_on, TORSO_YAW_MIN, TORSO_YAW_MAX)


func _prepare_contacts(delta: float) -> void:
	# Hysteresis follows the rig, including cancelled/reversed maneuvers.
	var sail_yaw := sail.basis.get_euler().y
	if absf(sail_yaw) > 0.14:
		stance_side = signf(sail_yaw)
	if foot_targets.is_empty():
		for side in ["Left", "Right"]:
			foot_targets[side] = _stance_foot(side, stance_side)
			foot_support[side] = true
			hand_rails[side] = stance_side
	var destinations: Dictionary = {}
	for side in ["Left", "Right"]:
		destinations[side] = _stance_foot(side, stance_side)
		if rig_contact.stage > 0:
			destinations[side].z += rig_contact.target.z
			destinations[side].x = clampf(destinations[side].x + rig_contact.target.x * 0.6, -0.43, 0.43)
	if step_side.is_empty():
		var largest := 0.045
		for side in ["Left", "Right"]:
			var distance: float = foot_targets[side].distance_to(destinations[side])
			if distance > largest:
				largest = distance
				step_side = side
		if not step_side.is_empty():
			_step_from = foot_targets[step_side]
			_step_to = _step_from.move_toward(destinations[step_side], 0.45)
			_step_progress = 0.0
	for side in ["Left", "Right"]:
		foot_support[side] = side != step_side
	if not step_side.is_empty():
		# Long steps around the mast take longer than a small stance adjustment.
		# The stance clock never delays steering or maneuver completion.
		var step_seconds := maxf(animation_tuning.step_seconds, _step_from.distance_to(_step_to) / 1.8)
		_step_progress = minf(1.0, _step_progress + maxf(delta, 0.0) / step_seconds)
		var foot := _step_from.lerp(_step_to, smoothstep(0.0, 1.0, _step_progress))
		foot.y += sin(_step_progress * PI) * animation_tuning.step_height
		foot_targets[step_side] = foot
		if _step_progress >= 1.0 and _foot_reachable(step_side, rider):
			foot_support[step_side] = true
			step_side = ""
	if transfer_hand.is_empty():
		# Release the rear hand first, retaining a real handhold on the rig.
		var order := ["Right", "Left"] if stance_side < 0.0 else ["Left", "Right"]
		for side in order:
			if hand_rails.get(side, stance_side) != stance_side:
				transfer_hand = side
				_transfer_from = hand_rails[side]
				_transfer_to = stance_side
				_transfer_progress = 0.0
				transfer_stage = 0
				break
	if not transfer_hand.is_empty():
		_transfer_progress = minf(1.0, _transfer_progress + maxf(delta, 0.0) / 0.38)
	for side in ["Left", "Right"]:
		hand_gripping[side] = side != transfer_hand
		hand_targets[side] = rail_target(side, hand_rails.get(side, stance_side))
		if side == transfer_hand:
			var sail_inverse := sail.affine_inverse()
			var start := sail_inverse * rail_target(side, _transfer_from)
			var finish := sail_inverse * rail_target(side, _transfer_to)
			# Go around the FRONT of the mast, never interpolate through canopy.
			var gate_a := Vector3(start.x * 1.25, 1.18, -0.30)
			var gate_b := Vector3(finish.x * 1.25, 1.18, -0.30)
			var waypoints := [gate_a, gate_b, finish]
			var hand := sail_inverse * (hand_positions.get(side, rail_target(side, _transfer_from)) as Vector3)
			# The reach slows onto the new grip, not at each gate on the way.
			_transfer_remaining = hand.distance_to(waypoints[transfer_stage])
			for index in range(transfer_stage, waypoints.size() - 1):
				_transfer_remaining += (waypoints[index] as Vector3).distance_to(waypoints[index + 1])
			if hand.distance_to(waypoints[transfer_stage]) < 0.035:
				if transfer_stage < 1:
					transfer_stage += 1
				else:
					hand_rails[side] = _transfer_to
					hand_gripping[side] = false
					transfer_stage = 2
					transfer_hand = ""
			hand_targets[side] = sail * (waypoints[transfer_stage] as Vector3)

func _settle_free_hands(recovering := false) -> void:
	for side in ["Left", "Right"]:
		if not hand_targets.has(side) or not hand_positions.has(side):
			continue
		var previous: Vector3 = hand_positions[side]
		var was_gripping: bool = posed_gripping.get(side, false)
		var regrip_distance := 0.015 if recovering else 0.07
		if not was_gripping and previous.distance_to(hand_targets[side]) > regrip_distance:
			hand_gripping[side] = false
		if not hand_gripping.get(side, false):
			if recovering:
				# A held glove can begin inside the conservative torso envelope.
				# Release toward its boundary at hand speed instead of teleporting.
				hand_targets[side] = previous.move_toward(_outside_torso(hand_targets[side]), FREE_HAND_SPEED * _pose_delta)
			else:
				# Accelerate off the boom and slow onto the next grip, or where the
				# arm, torso or sail stops it short, at a constant rate, cruising
				# at the free-hand speed in between.
				var target: Vector3 = hand_targets[side]
				var shoulder: Vector3 = JOINTS[side + "Shoulder"]
				var elbow: Vector3 = JOINTS[side + "Elbow"]
				var upper := shoulder.distance_to(elbow)
				var lower := elbow.distance_to(JOINTS[side + "Hand"])
				var rest := rider * _rested_hand(_within_reach(shoulder, rider.affine_inverse() * target, upper, lower), shoulder, upper, lower)
				var remaining := previous.distance_to(rest)
				if side == transfer_hand and rest.distance_to(target) < 0.01:
					remaining = _transfer_remaining
				var moved: float = previous.distance_to(_hand_before.get(side, previous))
				var step := minf(minf(FREE_HAND_SPEED * _pose_delta, moved + FREE_HAND_ACCELERATION * _pose_delta * _pose_delta), sqrt(2.0 * FREE_HAND_ACCELERATION * remaining) * _pose_delta)
				hand_targets[side] = _outside_torso(previous.move_toward(hand_targets[side], step))
		_hand_before[side] = previous

func _outside_torso(target_rig: Vector3) -> Vector3:
	# A glove-sized clearance around the authored vest so free reaches slide
	# around its front instead of cutting through it on their way to the boom.
	var target := rider.affine_inverse() * target_rig
	var hip := Vector3(0.0, 0.90, 0.55)
	var chest := Vector3(0.0, 1.44, 0.65)
	var axis := chest - hip
	var t := clampf((target - hip).dot(axis) / axis.length_squared(), 0.0, 1.0)
	var center := hip.lerp(chest, t)
	var radius := lerpf(0.19, 0.245, t) + 0.085
	var radial := target - center
	if radial.length() < radius:
		target = center + (radial.normalized() if radial.length_squared() > 0.000001 else Vector3.FORWARD) * radius
	return rider * target

func _fit_sailing_stance(frame: Frame) -> void:
	# Project the preferred counterbalance stance into the reach of the four
	# planted contacts. Move the torso instead of lengthening an arm or leg.
	# Only the torso moves inside the loop, so each contact's joint, target, and
	# reach are gathered once per tick.
	var recovering := frame.recovery_phase != &"riding" or recovery_contact_blend
	var counterbalancing := not recovering and rig_contact.stage == 0 and transfer_hand.is_empty() and absf(frame.rider_hang_rad) < HANG_RELEASE_RAD
	var arms: Array[Array] = []
	for side in ["Left", "Right"]:
		var shoulder: Vector3 = JOINTS[side + "Shoulder"]
		var elbow: Vector3 = JOINTS[side + "Elbow"]
		var hand: Vector3 = JOINTS[side + "Hand"]
		var reach := shoulder.distance_to(elbow) + elbow.distance_to(hand)
		var fold := absf(shoulder.distance_to(elbow) - elbow.distance_to(hand)) + 0.025
		if recovering:
			if hand_gripping.get(side, false) or frame.recovery_phase == &"climbing":
				arms.append([shoulder, grip_target(side), reach * 0.98, maxf(reach * 0.35, fold), false])
		elif counterbalancing:
			var bent := lerpf(0.98, HOOKED_ARM_REACH, clampf(frame.harness_load, 0.0, 1.0))
			arms.append([shoulder, rail_target(side, hand_rails.get(side, stance_side)), reach * bent, fold, true])
	var legs: Array[Array] = []
	for side in ["Left", "Right"]:
		if foot_support.get(side, false) or frame.recovery_phase in [&"riding", &"climbing"]:
			var hip: Vector3 = JOINTS[side + "Hip"]
			var knee: Vector3 = JOINTS[side + "Knee"]
			var foot: Vector3 = JOINTS[side + "Foot"]
			var reach := hip.distance_to(knee) + knee.distance_to(foot)
			# Keep a lifted foot from pulling the hip into a fully folded knee.
			# Moving the pelvis preserves both segment lengths and deck contacts.
			var fold_room := 0.35
			if frame.recovery_phase == &"climbing":
				fold_room = 0.45 * smoothstep(0.10, 0.55, frame.recovery_progress)
			legs.append([hip, foot_targets.get(side, foot), reach * 0.98, reach * fold_room])
	var riding := frame.recovery_phase == &"riding"
	var collision_rig := _requested_rig if rig_contact.stage == 0 else rig_contact.rig
	for iteration in 24:
		var start := rider.origin
		for arm in arms:
			_fit_contact(rider * (arm[0] as Vector3), arm[1], arm[2], arm[3])
			if arm[4]:
				var grip: Vector3 = arm[1]
				rider.origin -= _outside_torso(grip) - grip
		if riding:
			rider.origin += RigBodyContactScript.correction(rider, collision_rig)
		for leg in legs:
			_fit_contact(rider * (leg[0] as Vector3), leg[1], leg[2], leg[3])
		if rider.origin == start:
			# A fixed point: every further iteration would repeat this one.
			break
	# Reaching a new handhold must not teleport the pelvis. Supported feet get
	# the final correction below, and free hands release when they cannot yet reach.
	if recovery_contact_blend:
		rider.origin = _pose_entry_position.move_toward(rider.origin, 3.0 * _pose_delta)
	# Planted contacts win when the preferred crouch and a lifted foot compete.
	for side in ["Left", "Right"]:
		if foot_support.get(side, false):
			var hip: Vector3 = JOINTS[side + "Hip"]
			var knee: Vector3 = JOINTS[side + "Knee"]
			var foot: Vector3 = JOINTS[side + "Foot"]
			var reach := hip.distance_to(knee) + knee.distance_to(foot)
			_fit_contact(rider * hip, foot_targets[side], reach - 0.003)

func _fit_contact(start: Vector3, target: Vector3, reach: float, minimum := 0.0) -> void:
	var offset := target - start
	if offset.length() > reach:
		rider.origin += offset.normalized() * (offset.length() - reach)
	elif offset.length() < minimum:
		var direction := offset.normalized() if offset.length_squared() > 0.00001 else Vector3.UP
		rider.origin -= direction * (minimum - offset.length())

func _foot_reachable(side: String, pose: Transform3D) -> bool:
	var hip: Vector3 = JOINTS[side + "Hip"]
	var knee: Vector3 = JOINTS[side + "Knee"]
	var foot: Vector3 = JOINTS[side + "Foot"]
	var distance := (pose * hip).distance_to(foot_targets[side])
	return distance <= hip.distance_to(knee) + knee.distance_to(foot) - 0.002

func _supports_feet(pose: Transform3D) -> bool:
	for side in ["Left", "Right"]:
		if foot_support.get(side, false) and _support_at_tick_start.get(side, false) and not _foot_reachable(side, pose):
			return false
	return true

# Resolves where each hand and foot actually lands this tick, releasing grips
# the arm cannot reach or that would pass through the sail.
func _pose_sailing_limbs(frame: Frame) -> void:
	var rider_inverse := rider.affine_inverse()
	for side in ["Left", "Right"]:
		var foot: Vector3 = JOINTS[side + "Foot"]
		var knee: Vector3 = JOINTS[side + "Knee"]
		var hip: Vector3 = JOINTS[side + "Hip"]
		# Cancel torso translation/lean at the feet: boots stay on the deck.
		var planted := rider_inverse * (foot_targets.get(side, foot) as Vector3)
		planted = _within_reach(hip, planted, hip.distance_to(knee), knee.distance_to(foot))
		planted_feet[side] = planted
		_posed_joints[side + "Foot"] = planted
		var shoulder: Vector3 = JOINTS[side + "Shoulder"]
		var elbow: Vector3 = JOINTS[side + "Elbow"]
		var hand: Vector3 = JOINTS[side + "Hand"]
		var hand_target := rider_inverse * grip_target(side)
		if (frame.recovery_phase != &"riding" or recovery_contact_blend) and _elbow_offsets.has(side):
			# Bound motion relative to the moving shoulder too. A wrist moving
			# smoothly in board space can still cross a tumbling shoulder in one
			# frame and flip a nearly folded arm.
			var previous_offset: Vector3 = _elbow_offsets[side]
			var reachable_target := shoulder + previous_offset.move_toward(hand_target - shoulder, 1.5 * _pose_delta)
			if reachable_target.distance_to(hand_target) > 0.003:
				hand_gripping[side] = false
			hand_target = reachable_target
		var reachable_hand := _within_reach(shoulder, hand_target, shoulder.distance_to(elbow), elbow.distance_to(hand))
		# A sudden wide rig swing can move a rail beyond physical arm reach.
		# Release that contact so the existing free reach settles back before regrip.
		if reachable_hand.distance_to(hand_target) > 0.003:
			hand_gripping[side] = false
		hand_target = reachable_hand
		if frame.recovery_phase == &"riding" and not recovery_contact_blend:
			hand_target = _rested_hand(hand_target, shoulder, shoulder.distance_to(elbow), elbow.distance_to(hand))
			if hand_target.distance_to(rider_inverse * grip_target(side)) > 0.003:
				hand_gripping[side] = false
		_elbow_offsets[side] = hand_target - shoulder
		posed_hands[side] = hand_target
		_posed_joints[side + "Hand"] = hand_target
		posed_gripping[side] = hand_gripping.get(side, false)
		hand_positions[side] = rider * hand_target
	limbs_rotated = false


# Moves a reachable rider-rig hand point out of the torso and the sail while
# keeping it within the arm's reach.
func _rested_hand(hand: Vector3, shoulder: Vector3, upper: float, lower: float) -> Vector3:
	for iteration in 16:
		var rig_hand := _outside_torso(rider * hand)
		rig_hand += RigBodyContactScript.hand_correction(rig_hand, sail)
		hand = _within_reach(shoulder, rider.affine_inverse() * rig_hand, upper, lower)
	return hand

func _within_reach(start: Vector3, target: Vector3, upper: float, lower: float) -> Vector3:
	var offset := target - start
	var direction := offset.normalized() if offset.length_squared() > 0.000001 else Vector3.DOWN
	return start + direction * clampf(offset.length(), absf(upper - lower) + 0.002, upper + lower - 0.002)

## Trick poses and their tuning are authored on port tack, with the sail to +X.
## On starboard they mirror across the board's centreline, so leans and reaches
## stay relative to the sail: -1 while mirrored, otherwise 1.
func trick_mirror() -> float:
	return -1.0 if stance_side < 0.0 else 1.0

## Reflects a rider- or board-rig point between authored and shown trick space.
func mirror_trick_point(point: Vector3) -> Vector3:
	return Vector3(point.x * trick_mirror(), point.y, point.z)

## Joint that shows an authored trick end point ("left_hand") on this tack.
func trick_end_joint(end: String) -> String:
	if trick_mirror() < 0.0:
		end = ("right" + end.trim_prefix("left")) if end.begins_with("left") else ("left" + end.trim_prefix("right"))
	return end.to_pascal_case()

static func _mirror_euler(euler: Vector3) -> Vector3:
	return Vector3(euler.x, -euler.y, -euler.z)

func _update_trick_rider_pose(delta: float, frame: Frame) -> void:
	var mirror := trick_mirror()
	var pose_key := "Airborne"
	var target_position := RIDER_BASE.origin
	var target_rotation := Vector3.ZERO
	var left_arm := Vector3.ZERO
	var right_arm := Vector3.ZERO
	var left_leg := Vector3.ZERO
	var right_leg := Vector3.ZERO
	if frame.grinding:
		pose_key = "Grind"
		# Authored space, so the physical balance survives the mirror below.
		var balance := frame.grind_balance * mirror
		target_position.y -= 0.10
		target_position.x += balance * 0.10
		target_rotation.x += deg_to_rad(10.0)
		target_rotation.z -= balance * deg_to_rad(11.0)
		left_arm = Vector3(deg_to_rad(-22.0), 0.0, deg_to_rad(-34.0 - balance * 18.0))
		right_arm = Vector3(deg_to_rad(-22.0), 0.0, deg_to_rad(34.0 - balance * 18.0))
		left_leg = Vector3(deg_to_rad(18.0), 0.0, deg_to_rad(-8.0))
		right_leg = Vector3(deg_to_rad(18.0), 0.0, deg_to_rad(8.0))
	elif frame.signature_active:
		pose_key = "Storm Orbit"
		target_position.y += 0.10
		target_rotation.x -= deg_to_rad(8.0)
		left_arm = Vector3(deg_to_rad(-68.0), 0.0, deg_to_rad(-38.0))
		right_arm = Vector3(deg_to_rad(-68.0), 0.0, deg_to_rad(38.0))
		left_leg = Vector3(deg_to_rad(28.0), 0.0, deg_to_rad(-15.0))
		right_leg = Vector3(deg_to_rad(-18.0), 0.0, deg_to_rad(15.0))
	else:
		# A grab's pose lasts while the grab is held, and letting go plays its
		# release in the air.
		var grab := frame.current_grab
		if not grab.is_empty():
			pose_key = grab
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
	target_position *= animation_tuning.trick_body_scale
	target_rotation = target_rotation * animation_tuning.trick_body_scale + animation_tuning.offset_radians(pose_key, "body")
	left_arm = left_arm * animation_tuning.trick_arm_scale + animation_tuning.offset_radians(pose_key, "left_arm")
	right_arm = right_arm * animation_tuning.trick_arm_scale + animation_tuning.offset_radians(pose_key, "right_arm")
	left_leg = left_leg * animation_tuning.trick_leg_scale + animation_tuning.offset_radians(pose_key, "left_leg")
	right_leg = right_leg * animation_tuning.trick_leg_scale + animation_tuning.offset_radians(pose_key, "right_leg")
	if mirror < 0.0:
		target_position.x = -target_position.x
		target_rotation = _mirror_euler(target_rotation)
		var authored_left_arm := left_arm
		var authored_left_leg := left_leg
		left_arm = _mirror_euler(right_arm)
		right_arm = _mirror_euler(authored_left_arm)
		left_leg = _mirror_euler(right_leg)
		right_leg = _mirror_euler(authored_left_leg)
	# A pose switch with an authored entry/release moves the torso from where it
	# was along that curve. Otherwise, and while holding, it chases the pose at
	# the torso response, which lets it settle against rig contact.
	if pose_key != active_pose:
		_phase_shape = animation_tuning.transition_shape(active_pose, pose_key)
		_phase_elapsed = 0.0
		_phase_from = rider
	_phase_elapsed += maxf(delta, 0.0)
	var weight := 1.0 - exp(-animation_tuning.trick_response * maxf(delta, 0.0))
	var from := rider
	var shaping: bool = not _phase_shape.is_empty() and _phase_elapsed < _phase_shape.seconds + 0.5 * maxf(delta, 0.0)
	if shaping:
		from = _phase_from
		weight = AnimationTuning.shape_weight(_phase_shape, _phase_elapsed)
	rider.origin = from.origin.lerp(target_position, weight)
	var rotation := from.basis.get_euler()
	rotation.x = lerp_angle(rotation.x, target_rotation.x, weight)
	rotation.y = lerp_angle(rotation.y, target_rotation.y, weight)
	rotation.z = lerp_angle(rotation.z, target_rotation.z, weight)
	rider = _with_euler(rider, rotation)
	if shaping:
		# Targets go straight to the pose, and rider presentation eases the
		# limbs along the same curve.
		weight = 1.0
	limb_rotations[&"left_arm"] = left_arm
	limb_rotations[&"right_arm"] = right_arm
	limb_rotations[&"left_leg"] = left_leg
	limb_rotations[&"right_leg"] = right_leg
	limbs_rotated = true
	active_pose = pose_key
	var rider_inverse := rider.affine_inverse()
	for end: String in AnimationTuning.TARGETS:
		var tip := trick_end_joint(end)
		var side := "Left" if tip.begins_with("Left") else "Right"
		var arm := tip.ends_with("Hand")
		var role := StringName(side.to_lower() + ("_arm" if arm else "_leg"))
		var anchor: Vector3 = LIMB_ANCHORS[role]
		if not animation_tuning.has_target(pose_key, end):
			limb_endpoints.erase(role)
			_posed_joints[tip] = anchor + Basis.from_euler(limb_rotations[role]) * ((JOINTS[tip] as Vector3) - anchor)
			continue
		# Reach for the board-rig target from wherever the end point was, at
		# the torso's response, and never past the limb's length.
		var root: Vector3 = JOINTS[side + ("Shoulder" if arm else "Hip")]
		var middle: Vector3 = JOINTS[side + ("Elbow" if arm else "Knee")]
		var goal := _within_reach(root, rider_inverse * mirror_trick_point(animation_tuning.target(pose_key, end)), root.distance_to(middle), middle.distance_to(JOINTS[tip]))
		var reached: Vector3 = (limb_endpoints.get(role, _posed_joint(tip)) as Vector3).lerp(goal, weight)
		limb_endpoints[role] = reached
		_posed_joints[tip] = reached
		var rest: Vector3 = (JOINTS[tip] as Vector3) - anchor
		if (reached - anchor).length_squared() > 0.0001:
			limb_rotations[role] = Basis(Quaternion(rest.normalized(), (reached - anchor).normalized())).get_euler()


## Board-rig position of a hand or foot ("LeftHand", "RightFoot", ...).
func limb_endpoint(key: String) -> Vector3:
	return rider * _posed_joint(key)


func _posed_joint(key: String) -> Vector3:
	return _posed_joints.get(key, JOINTS[key])


func _update_contact_recovery(delta: float, frame: Frame) -> void:
	restore_limbs()
	var p := clampf(frame.recovery_progress, 0.0, 1.0)
	var push := frame.wipeout_push_local.normalized()
	if push.length_squared() < 0.1:
		push = Vector3.RIGHT
	var edge := _board_edge_offset(push)
	var target := _recovery_entry.origin
	var angles := Vector3.ZERO
	var cycle := frame.recovery_elapsed_seconds * TAU * animation_tuning.swim_frequency
	var sail_yaw := sail.basis.get_euler().y
	if absf(sail_yaw) > 0.14:
		stance_side = signf(sail_yaw)
	match frame.recovery_phase:
		&"catapult":
			var water_position := RIDER_BASE.origin + frame.wipeout_push_local * 2.25 - Vector3.UP * 1.45
			target = _recovery_entry.origin.lerp(water_position, smoothstep(0.0, 1.0, p))
			target.y += sin(p * PI) * animation_tuning.recovery_arc
			angles = _recovery_entry.basis.get_euler() + Vector3(-p * PI * 0.7, p * push.x * 0.5, -p * push.x * 0.8)
		&"treading":
			var alongside := RIDER_BASE.origin + edge + push * 0.22
			alongside.y -= 1.15
			target = _recovery_entry.origin.lerp(alongside, smoothstep(0.0, 1.0, p))
			target.y += sin(cycle) * 0.035
			angles.z = sin(cycle) * 0.05
		&"climbing":
			var crouched := RIDER_BASE.origin + edge * 0.22
			crouched.y -= 0.34
			var standing := RIDER_BASE.origin + Vector3(-stance_side * 0.10, -0.06, 0.0)
			if p < 0.64:
				target = _recovery_entry.origin.lerp(crouched, smoothstep(0.0, 0.64, p))
			else:
				target = crouched.lerp(standing, smoothstep(0.64, 1.0, p))
			angles.z = push.x * sin(p * PI) * 0.28
	var response := 1.0 - exp(-animation_tuning.recovery_response * maxf(delta, 0.0))
	rider.origin = rider.origin.lerp(target, response)
	var rotation := rider.basis.get_euler()
	rotation.x = rotate_toward(rotation.x, angles.x, delta * 3.5)
	rotation.y = rotate_toward(rotation.y, angles.y, delta * 3.5)
	rotation.z = rotate_toward(rotation.z, angles.z, delta * 3.5)
	rider = _with_euler(rider, rotation)
	for side in ["Left", "Right"]:
		var side_sign := -1.0 if side == "Left" else 1.0
		var hip: Vector3 = JOINTS[side + "Hip"]
		var shoulder: Vector3 = JOINTS[side + "Shoulder"]
		var swimming_foot := hip + Vector3(side_sign * 0.10, -0.66, sin(cycle + side_sign) * 0.13)
		var swimming_hand := shoulder + Vector3(side_sign * 0.46, -0.32, cos(cycle + side_sign) * 0.20)
		foot_targets[side] = rider * swimming_foot
		hand_targets[side] = rider * swimming_hand
		var release := smoothstep(0.0, 0.20, p)
		foot_targets[side] = (_recovery_foot_entry.get(side, foot_targets[side]) as Vector3).lerp(foot_targets[side], release)
		hand_targets[side] = (_recovery_hand_entry.get(side, hand_targets[side]) as Vector3).lerp(hand_targets[side], release)
		foot_support[side] = false
		hand_gripping[side] = false
		if frame.recovery_phase == &"climbing":
			var first: bool = (side == "Left") == (push.x > 0.0)
			var plant := smoothstep(0.20 if first else 0.43, 0.57 if first else 0.80, p)
			var foot := _stance_foot(side, stance_side)
			var water_foot: Vector3 = _recovery_foot_entry.get(side, foot + edge + push * 0.12 - Vector3.UP * 1.02)
			foot_targets[side] = water_foot.lerp(foot, plant)
			# A small deck-clearance arc leaves room for the knee under the torso.
			foot_targets[side].y += sin(plant * PI) * 0.08
			foot_support[side] = plant >= 1.0
			var hold := Vector3(edge.x * 0.78, 0.13, 0.24 if side == "Left" else 0.65)
			if absf(edge.x) < 0.20:
				hold.x = side_sign * 0.20
				hold.z = edge.z * 0.75
			var pickup := smoothstep(0.60 if first else 0.76, 0.81 if first else 0.96, p)
			var boom := rail_target(side, stance_side)
			var reach := smoothstep(0.0, 0.18, p)
			var hand_target: Vector3 = (_recovery_hand_entry.get(side, hold) as Vector3).lerp(hold, reach).lerp(boom, pickup)
			hand_target += push * sin(pickup * PI) * 0.16
			hand_targets[side] = hand_target
			# A deck handhold is also a constrained contact, and `hand_holds` names it.
			hand_gripping[side] = (pickup <= 0.0 and reach >= 1.0) or pickup >= 1.0
			hand_rails[side] = stance_side
			hand_holds[side] = "deck" if pickup <= 0.0 else ("boom" if pickup >= 1.0 else "free")
	_settle_free_hands(true)
	_fit_sailing_stance(frame)


func _board_edge_offset(direction: Vector3) -> Vector3:
	if direction.length_squared() < 0.001:
		return Vector3.RIGHT * 0.70
	var flat_direction := Vector3(direction.x, 0.0, direction.z).normalized()
	var ellipse_term := (
		pow(flat_direction.x / 0.70, 2.0)
		+ pow(flat_direction.z / 1.65, 2.0)
	)
	return flat_direction / sqrt(maxf(ellipse_term, 0.001))


# Rebuilds a unit-scale basis from Euler angles, as Node3D rotation does.
static func _with_euler(transform: Transform3D, euler: Vector3) -> Transform3D:
	return Transform3D(Basis.from_euler(euler), transform.origin)
