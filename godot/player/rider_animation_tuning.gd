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

func offset_degrees(pose: String, role: String) -> Vector3:
	return pose_offsets.get(pose, {}).get(role, Vector3.ZERO)

func offset_radians(pose: String, role: String) -> Vector3:
	return offset_degrees(pose, role) * (PI / 180.0)

func set_offset(pose: String, role: String, degrees: Vector3) -> void:
	if not pose_offsets.has(pose):
		pose_offsets[pose] = {}
	pose_offsets[pose][role] = degrees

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
	return true
