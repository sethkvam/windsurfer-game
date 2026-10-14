class_name RiderPresentation
extends Node3D

## Displays one rider. `RiderStance` decides the torso pose, contacts and the
## accepted sail rig; this node places the authored meshes on that solution,
## bends elbows and knees, and drives the sail, windsock and trick visuals.
## A standalone presentation owns its stance and advances it itself; a
## `WindSurfer` binds the stance its `RiderSim` already advanced this tick.
const MastWindsockScript := preload("res://player/mast_windsock.gd")
const SailSurfaceMaterialScript := preload("res://player/sail_surface_material.gd")
const RigBodyContact := preload("res://physics/rig_body_contact.gd")
const RiderStanceScript := preload("res://physics/rider_stance.gd")
const RiderSilhouetteScript := preload("res://player/rider_silhouette.gd")
const RiderSecondaryMotionScript := preload("res://player/rider_secondary_motion.gd")
const HERO_ASSET_PATH := "res://assets/models/windsurfer_hero.glb"

const Frame := RiderStanceScript.Frame

var stance: RiderStanceScript = RiderStanceScript.new()
var rig_contact: RigBodyContact:
	get: return stance.rig_contact
	set(value): stance.rig_contact = value
var _owns_stance := true
var _hero_asset_path: String
var _sail_pivot: Node3D
var _sail_base_position := Vector3.ZERO
var _mast_windsock: MastWindsockScript
var _harness_lines: HarnessLines
var _rider_rig: Node3D
const FIRST_PERSON_HIDDEN_LAYER := 1 << 19
var _eye_anchor: MeshInstance3D
var _sail_surface_material: ShaderMaterial
var _sail_canopy: MeshInstance3D
## The rider's outline through waves and the sail; see update_silhouette().
var silhouette: RiderSilhouette
## Springs on the body, torso, breath and free hands (skinned rider only).
var secondary: RiderSecondaryMotion = RiderSecondaryMotionScript.new()
## Maps the stance's contacts into the rig after the secondary body offset,
## so feet and gripping hands stay where the stance put them.
var _contact_fix := Transform3D.IDENTITY
## Per side: [position, rate] of the shown hand, in the rig parent's space.
var _hand_springs: Dictionary = {}
const FREE_HAND_OMEGA := 14.0
const FREE_HAND_DAMPING := 0.55
## Spine bones the torso spring and breath turn, and the neck that steadies
## the head against them.
var _spine_bones: Array[int] = []
var _neck_bone := -1
## Rigged sail area shown; see set_sail_area().
var sail_area_m2 := GameConfig.SAIL_AREA_M2
var _sail_part_base_transforms: Dictionary = {}
## Board shown; see set_board_type().
var board_type := BoardTypes.DEFAULT_BOARD
var _board_part_base_transforms: Dictionary = {}
## The fin's root under the hull, which a bigger or smaller fin grows from.
const FIN_ROOT := Vector3(0.0, -0.09, 0.96)
var _foil_assembly: Node3D
var _mast_top_base := 4.30
var _visual_wind_pressure := 0.0
var _visual_gust_strength := 0.0
var _uses_authored_visuals := false
var _rider_base_position := Vector3.ZERO
var _rider_base_rotation := Vector3.ZERO
var _rider_base_scale := Vector3.ONE
var _rider_pose_parts: Dictionary = {}
var _rider_part_base_transforms: Dictionary = {}
var _rider_part_base_rig_transforms: Dictionary = {}
var _rider_role_anchors: Dictionary = {}
var _visual_snap_yaw_offset := 0.0
var _sailing_joints: Dictionary = {}
var _sailing_parts: Dictionary = {}
var _sailing_grips: Dictionary = {}
var _joint_bends: Dictionary = {}
var _joint_offsets: Dictionary = {}
var _joint_points: Dictionary = {}
var _pose_delta := 1.0 / 60.0
## Skinned rider: segment proxies (RiderLeftThigh, ...) place the skeleton's limbs.
var _skeleton: Skeleton3D
var _skeleton_limbs: Array[Dictionary] = []
## Elbow/knee bend directions the contact solve chose this tick, in rider space.
var _solved_bends: Dictionary = {}
## Trick limb poses ease from and back to the sailing contacts over this time,
## unless the tuning shapes that pose's entry or release.
const LIMB_BLEND_SECONDS := 0.22
## Furthest the collarbone swings a shoulder toward an out-of-reach hand.
const CLAVICLE_REACH_RAD := deg_to_rad(32.0)
var _limb_blend := 1.0
var _limb_pose := ""
## The tuning's entry/release shape for the current blend (empty: default) and
## time since that blend began.
var _limb_shape: Dictionary = {}
var _limb_elapsed := 0.0


## Empty or unavailable assets select the same procedural fallback used at runtime.
func _init(hero_asset_path: String = HERO_ASSET_PATH) -> void:
	_hero_asset_path = hero_asset_path


func _ready() -> void:
	if not _try_build_authored_rig():
		_build_procedural_rig()
	_build_mast_windsock()
	_harness_lines = HarnessLines.new()
	add_child(_harness_lines)
	if _sail_pivot != null:
		_sail_base_position = _sail_pivot.position
		_sail_part_base_transforms = sail_part_transforms(_sail_pivot)
	_board_part_base_transforms = board_part_transforms(self)
	if _rider_rig != null:
		_rider_base_position = _rider_rig.position
		_rider_base_rotation = _rider_rig.rotation
		_rider_base_scale = _rider_rig.scale
		_cache_rider_part_transforms()
		_cache_sailing_joints()
		_bind_skeleton()
		# Keep the body and rig visible, while the local first-person camera
		# excludes the inside of the rider's head. Other cameras retain it.
		for part_name in ["RiderHead", "RiderHeadHair", "RiderHeadEyewear", "RiderHelmet", "RiderNeck"]:
			var part := _rider_rig.find_child(part_name, true, false) as MeshInstance3D
			if part != null:
				part.layers = FIRST_PERSON_HIDDEN_LAYER
				if part_name == "RiderHead":
					_eye_anchor = part
	var settings := get_node_or_null("/root/GameSettings")
	if settings != null and not settings.settings_changed.is_connected(_on_visual_settings_changed):
		settings.settings_changed.connect(_on_visual_settings_changed)
	if settings != null:
		secondary.reduced_motion = bool(settings.reduced_motion)


## Display a stance another owner advances (the rider simulation).
func bind_stance(value: RiderStanceScript) -> void:
	stance = value
	_owns_stance = false


## A landing, activity exit or wipeout clears trick offsets without snapping the sail.
func clear_trick_pose(heel_angle: float, preserve_rider_pose := false) -> void:
	if _owns_stance:
		stance.clear_trick_pose(preserve_rider_pose)
	_visual_snap_yaw_offset = 0.0
	position = Vector3.ZERO
	rotation = Vector3(0.0, 0.0, heel_angle)
	if not preserve_rider_pose:
		_show_rig()
		_restore_rider_part_transforms()
	# The skin keeps its trick pose; the next tick eases it into the stance.


## Explicit respawn/reset settles the sail; ordinary recovery keeps its pose.
func reset_pose(heel_angle: float, sail_rotation_angle: float) -> void:
	if _owns_stance:
		stance.reset(sail_rotation_angle)
	_joint_bends.clear()
	_joint_offsets.clear()
	_joint_points.clear()
	for side in ["left", "right"]:
		for suffix in ["_hand_world", "_foot_world", "_hand_gripping", "_foot_support", "_hand_hold"]:
			if has_meta(side + suffix):
				remove_meta(side + suffix)
	_visual_snap_yaw_offset = 0.0
	position = Vector3.ZERO
	rotation = Vector3(0.0, 0.0, heel_angle)
	_show_rig()
	_restore_rider_part_transforms()
	_limb_blend = 1.0
	_limb_pose = ""
	_limb_shape = {}
	secondary.reset()
	_hand_springs.clear()
	_sync_skeleton()


## Keep visible continuity when the physical board snaps onto a grind rail.
func smooth_snap(local_offset: Vector3, yaw_offset: float) -> void:
	if _owns_stance:
		stance.restore_limbs()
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


func supported_feet() -> int:
	return stance.supported_feet()

func uses_authored_visuals() -> bool:
	return _uses_authored_visuals

## World-space eye follows the authored rider pose; it never drives gameplay.
func eye_position() -> Vector3:
	if is_instance_valid(_eye_anchor):
		return _eye_anchor.to_global(_eye_anchor.get_aabb().get_center())
	return to_global(Vector3(0.0, 1.85, 0.35))


func get_sail_surface_material() -> ShaderMaterial:
	return _sail_surface_material


## Shows a rigged sail of this area. The canopy, battens, luff sleeve and mast
## scale about the mast foot by the sail's linear size; the booms and their
## grips stay put, so the hands and stance are unchanged.
func set_sail_area(area_m2: float) -> void:
	sail_area_m2 = area_m2
	var linear := scale_sail_parts(_sail_part_base_transforms, area_m2)
	if _mast_windsock != null:
		_mast_windsock.position.y = _mast_top_base * linear + 0.16


## The parts of a sail rig that set_sail_area() scales, mapped to their rigged
## transforms. A remote rider's plain hero rig uses this with scale_sail_parts().
static func sail_part_transforms(sail_rig: Node3D) -> Dictionary:
	var parts := {}
	for part in sail_rig.get_children():
		if part is MeshInstance3D and (part.name.begins_with("Sail") or part.name == "Mast"):
			parts[part] = (part as Node3D).transform
	return parts


## Scales the parts from sail_part_transforms() to show a sail of this area and
## returns the linear scale.
static func scale_sail_parts(parts: Dictionary, area_m2: float) -> float:
	var linear := sqrt(maxf(area_m2, 0.1) / GameConfig.SAIL_AREA_M2)
	for part: Node3D in parts:
		var vertical_only := part.name.contains("Mast") or part.name.contains("Luff")
		var scale_basis := Basis.from_scale(Vector3(1.0, linear, 1.0 if vertical_only else linear))
		part.transform = Transform3D(scale_basis, Vector3.ZERO) * (parts[part] as Transform3D)
	return linear


## Shows one of BoardTypes.BOARDS: the hull stretches to the board's length
## and width (its deck height, and so the rider's feet, stay put) and the fin
## grows or shrinks from its root.
func set_board_type(board: int) -> void:
	board_type = clampi(board, 0, BoardTypes.BOARDS.size() - 1)
	shape_board_parts(_board_part_base_transforms, board_type)
	var foil := bool(BoardTypes.spec(board_type).get("foil", false))
	if foil and _foil_assembly == null:
		_foil_assembly = make_foil_assembly()
		add_child(_foil_assembly)
	if _foil_assembly != null:
		_foil_assembly.visible = foil


## The hull and fin nodes under `root` that set_board_type() shapes, mapped to
## their authored transforms: the authored BoardRig or the procedural Board,
## and the fin.
static func board_part_transforms(root: Node) -> Dictionary:
	var parts := {}
	for part_name in ["BoardRig", "BoardFin"]:
		var part := root.find_child(part_name, true, false) as Node3D
		if part != null:
			parts[part] = part.transform
	if parts.is_empty():
		var procedural := root.find_child("Board", true, false) as Node3D
		if procedural != null:
			parts[procedural] = procedural.transform
	return parts


static func shape_board_parts(parts: Dictionary, board: int) -> void:
	var spec := BoardTypes.spec(board)
	for part: Node3D in parts:
		var base := parts[part] as Transform3D
		if part.name == "BoardFin":
			var fin := float(spec.fin)
			# A foil board's mast stands where the fin would.
			part.visible = fin > 0.0
			if fin > 0.0:
				var grow := Basis.from_scale(Vector3(1.0, fin, fin))
				part.transform = Transform3D(grow, FIN_ROOT - grow * FIN_ROOT) * base
		else:
			part.transform = Transform3D(Basis.from_scale(Vector3(float(spec.width), 1.0, float(spec.length))), Vector3.ZERO) * base


## The hydrofoil under a foil board, in board-rig space: a carbon mast down
## from the hull's foil box, the fuselage, the front wing and the tail wing,
## with a bright leading edge so the wing reads through the water.
static func make_foil_assembly() -> Node3D:
	var assembly := Node3D.new()
	assembly.name = "FoilAssembly"
	var carbon := StandardMaterial3D.new()
	carbon.albedo_color = Color("1b2027")
	carbon.metallic = 0.25
	carbon.roughness = 0.35
	var edge := StandardMaterial3D.new()
	edge.albedo_color = Color("3fe0ff")
	edge.emission_enabled = true
	edge.emission = Color("3fe0ff") * 0.25
	var parts := [
		# name, size, position, material
		["FoilMast", Vector3(0.022, 0.86, 0.13), Vector3(0.0, -0.58, 0.62), carbon],
		["FoilFuselage", Vector3(0.036, 0.036, 0.78), Vector3(0.0, -1.02, 0.56), carbon],
		["FoilFrontWing", Vector3(0.86, 0.016, 0.17), Vector3(0.0, -1.04, 0.24), carbon],
		["FoilLeadingEdge", Vector3(0.84, 0.018, 0.022), Vector3(0.0, -1.04, 0.15), edge],
		["FoilTailWing", Vector3(0.36, 0.012, 0.08), Vector3(0.0, -1.02, 0.92), carbon],
	]
	for part in parts:
		var mesh := BoxMesh.new()
		mesh.size = part[1]
		var instance := MeshInstance3D.new()
		instance.name = part[0]
		instance.mesh = mesh
		instance.position = part[2]
		instance.material_override = part[3]
		assembly.add_child(instance)
	# A gentle arc in the front wing's tips.
	for side in [-1.0, 1.0]:
		var tip_mesh := BoxMesh.new()
		tip_mesh.size = Vector3(0.12, 0.014, 0.12)
		var tip := MeshInstance3D.new()
		tip.name = "FoilWingTip" + ("Left" if side < 0.0 else "Right")
		tip.mesh = tip_mesh
		tip.material_override = carbon
		tip.position = Vector3(side * 0.47, -1.02, 0.25)
		tip.rotation.z = side * deg_to_rad(18.0)
		assembly.add_child(tip)
	return assembly


## Sail and rider rig transforms relative to this node, for ghost recording.
func sail_rig_transform() -> Transform3D:
	return _sail_pivot.transform if _sail_pivot != null else Transform3D.IDENTITY

func rider_rig_transform() -> Transform3D:
	return _rider_rig.transform if _rider_rig != null else Transform3D.IDENTITY


## Authoring tools can freeze fabric at a playhead. Negative restores wall time.
func set_preview_time(seconds: float) -> void:
	if _sail_surface_material != null:
		_sail_surface_material.set_shader_parameter("preview_time", seconds)
	if _mast_windsock != null:
		_mast_windsock.set_preview_time(seconds)


## Restart a standalone authoring replay without rebuilding meshes or shaders.
## A presentation bound to a live simulation must keep its owner's stance.
func restart_preview(tuning: RiderStanceScript.AnimationTuning) -> void:
	assert(_owns_stance, "Preview reset requires a standalone presentation")
	stance = RiderStanceScript.new()
	stance.animation_tuning = tuning
	_visual_wind_pressure = 0.0
	_visual_gust_strength = 0.0
	reset_pose(0.0, 0.0)
	if _mast_windsock != null:
		_mast_windsock.reset_preview()


func advance(frame: Frame, delta: float) -> void:
	if _owns_stance:
		stance.advance(frame, delta)
	_pose_delta = maxf(delta, 0.0)
	_solved_bends.clear()
	# Sailing contacts, or the trick pose the limbs show (a grab changes it mid-air).
	var limb_pose := stance.active_pose if stance.limbs_rotated else ""
	if limb_pose != _limb_pose:
		_limb_shape = stance.animation_tuning.transition_shape(_limb_pose, limb_pose)
		_limb_pose = limb_pose
		_limb_blend = 0.0
		_limb_elapsed = 0.0
		for limb in _skeleton_limbs:
			limb.from_end = limb.shown_end
			limb.from_bend = limb.shown_bend
	_limb_blend = minf(1.0, _limb_blend + _pose_delta / LIMB_BLEND_SECONDS)
	_limb_elapsed += _pose_delta
	_apply_trick_visual_pose(delta, frame)
	if _skeleton != null:
		var board := get_parent() as Node3D
		secondary.step(board.global_transform if board != null and board.is_inside_tree() else Transform3D.IDENTITY, frame, delta)
	_show_rig()
	# The lines meet the shown body, which secondary motion sways off the stance.
	var shown_rider := _rider_rig.transform if _rider_rig != null else stance.rider
	_harness_lines.update_lines(stance.sail, shown_rider, float(stance.hand_rails.get("Left", stance.stance_side)), frame.harness_load)
	if _mast_windsock != null:
		# A moving masthead feels apparent wind, just like the loaded sail.
		_mast_windsock.update_from_wind(frame.apparent_wind, frame.gust_factor, delta)
	if stance.limbs_rotated or frame.trick_active:
		# Tricks place the hands; free-hand springs start afresh after.
		_hand_springs.clear()
	if stance.limbs_rotated:
		_apply_rider_limb_pose(stance.limb_rotations[&"left_arm"], stance.limb_rotations[&"right_arm"], stance.limb_rotations[&"left_leg"], stance.limb_rotations[&"right_leg"])
		_reach_trick_limbs()
	else:
		_restore_rider_part_transforms()
		if not frame.trick_active:
			_pose_sailing_limbs(frame)
	# The last resolved hands stay attached to the board while limbs are not
	# posed (tricks), exactly as the stance keeps them.
	for side in ["Left", "Right"]:
		if stance.hand_positions.has(side):
			set_meta(side.to_lower() + "_hand_world", to_global(stance.hand_positions[side]))
	_sync_skeleton()
	if _sail_surface_material != null:
		var force_pressure := frame.sail_force_n / 1150.0
		var target_pressure := clampf(force_pressure, 0.0, 1.0)
		var local_force := _sail_pivot.global_basis.inverse() * frame.sail_force_world
		_sail_surface_material.set_shader_parameter("camber_side", -1.0 if local_force.x < 0.0 else 1.0)
		_sail_surface_material.set_shader_parameter("airflow_strength", clampf(frame.apparent_wind.length() / 18.0, 0.0, 1.0))
		_visual_wind_pressure = lerpf(_visual_wind_pressure, target_pressure, 1.0 - exp(-4.8 * delta))
		_visual_gust_strength = lerpf(_visual_gust_strength, frame.gust_factor, 1.0 - exp(-7.2 * delta))
		# Each pumping pull snaps the canopy taut for a moment.
		var sheet_tension := minf(1.0, frame.sheet_tension + frame.pump_stroke * 0.35)
		SailSurfaceMaterialScript.update_state(
			_sail_surface_material,
			_visual_wind_pressure,
			_visual_gust_strength,
			sheet_tension
		)

## Places the rider and sail rigs on the stance solution. The procedural
## fallback keeps its own rest offsets around the same motion.
func _show_rig() -> void:
	if _sail_pivot != null:
		var sail := stance.sail
		sail.origin += _sail_base_position - RiderStanceScript.SAIL_BASE.origin
		_sail_pivot.transform = sail
	if _rider_rig != null:
		var rider := stance.rider
		rider.origin += _rider_base_position - RiderStanceScript.RIDER_BASE.origin
		# Secondary motion moves the body about the feet; the contacts stay
		# put, so the limbs re-bend to reach them (_contact_fix).
		var offset := _secondary_offset(rider)
		_rider_rig.transform = offset * rider
		_rider_rig.scale = _rider_base_scale
		_contact_fix = rider.affine_inverse() * offset.affine_inverse() * rider

## The body offset in the rider rig's parent space, rolled about the
## midpoint of the planted feet.
func _secondary_offset(rider: Transform3D) -> Transform3D:
	if _skeleton == null or (secondary.weight <= 0.0 and secondary.heave_weight <= 0.0):
		return Transform3D.IDENTITY
	var feet := Vector3.ZERO
	if stance.planted_feet.has("Left") and stance.planted_feet.has("Right"):
		feet = (stance.planted_feet["Left"] + stance.planted_feet["Right"]) * 0.5
	var parent := _rider_rig.get_parent() as Node3D
	# The springs work in the board's axes; the rig's parent may sit under
	# the presentation with its own transform.
	var board_from_parent := global_transform.affine_inverse() * parent.global_transform if parent != null and is_inside_tree() else Transform3D.IDENTITY
	var pivot := board_from_parent * (rider * feet)
	# Lean only as far as the arms allow: a gripping hand must still reach its
	# boom grip from the moved shoulder.
	for scale in [1.0, 0.66, 0.33]:
		var offset: Transform3D = board_from_parent.affine_inverse() * secondary.body_offset(pivot, scale) * board_from_parent
		if _grips_within_reach(rider.affine_inverse() * offset.affine_inverse() * rider):
			return offset
	return Transform3D.IDENTITY

func _grips_within_reach(contact_fix: Transform3D) -> bool:
	if _sailing_joints.size() != 12:
		return true
	for side in ["Left", "Right"]:
		if not stance.posed_gripping.get(side, false) or not stance.posed_hands.has(side):
			continue
		var shoulder: Vector3 = _sailing_joints[side + "Shoulder"]
		var reach: float = shoulder.distance_to(_sailing_joints[side + "Elbow"]) + (_sailing_joints[side + "Elbow"] as Vector3).distance_to(_sailing_joints[side + "Hand"]) - 0.002
		var hand: Vector3 = stance.posed_hands[side]
		if shoulder.distance_to(contact_fix * hand) > maxf(reach, shoulder.distance_to(hand)):
			return false
	return true

func _cache_sailing_joints() -> void:
	for rail in ["Port", "Starboard"]:
		for grip in ["Front", "Back"]:
			_sailing_grips[rail + grip] = _sail_pivot.find_child("Boom" + rail + grip + "Target", true, false)
	for side in ["Left", "Right"]:
		for joint in ["Foot", "Knee", "Hip", "Shoulder", "Elbow", "Hand"]:
			var anchor := _rider_rig.find_child("Pose" + side + joint, true, false) as Node3D
			if anchor != null:
				_sailing_joints[side + joint] = _rider_rig.to_local(anchor.global_position)
		for segment in ["Shin", "Thigh", "UpperArm", "Forearm", "Hand", "Foot"]:
			var part := _rider_rig.find_child("Rider" + side + segment, true, false) as Node3D
			if part != null:
				_sailing_parts[side + segment] = part

## World position of a boom grip on the given rail side.
func _rail_target(side: String, rail: float) -> Vector3:
	return to_global(stance.rail_target(side, rail))

func _grip_target(side: String, _frame: Frame = null) -> Vector3:
	return to_global(stance.grip_target(side))

## Bends elbows and knees between the torso and the contacts the stance
## resolved this tick, then publishes the contacts for playtest assertions.
func _pose_sailing_limbs(frame: Frame) -> void:
	if _sailing_joints.size() != 12:
		_fallback_limb_pose(frame)
		return
	# Knees bend over the toes, which point across the deck toward the sail and
	# turn with the deck stance rather than the torso.
	var toes := _contact_fix.basis * stance.rider.basis.inverse() * (Basis(Vector3.UP, -stance.stance_side * RiderStanceScript.STANCE_FOOT_YAW) * Vector3.FORWARD)
	for side in ["Left", "Right"]:
		if not stance.planted_feet.has(side) or not stance.posed_hands.has(side):
			continue
		var foot: Vector3 = _sailing_joints[side + "Foot"]
		var knee: Vector3 = _sailing_joints[side + "Knee"]
		var hip: Vector3 = _sailing_joints[side + "Hip"]
		var planted: Vector3 = _contact_fix * (stance.planted_feet[side] as Vector3)
		var bent_knee := _two_bone_joint(hip, planted, hip.distance_to(knee), knee.distance_to(foot), toes, side + "Knee")
		_pose_segment(side + "Thigh", knee, hip, bent_knee, hip)
		_pose_segment(side + "Shin", foot, knee, planted, bent_knee)
		_pose_endpoint(side + "Foot", foot, planted)
		set_meta(side.to_lower() + "_foot_support", stance.foot_support.get(side, false))
		var shoulder: Vector3 = _sailing_joints[side + "Shoulder"]
		var elbow: Vector3 = _sailing_joints[side + "Elbow"]
		var hand: Vector3 = _sailing_joints[side + "Hand"]
		var hand_target: Vector3 = _contact_fix * (stance.posed_hands[side] as Vector3)
		var shown_hand := _sprung_hand(side, hand_target, bool(stance.posed_gripping.get(side, false)))
		var bent_elbow := _two_bone_joint(shoulder, shown_hand, shoulder.distance_to(elbow), elbow.distance_to(hand), _elbow_pole(side), side + "Elbow")
		_pose_segment(side + "UpperArm", shoulder, elbow, shoulder, bent_elbow)
		_pose_segment(side + "Forearm", elbow, hand, bent_elbow, shown_hand)
		_pose_endpoint(side + "Hand", hand, shown_hand)
		set_meta(side.to_lower() + "_hand_gripping", stance.posed_gripping.get(side, false))
		if stance.hand_holds.has(side):
			set_meta(side.to_lower() + "_hand_hold", stance.hand_holds[side])
		# Expose contact positions for geometry-based playtest assertions.
		set_meta(side.to_lower() + "_foot_world", _rider_rig.to_global(planted))
		set_meta(side.to_lower() + "_hand_world", _rider_rig.to_global(hand_target))

## A free hand follows its target on a spring, so a released hand swings
## through and settles. The spring lets go as the hand nears its next grip,
## so a gripping hand sits exactly on the boom with no pop. Board-space
## springs, so the board's own motion never drags them.
func _sprung_hand(side: String, target: Vector3, gripping: bool) -> Vector3:
	var target_board := _rider_rig.transform * target
	if _skeleton == null or gripping:
		_hand_springs[side] = [target_board, Vector3.ZERO]
		return target
	var state: Array = _hand_springs.get(side, [target_board, Vector3.ZERO])
	var position: Vector3 = state[0]
	var rate: Vector3 = state[1]
	var acceleration := -FREE_HAND_OMEGA * FREE_HAND_OMEGA * (position - target_board) - 2.0 * FREE_HAND_DAMPING * FREE_HAND_OMEGA * rate
	rate += acceleration * _pose_delta
	position += rate * _pose_delta
	_hand_springs[side] = [position, rate]
	var destination: Vector3 = stance.hand_targets.get(side, target)
	var settle := smoothstep(0.02, 0.18, (stance.posed_hands[side] as Vector3).distance_to(destination))
	var lag := (position - target_board).limit_length(0.1) * settle
	var shown := _rider_rig.transform.affine_inverse() * (target_board + lag)
	# Stay within the arm's reach, so the limb never stretches to follow.
	var shoulder: Vector3 = _sailing_joints[side + "Shoulder"]
	var reach: float = shoulder.distance_to(_sailing_joints[side + "Elbow"]) + (_sailing_joints[side + "Elbow"] as Vector3).distance_to(_sailing_joints[side + "Hand"]) - 0.002
	return shoulder + (shown - shoulder).limit_length(maxf(reach, shoulder.distance_to(target)))

## Limbs reaching for a tuned trick target bend at the elbow/knee like sailing
## limbs. The procedural fallback keeps the stance's rigid aim rotation.
func _reach_trick_limbs() -> void:
	if _sailing_joints.size() != 12:
		return
	for role: StringName in stance.limb_endpoints:
		var side := "Left" if String(role).begins_with("left") else "Right"
		var end: Vector3 = stance.limb_endpoints[role]
		if String(role).ends_with("arm"):
			var shoulder: Vector3 = _sailing_joints[side + "Shoulder"]
			var elbow: Vector3 = _sailing_joints[side + "Elbow"]
			var hand: Vector3 = _sailing_joints[side + "Hand"]
			var bent_elbow := _two_bone_joint(shoulder, end, shoulder.distance_to(elbow), elbow.distance_to(hand), _elbow_pole(side), side + "Elbow")
			_pose_segment(side + "UpperArm", shoulder, elbow, shoulder, bent_elbow)
			_pose_segment(side + "Forearm", elbow, hand, bent_elbow, end)
			_pose_endpoint(side + "Hand", hand, end)
		else:
			var hip: Vector3 = _sailing_joints[side + "Hip"]
			var knee: Vector3 = _sailing_joints[side + "Knee"]
			var foot: Vector3 = _sailing_joints[side + "Foot"]
			var bent_knee := _two_bone_joint(hip, end, hip.distance_to(knee), knee.distance_to(foot), Vector3(0.0, 0.0, -1.0), side + "Knee")
			_pose_segment(side + "Thigh", knee, hip, bent_knee, hip)
			_pose_segment(side + "Shin", foot, knee, end, bent_knee)
			_pose_endpoint(side + "Foot", foot, end)

## Elbows hang down and slightly out from the body, as in the authored rest pose.
func _elbow_pole(side: String) -> Vector3:
	return Vector3(-0.55 if side == "Left" else 0.55, -0.83, 0.05)

## Without the authored skeleton, limbs only suggest the stance.
func _fallback_limb_pose(frame: Frame) -> void:
	match frame.recovery_phase:
		&"treading":
			var stroke := sin(frame.recovery_elapsed_seconds * TAU * stance.animation_tuning.swim_frequency)
			_apply_rider_limb_pose(
				Vector3(deg_to_rad(28.0 + stroke * 34.0), 0.0, deg_to_rad(-16.0)),
				Vector3(deg_to_rad(28.0 - stroke * 34.0), 0.0, deg_to_rad(16.0)),
				Vector3(deg_to_rad(-10.0 - stroke * 24.0), 0.0, deg_to_rad(-8.0)),
				Vector3(deg_to_rad(-10.0 + stroke * 24.0), 0.0, deg_to_rad(8.0))
			)
		&"climbing":
			var progress := clampf(frame.recovery_progress, 0.0, 1.0)
			var clamber := sin(progress * PI * 3.0)
			var pose_weight := 1.0 - smoothstep(0.70, 1.0, progress)
			_apply_rider_limb_pose(
				Vector3(deg_to_rad(-58.0 + clamber * 15.0) * pose_weight, 0.0, deg_to_rad(-20.0) * pose_weight),
				Vector3(deg_to_rad(-66.0 - clamber * 15.0) * pose_weight, 0.0, deg_to_rad(20.0) * pose_weight),
				Vector3(deg_to_rad(38.0 - clamber * 22.0) * pose_weight, 0.0, deg_to_rad(-12.0) * pose_weight),
				Vector3(deg_to_rad(38.0 + clamber * 22.0) * pose_weight, 0.0, deg_to_rad(12.0) * pose_weight)
			)
		_:
			# The fallback still communicates a load-dependent crouch and steering.
			_apply_rider_limb_pose(Vector3(0.0, 0.0, frame.steering * 0.12), Vector3(0.0, 0.0, frame.steering * 0.12), Vector3(-absf(frame.steering) * 0.08, 0.0, 0.0), Vector3(-absf(frame.steering) * 0.08, 0.0, 0.0))

func _pose_endpoint(key: String, base: Vector3, target: Vector3) -> void:
	var part := _sailing_parts.get(key) as Node3D
	if part == null:
		return
	var pose: Transform3D = _rider_part_base_rig_transforms[part]
	# Deck contacts cancel root yaw/lean, so soles stay flat on the deck and
	# point across it in the side-on stance whatever the torso is doing.
	if key.ends_with("Foot"):
		var board_basis := global_basis.inverse() * _rider_rig.global_basis
		var stance_yaw := -stance.stance_side * RiderStanceScript.STANCE_FOOT_YAW
		var rotation_basis := board_basis.inverse() * Basis(Vector3.UP, stance_yaw)
		pose = Transform3D(rotation_basis * pose.basis, target + rotation_basis * (pose.origin - base))
	else:
		pose.origin += target - base
	part.global_transform = _rider_rig.global_transform * pose

func _two_bone_joint(start: Vector3, end: Vector3, upper: float, lower: float, pole: Vector3, key: String) -> Vector3:
	var direction := (end - start).normalized()
	var distance := clampf(start.distance_to(end), absf(upper - lower) + 0.001, upper + lower - 0.001)
	var along := (upper * upper - lower * lower + distance * distance) / (2.0 * distance)
	var height := sqrt(maxf(upper * upper - along * along, 0.0))
	var bend := (pole - direction * pole.dot(direction)).normalized()
	if bend.length_squared() < 0.1:
		bend = direction.cross(Vector3.RIGHT).normalized()
	if _joint_bends.has(key):
		var previous: Vector3 = _joint_bends[key]
		var old_direction: Vector3 = (_joint_offsets.get(key, direction) as Vector3).normalized()
		# Rotate the whole bend plane by the shortest change in limb direction.
		# Projection alone can reverse a folded elbow as the wrist passes the
		# shoulder. At an exact reversal retain the existing bend as the axis.
		if old_direction.dot(direction) >= -0.9999:
			previous = Quaternion(old_direction, direction) * previous
		if _joint_points.has(key) and (stance.last_recovery_phase != &"riding" or stance.recovery_contact_blend):
			# The torso also translates and rotates during recovery. Choose the
			# elbow/knee solution closest to its last board-space position, rather
			# than carrying a bend direction in the old torso coordinate system.
			var old_point := _rider_rig.to_local(to_global(_joint_points[key]))
			var radial := old_point - (start + direction * along)
			var projected := radial - direction * radial.dot(direction)
			if projected.length_squared() > 0.000001:
				previous = projected.normalized()
		previous = (previous - direction * previous.dot(direction)).normalized()
		if previous.length_squared() > 0.1:
			# Parallel transport the bend plane across near-folded/straight limbs.
			# A fixed pole alone can flip the elbow through half a circle in one tick.
			var turn := previous.signed_angle_to(bend, direction)
			bend = previous.rotated(direction, clampf(turn, -3.0 * _pose_delta, 3.0 * _pose_delta))
	_joint_bends[key] = bend
	_solved_bends[key] = bend
	_joint_offsets[key] = end - start
	var joint := start + direction * along + bend * height
	_joint_points[key] = to_local(_rider_rig.to_global(joint))
	return joint

## Rigidly aims a segment proxy; the joint solve keeps its length, so it never stretches.
func _pose_segment(key: String, base_start: Vector3, base_end: Vector3, start: Vector3, end: Vector3) -> void:
	var part: Node3D = _sailing_parts[key]
	var pose_basis := Basis(Quaternion((base_end - base_start).normalized(), (end - start).normalized()))
	var mapping := Transform3D(pose_basis, start - pose_basis * base_start)
	part.global_transform = _rider_rig.global_transform * mapping * _rider_part_base_rig_transforms[part]

func _apply_trick_visual_pose(delta: float, frame: Frame) -> void:
	var active := frame.trick_active
	var trick_rotation := frame.trick_rotation if active else Vector3.ZERO
	# Water pitch is physical; the rig must not add a separate decorative bow lift.
	var trim_pitch := frame.water_pitch
	var target_x := trick_rotation.x + (trim_pitch + frame.foil_pitch if not active else 0.0)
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
		"RiderLeftFoot",
		"LeftLeg",
	])
	_cache_rider_pose_part(&"right_leg", [
		"RiderRightThigh",
		"RiderRightShin",
		"RiderRightFoot",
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
	if parts.is_empty():
		return
	if parts[0] is MeshInstance3D:
		_rider_role_anchors[role] = _role_proximal_anchor(parts)
	else:
		# Skinned-rider proxies sit on their bone's proximal joint.
		_rider_role_anchors[role] = (_rider_part_base_rig_transforms[parts[0]] as Transform3D).origin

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

## Skinned rider: each limb is solved on its own bones. The stance's joint
## table differs from the imported bones by several centimetres, so copying
## the segment proxies onto the bones pulled the knees and elbows apart. The
## proxies supply where the hand or foot goes and which way the joint bends.
func _bind_skeleton() -> void:
	_skeleton_limbs.clear()
	var skeletons := _rider_rig.find_children("*", "Skeleton3D", true, false)
	_skeleton = skeletons[0] as Skeleton3D if not skeletons.is_empty() else null
	if _skeleton == null:
		return
	_spine_bones.clear()
	for bone_name in ["spine_02", "spine_03"]:
		var bone := _skeleton.find_bone(bone_name)
		if bone >= 0:
			_spine_bones.append(bone)
	_neck_bone = _skeleton.find_bone("neck_01")
	var rig_from_skeleton := _rider_rig.global_transform.affine_inverse() * _skeleton.global_transform
	for side in ["Left", "Right"]:
		var suffix := "_l" if side == "Left" else "_r"
		for chain in [["thigh", "calf", "foot", "Thigh", "Foot", "Knee"], ["upperarm", "lowerarm", "hand", "UpperArm", "Hand", "Elbow"]]:
			var bones: Array[int] = []
			var rests: Array[Transform3D] = []
			for index in 3:
				var bone := _skeleton.find_bone(chain[index] + suffix)
				bones.append(bone)
				rests.append(rig_from_skeleton * _skeleton.get_bone_global_rest(bone) if bone >= 0 else Transform3D.IDENTITY)
			var upper_proxy := _sailing_parts.get(side + chain[3]) as Node3D
			var end_proxy := _sailing_parts.get(side + chain[4]) as Node3D
			if bones.has(-1) or upper_proxy == null or end_proxy == null or upper_proxy is MeshInstance3D:
				continue
			var root := rests[0].origin
			var joint := rests[1].origin
			var tip := rests[2].origin
			var reach := (tip - root).normalized()
			var rest_bend := ((joint - root) - reach * (joint - root).dot(reach)).normalized()
			var hinge := rest_bend.cross(reach).normalized()
			var leg: bool = chain[0] == "thigh"
			var turn := Basis.IDENTITY
			if leg:
				# The authored feet (and knees) turn out to the sides. Point the toes
				# where the rider faces, so the knees bend forward over them.
				var ball := (rig_from_skeleton * _skeleton.get_bone_global_rest(_skeleton.find_bone("ball" + suffix))).origin
				turn = Basis(Vector3.UP, Vector3(ball.x - tip.x, 0.0, ball.z - tip.z).signed_angle_to(Vector3.FORWARD, Vector3.UP))
			var end_rest: Transform3D = _rider_part_base_rig_transforms[end_proxy]
			# Feet place the ankle. Hands place the joint table's grip point in the
			# palm, beyond the wrist.
			var end_point: Vector3 = tip if leg else _sailing_joints.get(side + "Hand", tip)
			var end_pose := Transform3D(turn * rests[2].basis, end_point)
			var clavicle := -1 if leg else _skeleton.find_bone("clavicle" + suffix)
			_skeleton_limbs.append({
				"end_point": end_point,
				"hand_length": end_point.distance_to(tip),
				"clavicle": clavicle,
				"clavicle_rest": rig_from_skeleton * _skeleton.get_bone_global_rest(clavicle) if clavicle >= 0 else Transform3D.IDENTITY,
				"key": side + chain[5],
				"bones": bones,
				"root": root,
				"upper_length": root.distance_to(joint),
				"lower_length": joint.distance_to(tip),
				"upper_local": _hinge_frame(joint - root, hinge).inverse() * rests[0].basis,
				"lower_local": _hinge_frame(tip - joint, hinge).inverse() * rests[1].basis,
				"hand_local": rests[1].basis.inverse() * rests[2].basis,
				"grip_local": rests[2].basis.inverse() * (end_point - tip),
				"end_rest": rests[2],
				"turn": turn,
				"end_proxy": end_proxy,
				"end_proxy_rest": end_rest,
				"upper_proxy": upper_proxy,
				"upper_proxy_rest": (_rider_part_base_rig_transforms[upper_proxy] as Transform3D).basis,
				# Knees bend forward, elbows down and out, whenever the limb is
				# rotated as a whole rather than reaching for a contact.
				"neutral_bend": Vector3.FORWARD if leg else rest_bend,
				"shown_end": end_pose, "shown_bend": rest_bend,
				"from_end": end_pose, "from_bend": rest_bend,
			})

static func _hinge_frame(direction: Vector3, hinge: Vector3) -> Basis:
	var along := direction.normalized()
	return Basis(along, hinge, along.cross(hinge))

## Two-bone solve on the real bone lengths: a hand or foot out of reach stops
## short instead of stretching the limb. Each joint turns only about its hinge,
## so knees and elbows flex the way the skin was modelled. Entering or leaving
## a trick eases the hand/foot and bend from the pose last shown.
func _sync_skeleton() -> void:
	if _skeleton == null or _skeleton_limbs.is_empty():
		return
	var rig_inverse := _rider_rig.global_transform.affine_inverse()
	var skeleton_from_rig := _skeleton.global_transform.affine_inverse() * _rider_rig.global_transform
	var weight := smoothstep(0.0, 1.0, _limb_blend)
	if not _limb_shape.is_empty():
		weight = RiderStanceScript.AnimationTuning.shape_weight(_limb_shape, _limb_elapsed)
	var torso := _pose_torso(skeleton_from_rig)
	for limb in _skeleton_limbs:
		var end_rest: Transform3D = limb.end_proxy_rest
		var end_proxy := rig_inverse * (limb.end_proxy as Node3D).global_transform
		var end_turn := end_proxy.basis * end_rest.basis.inverse() * (limb.turn as Basis)
		var end_bone: Transform3D = limb.end_rest
		var hand_length: float = limb.hand_length
		var end := Transform3D(end_turn * end_bone.basis, end_proxy * (end_rest.affine_inverse() * (limb.end_point as Vector3)))
		var bend: Vector3
		if _solved_bends.has(limb.key):
			bend = _solved_bends[limb.key]
		else:
			var upper_proxy := rig_inverse * (limb.upper_proxy as Node3D).global_transform
			bend = upper_proxy.basis * (limb.upper_proxy_rest as Basis).inverse() * (limb.neutral_bend as Vector3)
		bend = bend.normalized()
		if weight != 1.0:
			end = (limb.from_end as Transform3D).interpolate_with(end, weight)
			bend = (limb.from_bend as Vector3).slerp(bend, weight).normalized()
		var root: Vector3 = limb.root
		var upper: float = limb.upper_length
		var lower: float = limb.lower_length
		if limb.clavicle >= 0:
			root = _reach_shoulder(limb, end.origin, upper + lower + hand_length, skeleton_from_rig, torso)
		# The hand continues the forearm with a straight wrist. A few passes move
		# the wrist until the palm, not the wrist, lands on the grip.
		var wrist := end.origin - (end.origin - root).normalized() * hand_length
		var out := Vector3.ZERO
		var joint := root
		var tip := root
		var hinge := Vector3.ZERO
		var lower_basis := Basis.IDENTITY
		var end_basis := end.basis
		for iteration in (3 if hand_length > 0.0 else 1):
			var offset := wrist - root
			var reach := offset.normalized()
			var distance := clampf(offset.length(), absf(upper - lower) + 0.001, upper + lower - 0.001)
			var along := (upper * upper - lower * lower + distance * distance) / (2.0 * distance)
			out = bend - reach * bend.dot(reach)
			if out.length_squared() < 0.000001:
				out = limb.shown_bend
				out -= reach * out.dot(reach)
			out = out.normalized()
			joint = root + reach * along + out * sqrt(maxf(upper * upper - along * along, 0.0))
			tip = root + reach * distance
			hinge = out.cross(reach).normalized()
			lower_basis = _hinge_frame(tip - joint, hinge) * (limb.lower_local as Basis)
			if hand_length > 0.0:
				end_basis = lower_basis * (limb.hand_local as Basis)
				wrist += end.origin - (tip + end_basis * (limb.grip_local as Vector3))
		limb.shown_end = end
		limb.shown_bend = out
		var bones: Array[int] = limb.bones
		_set_bone_pose(bones[0], Transform3D(_hinge_frame(joint - root, hinge) * (limb.upper_local as Basis), root), skeleton_from_rig)
		_set_bone_pose(bones[1], Transform3D(lower_basis, joint), skeleton_from_rig)
		_set_bone_pose(bones[2], Transform3D(end_basis, tip), skeleton_from_rig)

## The skinned arms are shorter than the stance's arm reach, so a hand target
## beyond the arm first swings the shoulder toward it about the collarbone.
## Returns the shoulder joint the arm then reaches from.
## `torso` carries the collarbone with the chest's secondary motion.
func _reach_shoulder(limb: Dictionary, target: Vector3, reach: float, skeleton_from_rig: Transform3D, torso := Transform3D.IDENTITY) -> Vector3:
	var rest: Transform3D = torso * (limb.clavicle_rest as Transform3D)
	var shoulder: Vector3 = torso * (limb.root as Vector3)
	var arm := shoulder - rest.origin
	var toward := target - rest.origin
	var shortfall := shoulder.distance_to(target) - reach * 0.98
	var swing := Basis.IDENTITY
	var angle := arm.angle_to(toward)
	if shortfall > 0.0 and angle > 0.001:
		var turn := minf(minf(CLAVICLE_REACH_RAD, shortfall / arm.length()), angle)
		swing = Basis(arm.cross(toward).normalized(), turn)
	_set_bone_pose(limb.clavicle, Transform3D(swing * rest.basis, rest.origin), skeleton_from_rig)
	return rest.origin + swing * arm

## Turns the waist and chest by the torso spring and the breath, and lets the
## neck keep the head steadier than the chest. Returns how the chest moved in
## rig space, so the arms reach from where the shoulders now are.
func _pose_torso(skeleton_from_rig: Transform3D) -> Transform3D:
	if _spine_bones.size() != 2:
		return Transform3D.IDENTITY
	var to_skeleton := skeleton_from_rig.basis.orthonormalized()
	# The springs turn in the board's axes; the rig is the rider, turned
	# sideways on the deck.
	var rig_basis := _rider_rig.transform.basis.orthonormalized()
	var turn_rig := rig_basis.inverse() * secondary.torso_rotation() * rig_basis
	# Breathing lifts the chest about the rider's own shoulder line.
	var chest_rig := turn_rig * Basis(Vector3.RIGHT, secondary.breath())
	var waist := Quaternion.IDENTITY.slerp((to_skeleton * turn_rig * to_skeleton.inverse()).get_rotation_quaternion(), 0.5)
	var chest := (to_skeleton * chest_rig * to_skeleton.inverse()).get_rotation_quaternion()
	var waist_rest := _skeleton.get_bone_global_rest(_spine_bones[0])
	var chest_rest := _skeleton.get_bone_global_rest(_spine_bones[1])
	var waist_basis := Basis(waist)
	var chest_basis := Basis(chest)
	var chest_pose := Transform3D(chest_basis * chest_rest.basis, waist_rest.origin + waist_basis * (chest_rest.origin - waist_rest.origin))
	_skeleton.set_bone_global_pose(_spine_bones[0], Transform3D(waist_basis * waist_rest.basis, waist_rest.origin))
	_skeleton.set_bone_global_pose(_spine_bones[1], chest_pose)
	var chest_move := chest_pose * chest_rest.affine_inverse()
	if _neck_bone >= 0:
		var neck_rest := _skeleton.get_bone_global_rest(_neck_bone)
		# The head keeps only part of the chest's turn, so the gaze stays level.
		var neck_basis := Basis(Quaternion.IDENTITY.slerp(chest, 0.4))
		_skeleton.set_bone_global_pose(_neck_bone, Transform3D(neck_basis * neck_rest.basis, chest_move * neck_rest.origin))
	return skeleton_from_rig.affine_inverse() * chest_move * skeleton_from_rig

func _set_bone_pose(bone: int, rig_pose: Transform3D, skeleton_from_rig: Transform3D) -> void:
	var pose := skeleton_from_rig * rig_pose
	pose.basis = pose.basis.orthonormalized()
	_skeleton.set_bone_global_pose(bone, pose)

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
	_mast_top_base = _mast_top_in_sail_rig()
	_mast_windsock.position = Vector3(0.0, _mast_top_base + 0.16, 0.0)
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
	_sail_canopy = sail


## Outlines the rider through a wave face or the sail while `enabled` (the
## rider the camera follows); `waves` is the sea they sail on.
func update_silhouette(enabled: bool, waves: WaveSurface, time: float) -> void:
	if silhouette == null:
		if not enabled or _rider_rig == null:
			return
		silhouette = RiderSilhouetteScript.new(_rider_rig, _sail_canopy)
	silhouette.set_enabled(enabled)
	silhouette.update(waves, time)

func _on_visual_settings_changed(snapshot: Dictionary) -> void:
	SailSurfaceMaterialScript.apply_reduced_motion(
		_sail_surface_material,
		bool(snapshot.get("reduced_motion", false))
	)
	if _mast_windsock != null:
		_mast_windsock.set_reduced_motion(bool(snapshot.get("reduced_motion", false)))
	secondary.reduced_motion = bool(snapshot.get("reduced_motion", false))
