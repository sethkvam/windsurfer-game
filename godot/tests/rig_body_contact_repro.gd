extends "res://tests/rider_transfer_clearance_test.gd"

## Diagnostic for the known rig/body collision gap, deliberately outside validate.sh.
## Exit 1 means imported torso/head geometry intersects the rig. This is not fixed.
func _run() -> void:
	var started := Time.get_ticks_msec()
	for wind_side in [-1.0, 1.0]:
		for maneuver in [&"tack", &"gybe"]:
			await _exercise(false, wind_side, maneuver, 180)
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

func _exercise(_loaded: bool, wind_side: float, maneuver: StringName, turn_ticks: int) -> void:
	var visual := Presentation.new()
	root.add_child(visual)
	await process_frame
	var obstacles: Array[Dictionary] = []
	var bodies: Array[Dictionary] = []
	for node_name in ["SailCanopy", "Mast", "BoomPort", "BoomStarboard", "RiderTorso", "RiderHead"]:
		var mesh := visual.find_child(node_name, true, false) as MeshInstance3D
		if mesh == null or mesh.mesh == null or mesh.mesh.get_faces().is_empty():
			_failures.append("Missing imported geometry: " + node_name)
			visual.queue_free()
			await process_frame
			return
		var entry := {"node": mesh, "faces": mesh.mesh.get_faces(), "side": node_name}
		if node_name.begins_with("Rider"):
			bodies.append(entry)
		else:
			obstacles.append(entry)
	var frame := Presentation.Frame.new()
	frame.sail_rotation_angle = wind_side * 0.66
	frame.maneuver_start_wind_side = wind_side
	for tick in 120:
		visual.advance(frame, DT)
	frame.maneuver = maneuver
	for tick in range(turn_ticks + 1):
		frame.maneuver_progress = float(tick) / turn_ticks
		frame.sail_rotation_angle = lerpf(wind_side * 0.66, -wind_side * 0.66, smoothstep(0.2, 0.8, frame.maneuver_progress))
		visual.advance(frame, DT)
		# Reuse the existing triangle-edge and closed-mesh containment checks.
		_inspect(visual, bodies, obstacles, "%s side%+.0f tick%d" % [maneuver, wind_side, tick])
	visual.queue_free()
	await process_frame
