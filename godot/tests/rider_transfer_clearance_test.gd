extends SceneTree

const Presentation := preload("res://player/rider_presentation.gd")
const DT := 1.0 / 60.0
const SIDES := ["Left", "Right"]
const OBSTACLES := ["SailCanopy", "Mast", "RiderTorso"]
var _failures: Array[String] = []
var _collisions: Dictionary = {}
var _first_collision: Dictionary = {}
var _samples := 0

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var started := Time.get_ticks_msec()
	for loaded in [false, true]:
		for wind_side in [-1.0, 1.0]:
			for maneuver in [&"tack", &"gybe"]:
				# Exercise the same transfer under two-, three-, and four-second
				# turns; hand travel must clear obstacles despite sail yaw speed.
				for turn_ticks in [120, 180, 240]:
					await _exercise(loaded, wind_side, maneuver, turn_ticks)
	var total := 0
	for key in _collisions:
		total += int(_collisions[key])
		_failures.append("%s: %d intersecting hand-frames; first %s" % [key, _collisions[key], _first_collision[key]])
	print("rider_transfer_clearance_test: %d hand-frame checks, %d intersections, %.2fs" % [_samples, total, (Time.get_ticks_msec() - started) / 1000.0])
	if _failures.is_empty():
		print("PASS rider_transfer_clearance_test: both-side loaded/unloaded turns clear imported sail, mast and torso triangles (shader deformation excluded)")
		quit(0)
	else:
		for failure in _failures:
			push_error("FAIL rider_transfer_clearance_test: " + failure)
		quit(1)

func _exercise(loaded: bool, wind_side: float, maneuver: StringName, turn_ticks: int) -> void:
	var visual := Presentation.new()
	root.add_child(visual)
	await process_frame
	var obstacles: Array[Dictionary] = []
	var hands: Array[Dictionary] = []
	var missing := not visual.uses_authored_visuals()
	for node_name in OBSTACLES:
		var mesh := visual.find_child(node_name, true, false) as MeshInstance3D
		if mesh == null or mesh.mesh == null or mesh.mesh.get_faces().is_empty():
			_failures.append("required imported obstacle geometry is missing: " + node_name)
			missing = true
		else:
			obstacles.append({"node": mesh, "faces": mesh.mesh.get_faces()})
	for side in SIDES:
		var mesh := visual.find_child("Rider" + side + "Hand", true, false) as MeshInstance3D
		if mesh == null or mesh.mesh == null or mesh.mesh.get_faces().is_empty():
			_failures.append("required imported hand geometry is missing: " + side)
			missing = true
		else:
			hands.append({"node": mesh, "faces": mesh.mesh.get_faces(), "side": side})
	if missing:
		_failures.append("clearance checks require the authored rig")
		visual.queue_free()
		await process_frame
		return
	var frame := Presentation.Frame.new()
	frame.sail_rotation_angle = wind_side * 0.66
	frame.maneuver_start_wind_side = wind_side
	for tick in 120:
		visual.advance(frame, DT)
	frame.maneuver = maneuver
	var label := "%s side%+.0f %s turn%.1fs" % [maneuver, wind_side, "loaded" if loaded else "unloaded", turn_ticks * DT]
	for tick in range(turn_ticks + 1):
		if loaded:
			frame.rider_lean_ratio = sin(tick * DT * 2.0) * 0.8
			frame.heel_angle = sin(tick * DT) * 0.16
			frame.water_pitch = cos(tick * DT * 1.2) * 0.06
		frame.maneuver_progress = float(tick) / turn_ticks
		frame.sail_rotation_angle = lerpf(wind_side * 0.66, -wind_side * 0.66, smoothstep(0.2, 0.8, frame.maneuver_progress))
		visual.advance(frame, DT)
		_inspect(visual, hands, obstacles, label + " tick%d p%.3f" % [tick, frame.maneuver_progress])
	frame.maneuver = &"none"
	# Keep observing after the turn: a hand can still be completing its transfer.
	for tick in 300:
		visual.advance(frame, DT)
		_inspect(visual, hands, obstacles, label + " settle%d" % tick)
	for side in SIDES:
		if not bool(visual.get_meta(side.to_lower() + "_hand_gripping", false)):
			_failures.append(label + " " + side + " hand must finish its transfer and regrip (active=%s stage=%d)" % [visual.stance.transfer_hand, visual.stance.transfer_stage])
	visual.queue_free()
	await process_frame

func _inspect(visual: Presentation, hands: Array[Dictionary], obstacles: Array[Dictionary], label: String) -> void:
	for hand in hands:
		_samples += 1
		var hand_mesh: MeshInstance3D = hand.node
		var world_center := hand_mesh.to_global(hand_mesh.get_aabb().get_center())
		if not world_center.is_finite():
			_failures.append(label + " non-finite hand mesh")
			continue
		for obstacle in obstacles:
			var obstacle_mesh: MeshInstance3D = obstacle.node
			var mapping := obstacle_mesh.global_transform.affine_inverse() * hand_mesh.global_transform
			var bounds := mapping * hand_mesh.get_aabb()
			if not bounds.intersects(obstacle_mesh.get_aabb()):
				continue
			var hand_faces: PackedVector3Array = mapping * (hand.faces as PackedVector3Array)
			var obstacle_faces: PackedVector3Array = obstacle.faces
			var center := obstacle_mesh.to_local(world_center)
			var intersects := _edges_cross_triangles(hand_faces, obstacle_faces, bounds)
			# Surface crossing alone misses a hand fully embedded in a solid.
			# Ray parity is used only for the closed mast and torso meshes.
			var inside := false
			if obstacle_mesh.name != "SailCanopy":
				inside = _inside_closed_mesh(center, obstacle_mesh.get_aabb(), obstacle_faces)
			if not intersects and not inside:
				continue
			var gripping := bool(visual.get_meta(String(hand.side).to_lower() + "_hand_gripping", false))
			var key := "%s %s" % [obstacle_mesh.name, "gripping" if gripping else "free"]
			_collisions[key] = int(_collisions.get(key, 0)) + 1
			if not _first_collision.has(key):
				_first_collision[key] = "%s %s sail-local=%s center_inside=%s" % [label, hand.side, visual._sail_pivot.to_local(world_center), inside]

func _edges_cross_triangles(hand_faces: PackedVector3Array, obstacle_faces: PackedVector3Array, hand_bounds: AABB) -> bool:
	# Compare actual posed hand mesh edges with imported obstacle triangles.
	# All points share obstacle-local coordinates; AABBs only reject distant
	# pairs and cannot establish a collision. Shader camber is not represented.
	for index in range(0, obstacle_faces.size(), 3):
		var a := obstacle_faces[index]
		var b := obstacle_faces[index + 1]
		var c := obstacle_faces[index + 2]
		var triangle_bounds := AABB(a, Vector3.ZERO).expand(b).expand(c).grow(0.0001)
		if not triangle_bounds.intersects(hand_bounds):
			continue
		for hand_index in range(0, hand_faces.size(), 3):
			var ha := hand_faces[hand_index]
			var hb := hand_faces[hand_index + 1]
			var hc := hand_faces[hand_index + 2]
			if not triangle_bounds.intersects(AABB(ha, Vector3.ZERO).expand(hb).expand(hc).grow(0.0001)):
				continue
			if Geometry3D.segment_intersects_triangle(ha, hb, a, b, c) != null or Geometry3D.segment_intersects_triangle(hb, hc, a, b, c) != null or Geometry3D.segment_intersects_triangle(hc, ha, a, b, c) != null:
				return true
	return false

func _inside_closed_mesh(point: Vector3, bounds: AABB, faces: PackedVector3Array) -> bool:
	if not bounds.has_point(point):
		return false
	# An oblique ray avoids the regular mesh seams. Deduplicate coincident
	# triangle hits so a shared edge counts as one surface crossing.
	var finish := point + Vector3(1.0, 0.013, 0.027).normalized() * (bounds.size.length() * 4.0 + 1.0)
	var hits: Array[Vector3] = []
	for index in range(0, faces.size(), 3):
		var hit: Variant = Geometry3D.segment_intersects_triangle(point, finish, faces[index], faces[index + 1], faces[index + 2])
		if hit == null:
			continue
		var duplicate := false
		for previous in hits:
			if previous.distance_squared_to(hit) < 0.00000001:
				duplicate = true
				break
		if not duplicate:
			hits.append(hit)
	return hits.size() % 2 == 1
