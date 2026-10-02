extends "res://tests/rider_transfer_clearance_test.gd"

## Regression for the skinned rider's torso and head versus imported rig
## geometry. Also observes the supported transfer settling and the complete
## recovery sequence. The body is a core capsule per region, posed from the
## skeleton each tick: anything inside it is a certain visible intersection.
const BODY_BONES := {"pelvis": "spine_01", "neck": "neck_01", "head": "head"}
const HEAD_RADIUS := 0.09
const HEAD_CENTER := 0.10

func _run() -> void:
	var started := Time.get_ticks_msec()
	for loaded in [false, true]:
		for wind_side in [-1.0, 1.0]:
			for maneuver in [&"tack", &"gybe"]:
				await _exercise(loaded, wind_side, maneuver, 180)
	var counts: Dictionary = {}
	for key in _collisions:
		counts[String(key).trim_suffix(" free")] = _collisions[key]
	print(JSON.stringify({
		"diagnostic": "rig_body_contact",
		"body_rig_intersection_frames": counts,
		"first_intersections": _first_collision,
		"samples": _samples,
		"errors": _failures,
		"runtime_ms": Time.get_ticks_msec() - started,
		"limits": "Supplied pose sweeps; imported triangles, not shader deformation or live input."
	}))
	quit(0 if _collisions.is_empty() and _failures.is_empty() else 1)

func _exercise(loaded: bool, wind_side: float, maneuver: StringName, turn_ticks: int) -> void:
	var visual := Presentation.new()
	root.add_child(visual)
	await process_frame
	var obstacles: Array[Dictionary] = []
	for node_name in ["SailCanopy", "Mast", "BoomPort", "BoomStarboard"]:
		var mesh := visual.find_child(node_name, true, false) as MeshInstance3D
		if mesh == null or mesh.mesh == null or mesh.mesh.get_faces().is_empty():
			_failures.append("Missing imported geometry: " + node_name)
			visual.queue_free()
			await process_frame
			return
		if not mesh.global_basis.get_scale().is_equal_approx(Vector3.ONE):
			_failures.append("Rig mesh %s is scaled %s; body radii assume unscaled rig space" % [node_name, mesh.global_basis.get_scale()])
		obstacles.append(_triangle_bounds(mesh))
	var skeleton := visual._skeleton
	if skeleton == null or BODY_BONES.values().any(func(bone): return skeleton.find_bone(bone) < 0):
		_failures.append("Missing skinned rider skeleton bones: %s" % [BODY_BONES.values()])
		visual.queue_free()
		await process_frame
		return
	var frame := Presentation.Frame.new()
	frame.sail_rotation_angle = wind_side * 0.66
	frame.maneuver_start_wind_side = wind_side
	for tick in 120:
		visual.advance(frame, DT)
	frame.maneuver = maneuver
	for tick in range(turn_ticks + 1):
		if loaded:
			frame.rider_lean_ratio = sin(tick * DT * 2.0) * 0.8
			frame.heel_angle = sin(tick * DT) * 0.16
			frame.water_pitch = cos(tick * DT * 1.2) * 0.06
		frame.maneuver_progress = float(tick) / turn_ticks
		frame.sail_rotation_angle = lerpf(wind_side * 0.66, -wind_side * 0.66, smoothstep(0.2, 0.8, frame.maneuver_progress))
		visual.advance(frame, DT)
		_inspect_body(visual, skeleton, obstacles, "%s side%+.0f tick%d" % [maneuver, wind_side, tick])
	frame.maneuver = &"none"
	for tick in 420:
		visual.advance(frame, DT)
		_inspect_body(visual, skeleton, obstacles, "settle %d side%+.0f" % [tick,wind_side])
	if absf(angle_difference(visual._sail_pivot.rotation.y, frame.sail_rotation_angle)) > 0.03 or visual.rig_contact.stage != 0:
		_failures.append("Maneuver must finish with the requested rig angle")
	frame.wipeout_push_local = Vector3(wind_side,0,.25).normalized()
	for phase in [&"catapult", &"treading", &"climbing"]:
		frame.recovery_phase = phase
		for tick in 120:
			frame.recovery_progress = tick / 119.0
			frame.recovery_elapsed_seconds = tick * DT
			visual.advance(frame, DT)
			_inspect_body(visual, skeleton, obstacles, "%s %d side%+.0f" % [phase,tick,wind_side])
	frame.recovery_phase = &"riding"
	for tick in 180:
		visual.advance(frame, DT)
		_inspect_body(visual, skeleton, obstacles, "return %d side%+.0f" % [tick,wind_side])
	visual.queue_free()
	await process_frame

## Obstacle triangles in world space are rebuilt each tick from the mesh's local
## faces; per-triangle bounding spheres reject almost all of them cheaply.
func _triangle_bounds(mesh: MeshInstance3D) -> Dictionary:
	var faces := mesh.mesh.get_faces()
	var centers := PackedVector3Array()
	var radii := PackedFloat32Array()
	for i in range(0, faces.size(), 3):
		var center := (faces[i] + faces[i + 1] + faces[i + 2]) / 3.0
		centers.append(center)
		radii.append(maxf(center.distance_to(faces[i]), maxf(center.distance_to(faces[i + 1]), center.distance_to(faces[i + 2]))))
	return {"node": mesh, "faces": faces, "centers": centers, "radii": radii}

func _inspect_body(visual: Presentation, skeleton: Skeleton3D, obstacles: Array[Dictionary], label: String) -> void:
	var pose := func(bone: String) -> Transform3D:
		return skeleton.global_transform * skeleton.get_bone_global_pose(skeleton.find_bone(bone))
	var head := pose.call(BODY_BONES.head) as Transform3D
	var head_center := head.origin + head.basis.y.normalized() * HEAD_CENTER
	var capsules := [
		{"side": "RiderTorso", "a": (pose.call(BODY_BONES.pelvis) as Transform3D).origin, "b": (pose.call(BODY_BONES.neck) as Transform3D).origin, "radius": TORSO_RADIUS},
		{"side": "RiderHead", "a": head_center, "b": head_center, "radius": HEAD_RADIUS},
	]
	for capsule in capsules:
		_samples += 1
		if not (capsule.a as Vector3).is_finite() or not (capsule.b as Vector3).is_finite():
			_failures.append(label + " non-finite " + capsule.side)
			continue
		for obstacle in obstacles:
			var mesh: MeshInstance3D = obstacle.node
			# Work in mesh-local space; the rig meshes are unscaled, so radii carry over.
			var a := mesh.to_local(capsule.a)
			var b := mesh.to_local(capsule.b)
			var radius: float = capsule.radius
			if not mesh.get_aabb().grow(radius).intersects(AABB(a, Vector3.ZERO).expand(b)):
				continue
			var depth := _capsule_penetration(a, b, radius, obstacle)
			if depth <= 0.0:
				continue
			var key := "%s/%s" % [capsule.side, mesh.name]
			_collisions[key] = int(_collisions.get(key, 0)) + 1
			if not _first_collision.has(key):
				_first_collision[key] = "%s depth=%.3f sail-local=%s" % [label, depth, visual._sail_pivot.to_local(capsule.a)]

## Deepest overlap of a capsule (segment a-b, radius) with any triangle, or 0.
func _capsule_penetration(a: Vector3, b: Vector3, radius: float, obstacle: Dictionary) -> float:
	var faces: PackedVector3Array = obstacle.faces
	var centers: PackedVector3Array = obstacle.centers
	var radii: PackedFloat32Array = obstacle.radii
	var deepest := 0.0
	for t in centers.size():
		var reach := radius + radii[t]
		if centers[t].distance_squared_to(Geometry3D.get_closest_point_to_segment(centers[t], a, b)) > reach * reach:
			continue
		var depth := radius - _segment_triangle_distance(a, b, faces[t * 3], faces[t * 3 + 1], faces[t * 3 + 2])
		deepest = maxf(deepest, depth)
	return deepest

func _segment_triangle_distance(a: Vector3, b: Vector3, v0: Vector3, v1: Vector3, v2: Vector3) -> float:
	if a != b and Geometry3D.segment_intersects_triangle(a, b, v0, v1, v2) != null:
		return 0.0
	var best := INF
	for edge in [[v0, v1], [v1, v2], [v2, v0]]:
		var points := Geometry3D.get_closest_points_between_segments(a, b, edge[0], edge[1])
		best = minf(best, points[0].distance_to(points[1]))
	var normal := (v1 - v0).cross(v2 - v0)
	if normal.length_squared() > 1e-12:
		normal = normal.normalized()
		for point in [a, b]:
			var projected: Vector3 = point - normal * normal.dot(point - v0)
			if _inside_triangle(projected, v0, v1, v2, normal):
				best = minf(best, absf(normal.dot(point - v0)))
	return best

func _inside_triangle(p: Vector3, v0: Vector3, v1: Vector3, v2: Vector3, normal: Vector3) -> bool:
	return (v1 - v0).cross(p - v0).dot(normal) >= 0.0 and (v2 - v1).cross(p - v1).dot(normal) >= 0.0 and (v0 - v2).cross(p - v2).dot(normal) >= 0.0
