extends "res://tests/test_case.gd"

## Structural contract for the deterministic, visual-only trick-line network.

class StubWindField:
	extends RefCounted

	func sample_at(_position: Vector3, _simulation_time: float) -> WindSample:
		var sample := WindSample.new()
		sample.velocity = Vector3(9.0, 0.0, -4.0)
		return sample


var _failures: Array[String] = []


func _init() -> void:
	call_deferred("_run")


func _run() -> void:
	var world := WorldBuilder.new()
	root.add_child(world)
	world.configure(StubWindField.new())
	await process_frame

	var trick_root := world.find_child("TrickLines", true, false) as Node3D
	_expect(trick_root != null, "RideableCourseLoop contains a bounded TrickLines root")
	_expect(trick_root != null and trick_root.get_parent().name == "RideableCourseLoop", "TrickLines is nested under RideableCourseLoop")

	var rails: Array[Node3D] = []
	for candidate in get_nodes_in_group("grind_rail"):
		if candidate is Node3D and world.is_ancestor_of(candidate):
			rails.append(candidate as Node3D)
	_expect(rails.size() >= 6, "at least six independently grindable segments exist")

	var line_names := {}
	var difficulties := {}
	var labels := {}
	var all_geometry_count := 0
	var water_jump_rise := GameConfig.JUMP_IMPULSE_MPS * GameConfig.JUMP_IMPULSE_MPS / (2.0 * GameConfig.GRAVITY)
	for rail in rails:
		_expect(rail.get_parent() == trick_root, "%s is owned by TrickLines" % rail.name)
		_expect(rail.is_in_group("grind_rail"), "%s exposes the grind_rail root group" % rail.name)
		_expect(rail.is_in_group("course_guidance"), "%s exposes optional course guidance semantics" % rail.name)

		_expect(typeof(rail.get_meta("rail_label", null)) == TYPE_STRING, "%s rail_label is exactly String" % rail.name)
		_expect(typeof(rail.get_meta("rail_start", null)) == TYPE_VECTOR3, "%s rail_start is exactly Vector3" % rail.name)
		_expect(typeof(rail.get_meta("rail_end", null)) == TYPE_VECTOR3, "%s rail_end is exactly Vector3" % rail.name)
		_expect(typeof(rail.get_meta("snap_radius", null)) == TYPE_FLOAT, "%s snap_radius is exactly float" % rail.name)
		_expect(typeof(rail.get_meta("ride_height", null)) == TYPE_FLOAT, "%s ride_height is exactly float" % rail.name)
		_expect(typeof(rail.get_meta("score_multiplier", null)) == TYPE_FLOAT, "%s score_multiplier is exactly float" % rail.name)
		_expect(typeof(rail.get_meta("difficulty", null)) == TYPE_STRING, "%s difficulty diagnostic is String" % rail.name)
		_expect(typeof(rail.get_meta("line_name", null)) == TYPE_STRING, "%s line_name diagnostic is String" % rail.name)

		var label := String(rail.get_meta("rail_label", ""))
		var line_name := String(rail.get_meta("line_name", ""))
		var difficulty := String(rail.get_meta("difficulty", ""))
		_expect(not label.is_empty() and not labels.has(label), "%s has a unique readable rail label" % rail.name)
		labels[label] = true
		line_names[line_name] = true
		difficulties[difficulty] = true

		var local_start := rail.get_meta("rail_start", Vector3.ZERO) as Vector3
		var local_end := rail.get_meta("rail_end", Vector3.ZERO) as Vector3
		var length := local_start.distance_to(local_end)
		_expect(length >= 5.0 and length <= 24.0, "%s length %.2f m is within the authored grind range" % [rail.name, length])
		_expect(local_start.is_equal_approx(Vector3.ZERO), "%s stores endpoints in its own local coordinates" % rail.name)
		_expect(float(rail.get_meta("snap_radius", 0.0)) >= 0.8 and float(rail.get_meta("snap_radius", 0.0)) <= 1.6, "%s has a sensible snap radius" % rail.name)
		_expect(float(rail.get_meta("ride_height", 0.0)) >= 0.35 and float(rail.get_meta("ride_height", 0.0)) <= 0.85, "%s has a sensible ride offset" % rail.name)
		_expect(float(rail.get_meta("score_multiplier", 0.0)) >= 1.0, "%s has a non-discounting score multiplier" % rail.name)

		var world_start := rail.to_global(local_start)
		var world_end := rail.to_global(local_end)
		_expect(minf(world_start.y, world_end.y) >= 0.65 and maxf(world_start.y, world_end.y) <= 2.20, "%s ride surface stays 0.65-2.20 m above water" % rail.name)
		_expect(minf(world_start.y, world_end.y) - GameConfig.WATER_LEVEL <= water_jump_rise, "%s is reachable by the ordinary water-jump impulse" % rail.name)

		var geometry_count := 0
		for descendant in _walk(rail):
			_expect(not descendant is CollisionObject3D, "%s contains no normal physics collision" % rail.name)
			if descendant is GeometryInstance3D:
				geometry_count += 1
				_expect(descendant.is_in_group("style_landmark"), "%s geometry exposes style_landmark" % rail.name)
				_expect(descendant.get_meta("style_role", "") == "landmark", "%s geometry exposes landmark style_role" % rail.name)
		all_geometry_count += geometry_count
		_expect(geometry_count >= 8, "%s owns a bounded but legible mesh assembly" % rail.name)
		_expect(rail.find_child("RideSurface", true, false) is MeshInstance3D, "%s retains its ride tube" % rail.name)
		_expect(rail.find_child("AlignmentLens", true, false) is MeshInstance3D, "%s has a contrasting alignment stripe" % rail.name)
		_expect(rail.find_child("PrimaryDirectionMarker", true, false) is Node3D, "%s has a primary travel marker" % rail.name)
		_expect(rail.find_child("SecondaryDirectionMarker", true, false) is Node3D, "%s has a secondary travel marker" % rail.name)

	_expect(line_names.size() >= 3, "rail segments form at least three named flowing trick lines")
	_expect(difficulties.has("beginner") and difficulties.has("intermediate") and difficulties.has("expert"), "diagnostics cover beginner, intermediate, and expert rails")
	_expect(all_geometry_count <= rails.size() * 12, "rail mesh complexity remains deterministically bounded")

	var ramps: Array[Node3D] = []
	for ramp in get_nodes_in_group("course_ramp"):
		if ramp is Node3D and world.is_ancestor_of(ramp):
			ramps.append(ramp as Node3D)
	var has_ramp_follow_through := false
	for rail in rails:
		var start := rail.to_global(rail.get_meta("rail_start") as Vector3)
		var end := rail.to_global(rail.get_meta("rail_end") as Vector3)
		for ramp in ramps:
			if minf(_horizontal_distance(start, ramp.global_position), _horizontal_distance(end, ramp.global_position)) <= 18.0:
				has_ramp_follow_through = true
	_expect(has_ramp_follow_through, "at least one trick line follows through from a launch ramp")

	var gates: Array[Node3D] = []
	for gate in get_nodes_in_group("course_gate"):
		if gate is Node3D and world.is_ancestor_of(gate):
			gates.append(gate as Node3D)
	for rail in rails:
		var start := rail.to_global(rail.get_meta("rail_start") as Vector3)
		var end := rail.to_global(rail.get_meta("rail_end") as Vector3)
		_expect(_segment_distance_xz(start, end, GameConfig.START_POSITION) > 6.0, "%s stays clear of the spawn lane" % rail.name)
		for gate in gates:
			_expect(_segment_distance_xz(start, end, gate.global_position) > 9.0, "%s stays clear of gate %s's trigger center" % [rail.name, gate.name])

	var settings := root.get_node_or_null("GameSettings")
	if settings != null:
		var original_snapshot: Dictionary = settings.snapshot()
		settings.set_graphics_quality(0)
		await process_frame
		for rail in rails:
			var secondary := rail.find_child("SecondaryDirectionMarker", true, false) as Node3D
			_expect(secondary != null and not secondary.visible, "%s hides secondary markers in Performance" % rail.name)
			_expect(rail.find_child("RideSurface", true, false).visible, "%s retains its ride surface in Performance" % rail.name)
		settings.set_graphics_quality(1)
		settings.set_reduced_motion(true)
		await process_frame
		for rail in rails:
			var primary := rail.find_child("PrimaryDirectionMarker", true, false) as Node3D
			_expect(primary != null and primary.scale.is_equal_approx(Vector3.ONE), "%s stops marker pulsing with reduced motion" % rail.name)
		settings.set_graphics_quality(int(original_snapshot.graphics_quality))
		settings.set_reduced_motion(bool(original_snapshot.reduced_motion))

	world.queue_free()
	await process_frame
	if _failures.is_empty():
		print("PASS grind_rail_course_test: %d segments across %d lines with %d bounded meshes" % [rails.size(), line_names.size(), all_geometry_count])
		quit(0)
	else:
		for failure in _failures:
			push_error(failure)
		quit(1)


func _walk(node: Node) -> Array[Node]:
	var result: Array[Node] = []
	var pending: Array[Node] = [node]
	while not pending.is_empty():
		var current: Node = pending.pop_back()
		result.append(current)
		for child in current.get_children():
			pending.append(child)
	return result


func _horizontal_distance(a: Vector3, b: Vector3) -> float:
	return Vector2(a.x, a.z).distance_to(Vector2(b.x, b.z))


func _segment_distance_xz(start: Vector3, end: Vector3, point: Vector3) -> float:
	var a := Vector2(start.x, start.z)
	var b := Vector2(end.x, end.z)
	var p := Vector2(point.x, point.z)
	var ab := b - a
	if ab.length_squared() <= 0.0001:
		return p.distance_to(a)
	var amount := clampf((p - a).dot(ab) / ab.length_squared(), 0.0, 1.0)
	return p.distance_to(a.lerp(b, amount))


func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append("FAIL grind_rail_course_test: " + message)
