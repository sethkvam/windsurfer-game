extends "res://tests/rider_transfer_clearance_test.gd"

## Regression for imported torso/head versus rig geometry. Also observes the
## supported transfer settling and the complete recovery sequence.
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
		if loaded:
			frame.rider_lean_ratio = sin(tick * DT * 2.0) * 0.8
			frame.heel_angle = sin(tick * DT) * 0.16
			frame.water_pitch = cos(tick * DT * 1.2) * 0.06
		frame.maneuver_progress = float(tick) / turn_ticks
		frame.sail_rotation_angle = lerpf(wind_side * 0.66, -wind_side * 0.66, smoothstep(0.2, 0.8, frame.maneuver_progress))
		visual.advance(frame, DT)
		# Reuse the existing triangle-edge and closed-mesh containment checks.
		_inspect(visual, bodies, obstacles, "%s side%+.0f tick%d" % [maneuver, wind_side, tick])
	frame.maneuver = &"none"
	for tick in 420:
		visual.advance(frame, DT)
		_inspect(visual, bodies, obstacles, "settle %d side%+.0f" % [tick,wind_side])
	if absf(angle_difference(visual._sail_pivot.rotation.y, frame.sail_rotation_angle)) > 0.03 or visual.rig_contact.stage != 0:
		_failures.append("Maneuver must finish with the requested rig angle")
	frame.wipeout_push_local = Vector3(wind_side,0,.25).normalized()
	for phase in [&"catapult", &"treading", &"climbing"]:
		frame.recovery_phase = phase
		for tick in 120:
			frame.recovery_progress = tick / 119.0
			frame.recovery_elapsed_seconds = tick * DT
			visual.advance(frame, DT)
			_inspect(visual, bodies, obstacles, "%s %d side%+.0f" % [phase,tick,wind_side])
	frame.recovery_phase = &"riding"
	for tick in 180:
		visual.advance(frame, DT)
		_inspect(visual, bodies, obstacles, "return %d side%+.0f" % [tick,wind_side])
	visual.queue_free()
	await process_frame
