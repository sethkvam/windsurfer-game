extends "res://tests/test_case.gd"

const Presentation := preload("res://player/rider_presentation.gd")
var _failures: Array[String] = []

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	for authored in [true, false]:
		await _exercise_rig(authored)
	if _failures.is_empty():
		print("PASS rider_presentation_test: authored/fallback poses, resets, wind, water contact and physical isolation")
		quit(0)
	else:
		for failure in _failures:
			push_error(failure)
		quit(1)

func _exercise_rig(authored: bool) -> void:
	var body := CharacterBody3D.new()
	root.add_child(body)
	body.position = Vector3(12.0, 0.52, -8.0)
	body.rotation.y = 0.7
	body.velocity = Vector3(3.0, 0.0, 4.0)
	var visual := Presentation.new(Presentation.HERO_ASSET_PATH if authored else "")
	body.add_child(visual)
	await process_frame
	_expect(visual.uses_authored_visuals() == authored, "requested authored or fallback rig is built")
	var rider := visual.find_child("RiderRig" if authored else "Rider", true, false) as Node3D
	var arm := visual.find_child("RiderLeftUpperArm" if authored else "LeftArm", true, false) as Node3D
	var forearm := visual.find_child("RiderLeftForearm", true, false) as Node3D
	var sail := visual.find_child("SailRig" if authored else "SailPivot", true, false) as Node3D
	_expect(rider != null and arm != null and sail != null, "rig contains visible rider, limb and sail")
	if rider == null or arm == null or sail == null:
		body.queue_free()
		await process_frame
		return
	# The rider you sail keeps an outline through waves and the sail; turning
	# it off leaves no overlay behind.
	visual.update_silhouette(true, WaveSurface.new(), 0.0)
	var rider_meshes := rider.find_children("*", "MeshInstance3D", true, false)
	_expect(not rider_meshes.is_empty() and rider_meshes.all(func(mesh: MeshInstance3D) -> bool: return mesh.material_overlay == visual.silhouette.material), "every rider mesh carries the silhouette overlay")
	visual.update_silhouette(false, null, 0.0)
	_expect(rider_meshes.all(func(mesh: MeshInstance3D) -> bool: return mesh.material_overlay == null), "a rider without the camera has no silhouette")
	var body_transform := body.transform
	var body_velocity := body.velocity
	var rider_rest := rider.transform
	var arm_rest := arm.transform
	var arm_chain := rider.to_local(forearm.global_position) - rider.to_local(arm.global_position) if forearm != null else Vector3.ZERO
	var frame := Presentation.Frame.new()
	frame.apparent_wind = Vector3.RIGHT * 12.0
	frame.gust_factor = 0.85
	frame.sheet_tension = 0.7
	frame.sail_force_n = 800.0
	frame.sail_rotation_angle = 0.9
	frame.heel_angle = 0.12
	frame.trick_active = true
	frame.trick_rotation = Vector3(0.0, TAU + 0.45, 0.0)
	frame.current_grab = "Sail Grab"
	visual.advance(frame, 1.0)
	_expect(is_equal_approx(visual.rotation.y, TAU + 0.45), "full trick revolutions remain unwrapped")
	_expect(not arm.transform.is_equal_approx(arm_rest), "grab visibly poses the arm")
	if forearm != null:
		var posed_chain := rider.to_local(forearm.global_position) - rider.to_local(arm.global_position)
		_expect(is_equal_approx(posed_chain.length(), arm_chain.length()), "shared shoulder rotation preserves segment spacing")
		_expect(not posed_chain.normalized().is_equal_approx(arm_chain.normalized()), "grab rotates the connected arm chain")
	var windsock = visual.find_child("MastWindsock", true, false)
	_expect(windsock.display_direction.dot(Vector3.RIGHT) > 0.95, "windsock uses supplied world wind under trick and sail rotation")
	var mast := visual.find_child("Mast", true, false) as MeshInstance3D
	# Inspect the produced geometry instead of invoking its placement calculation.
	for corner in 8:
		var mast_point := mast.to_global(mast.get_aabb().get_endpoint(corner))
		_expect(windsock.position.y > sail.to_local(mast_point).y, "windsock clears every mast corner")
	var canopy := visual.find_child("SailCanopy", true, false) as MeshInstance3D
	var canopy_top := _top_in(canopy, sail)
	visual.show_kit(Kit.new(BoardTypes.DEFAULT_BOARD, 2))
	_expect(absf(_top_in(canopy, sail) / canopy_top - sqrt(7.8 / GameConfig.SAIL_AREA_M2)) < 0.001, "a 7.8 m² sail shows a canopy taller by its linear size")
	_expect(windsock.position.y > _top_in(mast, sail), "windsock rides the taller mast")
	visual.show_kit(Kit.new())
	_expect(absf(_top_in(canopy, sail) - canopy_top) < 0.001, "the default sail restores the authored canopy")
	var hull := visual.find_child("Board", true, false) as MeshInstance3D
	var fin := visual.find_child("BoardFin", true, false) as MeshInstance3D
	if hull != null and fin != null:
		var hull_length := _length_in(hull, visual)
		var fin_depth := _depth_in(fin, visual)
		visual.show_kit(Kit.new(BoardTypes.WAVE))
		_expect(absf(_length_in(hull, visual) / hull_length - float(BoardTypes.spec(BoardTypes.WAVE).length)) < 0.001, "a wave board shows a shorter hull")
		visual.show_kit(Kit.new(BoardTypes.SLALOM))
		_expect(_depth_in(fin, visual) > fin_depth * 1.2, "a slalom board shows a deeper fin")
		visual.show_kit(Kit.new(BoardTypes.FREERIDE))
		_expect(absf(_length_in(hull, visual) - hull_length) < 0.001 and absf(_depth_in(fin, visual) - fin_depth) < 0.001, "the freeride restores the authored hull and fin")
	var material := visual.get_sail_surface_material()
	_expect(float(material.get_shader_parameter("wind_pressure")) > 0.0, "sail responds to supplied wind and force")
	var settings := root.get_node("GameSettings")
	var reduced_before: bool = settings.reduced_motion
	settings.set_reduced_motion(true)
	_expect(windsock.is_reduced_motion(), "composed windsock responds to reduced-motion changes")
	settings.set_reduced_motion(reduced_before)
	_exercise_telltales(visual, canopy, settings)
	var trick_torso := rider.transform
	visual.clear_trick_pose(frame.heel_angle)
	_expect(visual.position == Vector3.ZERO and is_zero_approx(visual.rotation.y), "clearing tricks restores visual offsets")
	_expect(arm.transform.is_equal_approx(arm_rest), "clearing tricks restores limb baselines")
	_expect(rider.transform.is_equal_approx(trick_torso), "clearing tricks keeps the torso where it was, so a landing shows no snap")
	var sail_before := sail.transform
	visual.clear_trick_pose(frame.heel_angle)
	_expect(sail.transform.is_equal_approx(sail_before), "clearing tricks preserves sail smoothing")
	frame.trick_active = false
	frame.recovery_phase = &"catapult"
	frame.recovery_progress = 0.5
	visual.advance(frame, 0.5)
	var catapult_pose := rider.transform
	_expect(not catapult_pose.is_equal_approx(rider_rest), "catapult displaces the rider")
	frame.recovery_phase = &"treading"
	frame.recovery_elapsed_seconds = 0.4
	visual.advance(frame, 0.2)
	var treading_pose := rider.transform
	var treading_arm := arm.transform
	_expect(not treading_pose.is_equal_approx(catapult_pose), "treading has a distinct pose")
	var contact := visual.water_contact_position()
	var rider_in_board := body.to_local(rider.global_position)
	_expect(is_equal_approx(contact.x, rider_in_board.x) and is_equal_approx(contact.z, rider_in_board.z) and is_equal_approx(contact.y, 0.08), "water contact follows the displaced rider for both rig paths")
	frame.recovery_elapsed_seconds = 0.8
	visual.advance(frame, 0.2)
	# A blocked torso can remain still while the swimming limbs move.
	_expect(not rider.transform.is_equal_approx(treading_pose) or not arm.transform.is_equal_approx(treading_arm), "treading continues to animate")
	frame.recovery_phase = &"climbing"
	frame.recovery_progress = 0.6
	visual.advance(frame, 0.2)
	_expect(not rider.transform.is_equal_approx(treading_pose), "climbing produces its own pose")
	var applied_pose := rider.transform
	frame.wipeout_push_local = Vector3.LEFT
	_expect(rider.transform.is_equal_approx(applied_pose), "mutating caller facts has no effect until advance")
	visual.reset_pose(0.0, 0.66)
	_expect(rider.transform.is_equal_approx(rider_rest) and arm.transform.is_equal_approx(arm_rest), "completed recovery restores the full rig")
	_expect(visual.transform == Transform3D.IDENTITY and is_equal_approx(sail.rotation.y, 0.66) and is_zero_approx(sail.rotation.z), "full reset settles visual offsets and sail")
	visual.smooth_snap(Vector3(1.0, 0.0, 2.0), 0.4)
	var snap_distance := visual.position.length()
	frame = Presentation.Frame.new()
	visual.advance(frame, 0.1)
	_expect(visual.position.length() < snap_distance and visual.position.length() > 0.0, "grind snap offset decays without an abrupt visual teleport")
	_expect(body.transform.is_equal_approx(body_transform) and body.velocity == body_velocity, "all presentation operations preserve physical transform and velocity")
	body.queue_free()
	await process_frame

## Trim telltales: built on the canopy only for the rider the camera follows,
## streaming, lifting and drooping with the trim state, hanging in calm air,
## and riding the canopy's camber to either side.
func _exercise_telltales(visual: Presentation, canopy: MeshInstance3D, settings: Node) -> void:
	visual.update_telltales(false, SailTrim.State.IN_TRIM, 9.0, 1.0)
	_expect(visual.telltales == null and visual.find_child("SailTelltales", true, false) == null, "a rider the camera does not follow builds no telltales")
	visual.update_telltales(true, SailTrim.State.IN_TRIM, 9.0, 1.0)
	var telltales := visual.telltales
	_expect(telltales != null and telltales.get_parent() == canopy, "telltales sit on the canopy, in the sail rig")
	if telltales == null:
		return
	var material := telltales.get_telltale_material()
	_expect(telltales.mesh.get_faces().size() > 0 and material != null and telltales.material_override == material, "telltales draw a shader-driven mesh")
	_expect(telltales.layers & 1 == 1 and telltales.layers & Presentation.FIRST_PERSON_HIDDEN_LAYER == 0, "telltales show to the chase and first-person cameras")
	# Each streamer starts inside the canopy's outline, on the clear window.
	var bounds := canopy.get_aabb()
	for root_point in SailTelltales.ROOTS:
		_expect(root_point.x > bounds.position.z and root_point.x + SailTelltales.LENGTH_METERS < bounds.end.z and root_point.y > 1.10 and root_point.y < 2.26, "a streamer lies on the canopy's window (%s)" % root_point)
	_expect(is_equal_approx(float(material.get_shader_parameter("canopy_plane_x")), bounds.get_center().x), "streamers stand off the canopy's own surface")
	_expect(telltales.display_flow > 0.9 and telltales.display_lift < 0.05 and telltales.display_droop < 0.05, "attached flow streams the telltales flat")
	visual.update_telltales(true, SailTrim.State.LUFFING, 9.0, 1.0)
	_expect(telltales.display_lift > 0.9 and telltales.display_droop < 0.05 and float(material.get_shader_parameter("lift")) > 0.9, "a luffing sail lifts the telltales")
	visual.update_telltales(true, SailTrim.State.STALLED, 9.0, 1.0)
	_expect(telltales.display_droop > 0.9 and telltales.display_lift < 0.05 and float(material.get_shader_parameter("droop")) > 0.9, "a stalled sail droops the telltales")
	visual.update_telltales(true, SailTrim.State.NEUTRAL, 0.4, 1.0)
	_expect(telltales.display_flow < 0.05 and float(material.get_shader_parameter("flow")) < 0.05, "calm air hangs the telltales")
	# The streamers follow the canopy's camber as it fills and as it flips.
	var canopy_side := float(visual.get_sail_surface_material().get_shader_parameter("camber_side"))
	var camber := float(material.get_shader_parameter("camber"))
	_expect(not is_zero_approx(camber) and signf(camber) == signf(canopy_side), "telltales ride the canopy's camber (%.2f on side %.0f)" % [camber, canopy_side])
	var flipped := Presentation.Frame.new()
	flipped.apparent_wind = Vector3.LEFT * 12.0
	flipped.sail_force_n = 800.0
	flipped.sail_force_world = canopy.global_basis.x * -canopy_side * 800.0
	visual.advance(flipped, 1.0)
	visual.update_telltales(true, SailTrim.State.IN_TRIM, 9.0, 1.0)
	_expect(signf(float(material.get_shader_parameter("camber"))) == -signf(camber), "telltales flip with the canopy's camber")
	var reduced_before: bool = settings.reduced_motion
	settings.set_reduced_motion(true)
	_expect(telltales.is_reduced_motion() and float(material.get_shader_parameter("motion_scale")) < 0.5, "reduced motion lowers the telltales' flutter")
	settings.set_reduced_motion(reduced_before)
	_expect(is_equal_approx(float(material.get_shader_parameter("motion_scale")), 1.0), "full motion restores the flutter")
	visual.update_telltales(false, SailTrim.State.IN_TRIM, 9.0, 1.0)
	_expect(not telltales.visible, "telltales hide when the camera leaves the rider")
	visual.update_telltales(true, SailTrim.State.IN_TRIM, 9.0, 1.0)
	_expect(telltales.visible, "telltales return with the camera")

func _expect(condition: bool, message: String) -> void:
	if not condition:
		_failures.append("FAIL rider_presentation_test: " + message)

## Highest corner of a mesh's bounds in `space`'s local frame.
func _length_in(mesh: MeshInstance3D, space: Node3D) -> float:
	var low := INF
	var high := -INF
	for corner in 8:
		var z := space.to_local(mesh.to_global(mesh.get_aabb().get_endpoint(corner))).z
		low = minf(low, z)
		high = maxf(high, z)
	return high - low


func _depth_in(mesh: MeshInstance3D, space: Node3D) -> float:
	var low := INF
	for corner in 8:
		low = minf(low, space.to_local(mesh.to_global(mesh.get_aabb().get_endpoint(corner))).y)
	return -low


func _top_in(mesh: MeshInstance3D, space: Node3D) -> float:
	var top := -INF
	for corner in 8:
		top = maxf(top, space.to_local(mesh.to_global(mesh.get_aabb().get_endpoint(corner))).y)
	return top
