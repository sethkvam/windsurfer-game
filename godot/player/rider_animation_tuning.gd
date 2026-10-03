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
## Board-rig box (metres) a target may occupy; well beyond any limb's reach.
const TARGET_MIN := Vector3(-2.0, -1.0, -2.5)
const TARGET_MAX := Vector3(2.0, 3.5, 2.5)

@export var trick_response := 12.0
@export var trick_arm_scale := 1.0
@export var trick_leg_scale := 1.0
@export var trick_body_scale := 1.0
@export var step_seconds := 0.28
@export var step_height := 0.14
@export var recovery_arc := 1.0
@export var swim_frequency := 0.82
@export var recovery_response := 12.0
## Additive XYZ Euler angles in degrees, keyed by pose and limb role.
@export var pose_offsets: Dictionary = {}
## Board-rig positions in metres, keyed by pose and `TARGETS` end point. A set
## target bends that limb toward the point and overrides its rotation offset.
@export var limb_targets: Dictionary = {}

func offset_degrees(pose: String, role: String) -> Vector3:
	return pose_offsets.get(pose, {}).get(role, Vector3.ZERO)

func offset_radians(pose: String, role: String) -> Vector3:
	return offset_degrees(pose, role) * (PI / 180.0)

func set_offset(pose: String, role: String, degrees: Vector3) -> void:
	if not pose_offsets.has(pose):
		pose_offsets[pose] = {}
	pose_offsets[pose][role] = degrees

func has_target(pose: String, end: String) -> bool:
	return limb_targets.get(pose, {}).has(end)

func target(pose: String, end: String) -> Vector3:
	return limb_targets.get(pose, {}).get(end, Vector3.ZERO)

func set_target(pose: String, end: String, position: Vector3) -> void:
	if not limb_targets.has(pose):
		limb_targets[pose] = {}
	limb_targets[pose][end] = position.clamp(TARGET_MIN, TARGET_MAX)

func clear_target(pose: String, end: String) -> void:
	if limb_targets.has(pose):
		limb_targets[pose].erase(end)
		if limb_targets[pose].is_empty():
			limb_targets.erase(pose)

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
	return true
