class_name RiderAnimationTuning
extends Resource

## Shared by the game and Animation Lab. Defaults preserve the shipped motion.
## These tune the stance solution, so exported changes also need physics checks.
const DEFAULT_PATH := "res://player/rider_animation_defaults.tres"
const CONTROLS := {
	"trick_response": ["Torso response", 4.0, 24.0, 0.5],
	"trick_arm_scale": ["Arm expression", 0.5, 1.5, 0.05],
	"trick_leg_scale": ["Leg expression", 0.5, 1.5, 0.05],
	"trick_body_scale": ["Body expression", 0.5, 1.5, 0.05],
	"step_seconds": ["Step duration (s)", 0.18, 0.55, 0.01],
	"step_height": ["Step lift (m)", 0.06, 0.22, 0.01],
	"recovery_arc": ["Catapult arc (m)", 0.5, 1.5, 0.05],
	"swim_frequency": ["Swim cadence (Hz)", 0.4, 1.3, 0.02],
	"recovery_response": ["Recovery blend", 6.0, 20.0, 0.5],
}
const POSES := ["Airborne", "Sail Grab", "Fin Reach", "Rig Transfer", "Storm Orbit", "Grind"]
const ROLES := ["body", "left_arm", "right_arm", "left_leg", "right_leg"]
## Hand/foot targets replace a limb's rotation with a reach toward a point.
const TARGETS := {"left_hand": "left_arm", "right_hand": "right_arm", "left_foot": "left_leg", "right_foot": "right_leg"}
## Board-rig box (metres) a target may occupy, well beyond any limb's reach.
const TARGET_MIN := Vector3(-2.0, -1.0, -2.5)
const TARGET_MAX := Vector3(2.0, 3.5, 2.5)
## A pose's entry and release can each follow one of Godot's Tween curves over
## a set time. Gameplay still decides when a pose starts and ends.
const PHASES := ["entry", "release"]
const PHASE_SECONDS := [0.04, 1.0]
const TRANSITIONS := ["Linear", "Sine", "Quint", "Quart", "Quad", "Expo", "Elastic", "Cubic", "Circ", "Bounce", "Back", "Spring"]
const EASES := ["In", "Out", "In-out", "Out-in"]

## Exponential blend rate for torso trick pose transitions.
@export var trick_response := 12.0
## Multiplier on authored arm rotations during tricks.
@export var trick_arm_scale := 1.0
## Multiplier on authored leg rotations during tricks.
@export var trick_leg_scale := 1.0
## Multiplier on authored body rotations during tricks.
@export var trick_body_scale := 1.0
## Duration in seconds of each deck footstep during a change of sides.
@export var step_seconds := 0.28
## Peak vertical lift in metres for each deck footstep.
@export var step_height := 0.14
## Scale factor for the catapult arc height during recovery.
@export var recovery_arc := 1.0
## Treading-water swim cadence in hertz during recovery.
@export var swim_frequency := 0.82
## Exponential blend rate for recovery pose transitions.
@export var recovery_response := 12.0
## Additive XYZ Euler angles in degrees, keyed by pose and limb role.
@export var pose_offsets: Dictionary = {}
## Board-rig positions in metres, keyed by pose and `TARGETS` end point. A set
## target bends that limb toward the point and overrides its rotation offset.
@export var limb_targets: Dictionary = {}
## Keyed by pose, then `PHASES`: {"seconds", "transition": Tween.TransitionType,
## "ease": Tween.EaseType}. Without one the torso follows `trick_response` and
## the limbs ease over the rider presentation's default blend.
@export var pose_phases: Dictionary = {}

## Returns the additive Euler offset in degrees for `pose` and `role`, or zero.
func offset_degrees(pose: String, role: String) -> Vector3:
	return pose_offsets.get(pose, {}).get(role, Vector3.ZERO)

## Returns the additive Euler offset in radians for `pose` and `role`, or zero.
func offset_radians(pose: String, role: String) -> Vector3:
	return offset_degrees(pose, role) * (PI / 180.0)

## Sets the additive Euler offset in degrees for `pose` and `role`.
func set_offset(pose: String, role: String, degrees: Vector3) -> void:
	if not pose_offsets.has(pose):
		pose_offsets[pose] = {}
	pose_offsets[pose][role] = degrees

## Returns whether `pose` defines an explicit board-rig reach target for `end`.
func has_target(pose: String, end: String) -> bool:
	return limb_targets.get(pose, {}).has(end)

## Returns the board-rig reach target for `pose` and `end`, or zero if unset.
func target(pose: String, end: String) -> Vector3:
	return limb_targets.get(pose, {}).get(end, Vector3.ZERO)

## Sets the clamped board-rig reach target in metres for `pose` and `end`.
func set_target(pose: String, end: String, position: Vector3) -> void:
	if not limb_targets.has(pose):
		limb_targets[pose] = {}
	limb_targets[pose][end] = position.clamp(TARGET_MIN, TARGET_MAX)

## Removes any reach target stored for `pose` and `end`.
func clear_target(pose: String, end: String) -> void:
	if limb_targets.has(pose):
		limb_targets[pose].erase(end)
		if limb_targets[pose].is_empty():
			limb_targets.erase(pose)

## Returns the transition shaping dictionary for `pose` and phase `name`, or empty.
func phase(pose: String, name: String) -> Dictionary:
	return pose_phases.get(pose, {}).get(name, {})

## Sets the Tween transition curve and clamped duration for `pose` and phase `name`.
func set_phase(pose: String, name: String, seconds: float, transition: int, easing: int) -> void:
	if not pose_phases.has(pose):
		pose_phases[pose] = {}
	pose_phases[pose][name] = {"seconds": clampf(seconds, PHASE_SECONDS[0], PHASE_SECONDS[1]), "transition": transition, "ease": easing}

## Removes any transition shaping stored for `pose` and phase `name`.
func clear_phase(pose: String, name: String) -> void:
	if pose_phases.has(pose):
		pose_phases[pose].erase(name)
		if pose_phases[pose].is_empty():
			pose_phases.erase(pose)

## Returns the transition shaping for switching between trick poses (empty string
## represents sailing). Leaving a pose uses its release curve, otherwise the
## entered pose's entry curve, or an empty dictionary for the default blend.
func transition_shape(from_pose: String, to_pose: String) -> Dictionary:
	var release := phase(from_pose, "release")
	return release if not release.is_empty() else phase(to_pose, "entry")

## Evaluates a transition shape from 0 to 1 over its duration (Back and Elastic
## may overshoot along the way).
static func shape_weight(shape: Dictionary, elapsed: float) -> float:
	var seconds: float = shape.seconds
	if elapsed >= seconds:
		return 1.0
	return Tween.interpolate_value(0.0, 1.0, maxf(elapsed, 0.0), seconds, shape.transition, shape.ease)

## Returns whether all scalar controls, pose offsets, limb targets, and phase
## definitions are finite and within their allowed bounds.
func is_valid() -> bool:
	for key in CONTROLS:
		var value: float = get(key)
		if not is_finite(value) or value < CONTROLS[key][1] or value > CONTROLS[key][2]:
			return false
	for pose in pose_offsets:
		if pose not in POSES or not pose_offsets[pose] is Dictionary:
			return false
		for role in pose_offsets[pose]:
			var value: Variant = pose_offsets[pose][role]
			if role not in ROLES or not value is Vector3 or not value.is_finite():
				return false
			if maxf(absf(value.x), maxf(absf(value.y), absf(value.z))) > 90.0:
				return false
	for pose in limb_targets:
		if pose not in POSES or not limb_targets[pose] is Dictionary:
			return false
		for end in limb_targets[pose]:
			var value: Variant = limb_targets[pose][end]
			if end not in TARGETS or not value is Vector3 or not value.is_finite():
				return false
			if value != value.clamp(TARGET_MIN, TARGET_MAX):
				return false
	for pose in pose_phases:
		if pose not in POSES or not pose_phases[pose] is Dictionary:
			return false
		for name in pose_phases[pose]:
			var shape: Variant = pose_phases[pose][name]
			if name not in PHASES or not shape is Dictionary or shape.size() != 3:
				return false
			var seconds: Variant = shape.get("seconds")
			var transition: Variant = shape.get("transition")
			var easing: Variant = shape.get("ease")
			if not seconds is float or not is_finite(seconds) or seconds < PHASE_SECONDS[0] or seconds > PHASE_SECONDS[1]:
				return false
			if not transition is int or transition < 0 or transition >= TRANSITIONS.size() or not easing is int or easing < 0 or easing >= EASES.size():
				return false
	return true
