extends RefCounted

## Board-local swept collision envelope and walk-around-the-mast route between
## the rider's body and the sail rig, independent of render meshes and materials.
## RiderStance owns this state and supplies authored joint reach. All transforms
## are board-local, so camera, material, and world position do not change contact.

## Rider torso and head collision spheres in rider-rig space as Vector4(x, y, z, radius).
const BODY := [
	Vector4(0.0, 0.90, 0.55, 0.205),
	Vector4(0.0, 1.04, 0.576, 0.225),
	Vector4(0.0, 1.17, 0.600, 0.240),
	Vector4(0.0, 1.30, 0.625, 0.255),
	Vector4(0.0, 1.44, 0.650, 0.260),
	Vector4(0.0, 1.77, 0.670, 0.185),
]
## Seconds a two-footed stance can brace against a rig overload before falling.
const OVERLOAD_HOLD_TWO_FEET_S := 0.35
## Seconds a one-footed stance can brace against a rig overload before falling.
const OVERLOAD_HOLD_ONE_FOOT_S := 0.15
## Minimum corner of the sail canopy bounding box in sail-rig space, allowing for fabric camber.
const SAIL_MIN := Vector3(-0.14, 0.20, 0.0)
## Maximum corner of the sail canopy bounding box in sail-rig space, allowing for fabric camber.
const SAIL_MAX := Vector3(0.10, 4.25, 2.22)
## Port boom, starboard boom, and mast collision capsules in sail-rig space: [start, finish, radius].
const RIG_CAPSULES := [
	[Vector3(-0.22, 1.48, 0.05), Vector3(-0.22, 1.36, 1.46), 0.035],
	[Vector3(0.22, 1.48, 0.05), Vector3(0.22, 1.36, 1.46), 0.035],
	[Vector3.ZERO, Vector3(0.0, 4.25, 0.0), 0.055],
]

## Active walk-around-the-mast route stage (0 while sailing, 1..6 during a walk).
var stage := 0
## Sail side the rider started the current walk from (+1 or -1).
var entry_side := 1.0
## Sail side the rider is walking toward (+1 or -1).
var exit_side := -1.0
## Current board-local target origin for the rider torso during a walk stage.
var target := Vector3.ZERO
## Last accepted board-local transform of the rider torso.
var body := Transform3D.IDENTITY
## Last accepted board-local transform of the sail rig.
var rig := Transform3D.IDENTITY
## Whether the swept contact state has been initialized from a starting pose.
var initialized := false
## Signed angular difference in radians between the accepted and desired rig yaw.
var blocked_angle := 0.0
## Estimated contact force in newtons transferred into the rider's stance this tick.
var force_n := 0.0
## Heel roll moment in newton-metres transferred into SailingDynamics from a blocked swing.
var roll_moment_nm := 0.0
## Whether sustained or unsupported rig contact requests a wipeout this tick.
var fall_requested := false
## Seconds the stance has been loaded past its capacity. A brief knock is absorbed.
var overload_seconds := 0.0


## Resets contact initialization, walk stage, blocked angle, and accumulated load.
func reset() -> void:
	initialized = false
	stage = 0
	blocked_angle = 0.0
	release_load()


## Clears accumulated contact load after the rider lets go of the rig during a
## wipeout, so climbing back aboard starts unstrained.
func release_load() -> void:
	fall_requested = false
	overload_seconds = 0.0
	force_n = 0.0
	roll_moment_nm = 0.0


## Starts a walk round the mast from the side the rig is on. ManeuverSequence
## decides when, and the route only walks.
func begin_walk() -> void:
	stage = 1
	entry_side = exit_side
	exit_side = -entry_side


## Sends a walk in progress to `side`. A cancelled turn returns along the same
## clear route. Reversing while returning first goes back around the mast
## before changing sides again.
func walk_to(side: float) -> void:
	if stage >= 4 and side != exit_side:
		stage = 1
		entry_side = -signf(body.origin.x)
	exit_side = side


## Advances the walk one step when the body reaches this stage's target.
func advance_route(stepping: bool, rails: Dictionary) -> void:
	if stage == 0:
		return
	var targets := [Vector3.ZERO,
		Vector3(-entry_side * 0.60, -0.15, -0.15),
		Vector3(-entry_side * 0.60, -0.15, -1.45),
		Vector3(-exit_side * 0.30, -0.15, -1.45),
		Vector3(-exit_side * 0.60, -0.15, -1.45),
		Vector3(-exit_side * 0.60, -0.15, 0.0),
		Vector3(-exit_side * 0.10, -0.06, 0.0)]
	target = targets[stage]
	if stage == 3:
		# Stand in front of the actual mast plane so both transfer gates
		# remain in front of the chest even with a fully eased sail.
		target = rig.origin + rig.basis * Vector3(0, 0, -0.65) - Vector3(0, 0.15, 0.65)
		target.y = -0.15
	var ready: bool = stage != 3 or (rails.get("Left", entry_side) == exit_side and rails.get("Right", entry_side) == exit_side)
	# The last step only settles the rider beside the mast. Once they are on
	# the exit side the sailing stance fits the body from wherever it is, since
	# a rig sheeted near the centreline can block the settle target.
	var settled := stage == targets.size() - 1 and body.origin.x * exit_side < -0.05
	# Walking back aft, a boom sheeted in on the exit side can stop the body
	# short of the outboard target. Once the rider's body (0.6 m aft of the
	# rider origin) is back beside the mast on the exit side, that step is
	# done too so the route finishes and the hands take the boom.
	var back_aft := stage == 5 and body.origin.x * exit_side < -0.30 and body.origin.z + 0.6 > rig.origin.z
	if ready and (settled or back_aft or body.origin.distance_to(target) < 0.10) and not stepping:
		stage = (stage + 1) % targets.size()


## Sweeps `body` and `rig` toward `desired_body` and `desired_rig` without
## interpenetration, respecting `supported` foot reach and recording any blocked rig angle.
func resolve(desired_body: Transform3D, desired_rig: Transform3D, supported: Callable, recovering := false, delta := 1.0 / 60.0) -> void:
	desired_body.basis = desired_body.basis.orthonormalized()
	desired_rig.basis = desired_rig.basis.orthonormalized()
	if stage in [1, 2] and not recovering:
		# Keep the loaded rig on the entry side until the rider has reached
		# the front of the mast, since an early free swing can cut off that route.
		var angles := desired_rig.basis.get_euler()
		if angles.y * entry_side < 0.45:
			angles.y = rotate_toward(rig.basis.get_euler().y, entry_side * 0.45, 3.0 * maxf(delta, 0.0))
			desired_rig.basis = Basis.from_euler(angles)
	desired_body.origin = body.origin.move_toward(desired_body.origin, 3.0 * maxf(delta, 0.0))
	var body_turn := body.basis.get_rotation_quaternion().angle_to(desired_body.basis.get_rotation_quaternion())
	if body_turn > 0.0001:
		desired_body.basis = body.basis.slerp(desired_body.basis, minf(1.0, 3.5 * maxf(delta, 0.0) / body_turn))
	if recovering:
		# Let an unsupported rider move clear before accepting tumble rotation.
		# A simultaneous transform interpolation can otherwise pin a shoulder
		# against the mast even when the translational escape path is clear.
		var origin := body.origin
		var translation_steps := maxi(1, ceili(origin.distance_to(desired_body.origin) / 0.01))
		for index in range(1, translation_steps + 1):
			var candidate := Transform3D(body.basis, origin.lerp(desired_body.origin, float(index) / translation_steps))
			if correction(candidate, rig).length() > 0.0001 or not supported.call(candidate):
				break
			body = candidate
		desired_body.origin = body.origin
	var start := body
	# At most 1 cm of endpoint travel per sample, plus a conservative envelope.
	var travel := start.origin.distance_to(desired_body.origin) + 2.0 * start.basis.get_rotation_quaternion().angle_to(desired_body.basis.get_rotation_quaternion())
	var steps := maxi(1, ceili(travel / 0.01))
	for index in range(1, steps + 1):
		var candidate := start.interpolate_with(desired_body, float(index) / steps)
		if correction(candidate, rig).length() > 0.0001 or not supported.call(candidate):
			break
		body = candidate
	start = rig
	travel = start.origin.distance_to(desired_rig.origin) + 4.5 * start.basis.get_rotation_quaternion().angle_to(desired_rig.basis.get_rotation_quaternion())
	steps = maxi(1, ceili(travel / 0.01))
	for index in range(1, steps + 1):
		var candidate := start.interpolate_with(desired_rig, float(index) / steps)
		if correction(body, candidate).length() > 0.0001:
			break
		rig = candidate
	body.basis = body.basis.orthonormalized()
	rig.basis = rig.basis.orthonormalized()
	blocked_angle = angle_difference(rig.basis.get_euler().y, desired_rig.basis.get_euler().y)


## Converts any blocked rig swing this tick into contact force, heel moment,
## and overload fall requests given the number of supported `feet`.
func load_support(delta: float, sail_force: float, feet: int) -> void:
	# A stopped swing transfers its angular impulse into the supported stance.
	# Rig inertia 2 kg m^2, 1 m contact lever, and a 1.2 m heel lever.
	force_n = 0.0
	roll_moment_nm = 0.0
	fall_requested = false
	if absf(blocked_angle) > 0.0001 and delta > 0.0:
		force_n = 2.0 * absf(blocked_angle) / (delta * delta) + maxf(sail_force, 0.0) * 0.20
		roll_moment_nm = -signf(blocked_angle) * minf(force_n, 1200.0) * 1.2
		var capacity := GameConfig.RIDER_MASS_KG * GameConfig.GRAVITY * (1.25 if feet >= 2 else 0.8)
		if force_n > capacity:
			overload_seconds += delta
		else:
			overload_seconds = maxf(0.0, overload_seconds - delta * 2.0)
		# With no foot down the rig knocks the rider off. Otherwise only a push
		# held longer than the stance can brace against does.
		fall_requested = feet == 0 or overload_seconds >= (OVERLOAD_HOLD_TWO_FEET_S if feet >= 2 else OVERLOAD_HOLD_ONE_FOOT_S)
	else:
		overload_seconds = maxf(0.0, overload_seconds - delta * 2.0)


## Returns the board-local push vector that keeps a hand `point` outside the
## sail canopy and mast for `rig_transform`.
static func hand_correction(point: Vector3, rig_transform: Transform3D) -> Vector3:
	var local := rig_transform.affine_inverse() * point
	var closest := local.clamp(SAIL_MIN, SAIL_MAX)
	var offset := local - closest
	var push := Vector3.ZERO
	if offset.length() < 0.078:
		if offset.length_squared() > 0.000001:
			push = offset.normalized() * (0.080 - offset.length())
		else:
			push = Vector3(0, 0, -0.08 - local.z) if local.z < 0.12 else Vector3((SAIL_MIN.x - 0.08 if local.x < -0.02 else SAIL_MAX.x + 0.08) - local.x, 0, 0)
	local += push
	closest = Geometry3D.get_closest_point_to_segment(local, Vector3.ZERO, Vector3(0, 4.25, 0))
	offset = local - closest
	if offset.length() < 0.135:
		push += (offset.normalized() if offset.length_squared() > 0.000001 else Vector3.FORWARD) * (0.137 - offset.length())
	return rig_transform.basis * push


## Smallest gap in metres between the body envelope and the sail, mast, or
## booms, negative when they overlap. Uses the same geometry as `correction`.
static func clearance(body_transform: Transform3D, rig_transform: Transform3D) -> float:
	var mapping := rig_transform.affine_inverse() * body_transform
	var nearest_gap := INF
	for sphere: Vector4 in BODY:
		var point := mapping * Vector3(sphere.x, sphere.y, sphere.z)
		nearest_gap = minf(nearest_gap, point.distance_to(point.clamp(SAIL_MIN, SAIL_MAX)) - sphere.w)
		for capsule: Array in RIG_CAPSULES:
			var radius: float = sphere.w + float(capsule[2])
			nearest_gap = minf(nearest_gap, point.distance_to(Geometry3D.get_closest_point_to_segment(point, capsule[0], capsule[1])) - radius)
	return nearest_gap


## Returns the deepest board-local separation vector that pushes `body_transform`
## clear of the sail, mast, and booms at `rig_transform`, or Vector3.ZERO when clear.
static func correction(body_transform: Transform3D, rig_transform: Transform3D) -> Vector3:
	var mapping := rig_transform.affine_inverse() * body_transform
	var deepest := Vector3.ZERO
	for sphere: Vector4 in BODY:
		var point := mapping * Vector3(sphere.x, sphere.y, sphere.z)
		var nearest := point.clamp(SAIL_MIN, SAIL_MAX)
		var offset := point - nearest
		if offset.length() < sphere.w:
			var push := Vector3.ZERO
			if offset.length_squared() > 0.000001:
				push = offset.normalized() * (sphere.w - offset.length() + 0.002)
			else:
				var faces := [Vector3(SAIL_MIN.x - point.x - sphere.w, 0, 0), Vector3(SAIL_MAX.x - point.x + sphere.w, 0, 0), Vector3(0, 0, SAIL_MIN.z - point.z - sphere.w)]
				push = faces[0]
				for candidate: Vector3 in faces:
					if candidate.length_squared() < push.length_squared():
						push = candidate
			if push.length_squared() > deepest.length_squared():
				deepest = push
		for capsule: Array in RIG_CAPSULES:
			nearest = Geometry3D.get_closest_point_to_segment(point, capsule[0], capsule[1])
			offset = point - nearest
			var radius: float = sphere.w + float(capsule[2])
			if offset.length() < radius:
				var direction := offset.normalized() if offset.length_squared() > 0.000001 else Vector3.FORWARD
				var push := direction * (radius - offset.length() + 0.002)
				if push.length_squared() > deepest.length_squared():
					deepest = push
	return rig_transform.basis * deepest
